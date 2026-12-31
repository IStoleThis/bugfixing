// Comments: after a tap, look whether parts of a comment were left blank, and have YouTube load and draw them again.
//
// Reported on YouTube 21.38.2: a comment was tapped to see its replies, the replies came, but the picture and the text of the tapped
// comment were gone (its name line, its buttons and the replies were there, and the space for the text was kept). At other times a
// tap on the reply button did nothing.
//
// The cause is not known. No hook of this tweak, of uYou or of the bundled tweaks was found that changes a comment, and other people
// report comments that will not expand in the plain YouTube app for iPhone as well. What the code of 21.38.2 shows (read, not watched on
// a device): a comment is an Elements cell. When a thread opens, YouTube changes the comment in place, and parts of it are replaced by new
// nodes (a long text that is expanded, for example, is another text node than the short one). A new node in a cell that is already on
// screen has to be told that it is on screen before it loads its picture or draws its text (its interface state). A part that missed that
// would look exactly like the report: the space is there, nothing is in it, and the parts that were kept are fine.
//
// What this file does, only after a tap on something inside a list that shows comments (or another panel under the video), and only for
// a few seconds:
// 1. It looks at the texts and pictures of the cells on screen a few times (kLooks). A part is blank when it has something to show and a
//    size, but nothing drawn, or when it is not in the cell at all. Drawing happens in the background, so only a part that is blank in two
//    looks in a row counts.
// 2. For a cell with such parts it first repeats what the app's own lists do for every cell that comes on screen: it tells the whole cell
//    that it is on screen (-recursivelySetInterfaceState:, which does nothing for the parts that already know), and marks the blank parts
//    to be drawn. If they are still blank at the next look, the cell is laid out again and the parts are drawn at once. After that it
//    leaves the cell alone.
// 3. It writes down what it saw. The debug report has it under "COMMENTS": what was tapped (the name YouTube's developers gave that
//    part, never the text of a comment), whether the list changed after the tap, which parts were blank and what helped. If a comment is
//    blank and nothing was found, that is worth knowing too.
//
// It has not been tried on a device. Nothing here runs while scrolling.
#import "uYouPlus.h"
#import "UYTLog.h"

// What is used of Texture's nodes. The first group is ASDisplayNode's, the rest belongs to its text and picture nodes.
@protocol UYTDrawnNode <NSObject>
- (BOOL)isNodeLoaded;
- (BOOL)isLayerBacked;
- (BOOL)isHidden;
- (CGFloat)alpha;
- (CGRect)bounds;
- (UIView *)view;
- (CALayer *)layer;
- (id)contents;
- (id)supernode;
- (NSArray *)subnodes;
- (NSArray *)yogaChildren;
- (NSString *)accessibilityIdentifier;
- (unsigned char)interfaceState;
- (BOOL)displaySuspended;
- (void)setNeedsDisplay;
- (void)setNeedsLayout;
- (void)recursivelySetInterfaceState:(unsigned char)state;
- (void)recursivelyEnsureDisplaySynchronously:(BOOL)synchronously;
@optional
- (NSAttributedString *)attributedText;
- (UIImage *)image;
- (NSURL *)URL;
@end

typedef id<UYTDrawnNode> UYTNode;

static const NSTimeInterval kLooks[] = {0.5, 1.0, 1.6, 2.4, 3.6, 5.0, 7.0};   // seconds after the tap
static const int kLookCount = sizeof(kLooks) / sizeof(kLooks[0]);
static const NSTimeInterval kPictureGrace = 2.0;    // a picture may take this long to arrive before it counts as blank
static const CGFloat kSmallestPart = 6.0;           // points; smaller parts are lines and dots
static const int kMostNodes = 2500;                 // nodes looked at per look
static const unsigned char kOnScreen = 0xF;         // ASInterfaceStateInHierarchy: laid out, loading, drawing, visible
static const int kDeepest = 60;
static const NSUInteger kEventCap = 80;             // lines kept for the report

typedef NS_ENUM(NSInteger, UYTPart) {
    UYTPartNone,          // not a text or a picture, or nothing to show
    UYTPartDrawn,
    UYTPartNotDrawn,      // it has a text or a picture, and nothing is drawn
    UYTPartNoPicture,     // it has the address of a picture, and no picture
    UYTPartNotInCell,     // it is in the layout of the cell, but not in the cell
    UYTPartNoLayer,       // it has no layer of its own: drawn as a part of the node around it, or not on screen. Only written down
};

static Class sTextClass = Nil, sPictureClass = Nil, sCommentClass = Nil;
static Ivar sControllerIvar = NULL;                 // _controller of ELMTouchCommandPropertiesHandler: leads to the tapped node
static BOOL sHooksInstalled = NO;

// The watch after the last tap. Main thread only.
static NSUInteger sWatch = 0;                       // the number of the watch that is running; an older one stops when it sees another
static __weak UICollectionView *sList = nil;
static NSIndexPath *sTappedPath = nil;
static NSInteger sItemsBefore = 0;
static CGFloat sHeightBefore = 0;
static BOOL sSawBlank = NO;
static NSHashTable *sBlankBefore = nil;             // the parts that were blank at the last look (weak)
static NSMapTable *sSteps = nil;                    // cell node (weak) -> how many things were tried for it

// For the report.
static unsigned long sTaps = 0, sTapsWithoutChange = 0, sCellsHelped = 0, sCellsDrawnAgain = 0, sCellsStillBlank = 0;
static NSMutableArray<NSString *> *sEvents = nil;
static NSUInteger sEventsDropped = 0;
static NSTimeInterval sEventsStart = 0;

static NSObject *UYTCommentLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lock = [NSObject new];
        sEvents = [NSMutableArray array];
    });
    return lock;
}

static void UYTCommentEvent(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void UYTCommentEvent(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *text = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    @synchronized (UYTCommentLock()) {
        if (sEventsStart == 0) sEventsStart = now;
        if (sEvents.count >= kEventCap) {
            [sEvents removeObjectAtIndex:0];
            sEventsDropped++;
        }
        [sEvents addObject:[NSString stringWithFormat:@"+%.2fs %@", now - sEventsStart, text]];
    }
}

// ---- The parts of a cell

static UYTPart UYTStateOfPart(UYTNode node) {
    BOOL text = sTextClass && [node isKindOfClass:sTextClass];
    BOOL picture = !text && sPictureClass && [node isKindOfClass:sPictureClass];
    if (!text && !picture) return UYTPartNone;
    CGSize size = [node bounds].size;
    if (size.width < kSmallestPart || size.height < kSmallestPart || [node isHidden]) return UYTPartNone;
    BOOL waiting = NO;
    if (text) {
        if (![node respondsToSelector:@selector(attributedText)] || [node attributedText].length == 0) return UYTPartNone;
    } else if (![node respondsToSelector:@selector(image)] || ![node image]) {
        if (![node respondsToSelector:@selector(URL)] || ![node URL]) return UYTPartNone;
        waiting = YES;
    }
    if (![node supernode]) return UYTPartNotInCell;
    if (![node isNodeLoaded]) return UYTPartNoLayer;
    if ([node contents]) return UYTPartDrawn;
    return waiting ? UYTPartNoPicture : UYTPartNotDrawn;
}

// Calls visit for every text and picture of the cell, in the order of its layout. (The layout tree and not the subnodes: it also holds a
// part that never made it into the cell.)
static void UYTVisitParts(UYTNode node, int depth, int *left, void (^visit)(UYTNode part, UYTPart state)) {
    if (!node || depth > kDeepest || --*left < 0) return;
    UYTPart state = UYTStateOfPart(node);
    if (state != UYTPartNone) visit(node, state);
    NSArray *children = [node yogaChildren];
    if (!children.count) children = [node subnodes];
    for (UYTNode child in children) UYTVisitParts(child, depth + 1, left, visit);
}

static NSString *UYTNameOfPart(UYTNode part, UYTPart state, UYTNode cell) {
    CGSize size = [part bounds].size;
    NSString *kind = [part isKindOfClass:sTextClass] ? @"text" : @"picture";
    NSString *what = state == UYTPartDrawn ? @"drawn" : state == UYTPartNotDrawn ? @"NOT DRAWN" : state == UYTPartNoPicture ? @"NO PICTURE" :
                     state == UYTPartNoLayer ? @"without a layer of its own" : @"NOT IN THE CELL";
    NSMutableString *name = [NSMutableString stringWithFormat:@"%@ %.0fx%.0f %@", kind, size.width, size.height, what];
    if (state == UYTPartNotInCell || state == UYTPartNoLayer) return name;
    unsigned char own = [part interfaceState], around = [cell interfaceState];
    if (own != around) [name appendFormat:@" (state %x, cell %x)", own, around];
    if ([part displaySuspended]) [name appendString:@" (drawing suspended)"];
    float opacity = 1;
    CALayer *top = [cell isNodeLoaded] ? [cell layer] : nil;
    int hops = 0;
    for (CALayer *layer = [part layer]; layer && layer != top && hops < kDeepest; layer = layer.superlayer, hops++) opacity *= layer.hidden ? 0 : layer.opacity;
    if (opacity < 0.99) [name appendFormat:@" (opacity %.2f)", opacity];
    return name;
}

static UYTNode UYTNodeOfCell(UICollectionViewCell *cell) {
    return [cell respondsToSelector:@selector(node)] ? (UYTNode)[(id)cell node] : nil;
}

static NSInteger UYTItemsInList(UICollectionView *list) {
    NSInteger items = 0;
    for (NSInteger section = 0; section < list.numberOfSections; section++) items += [list numberOfItemsInSection:section];
    return items;
}

// ---- A look

static void UYTHelpCell(UYTNode cell, NSArray *blank, int step) {
    if (step == 0) {
        [cell recursivelySetInterfaceState:[cell interfaceState] | kOnScreen];
        for (UYTNode part in blank) {
            if (UYTStateOfPart(part) == UYTPartNotDrawn) [part setNeedsDisplay];
        }
    } else {
        [cell setNeedsLayout];
        for (UYTNode part in blank) {
            if (UYTStateOfPart(part) != UYTPartNotDrawn) continue;
            [part setNeedsDisplay];
            [part recursivelyEnsureDisplaySynchronously:YES];
        }
    }
}

static void UYTLook(int look) {
    UICollectionView *list = sList;
    if (!list.window) {
        if (look == 0) UYTCommentEvent(@"  the list is gone (the tap opened something else)");
        sWatch++;
        return;
    }
    BOOL last = look == kLookCount - 1;
    NSHashTable *blankNow = [NSHashTable weakObjectsHashTable];
    int left = kMostNodes;
    for (UICollectionViewCell *view in list.visibleCells) {
        UYTNode cell = UYTNodeOfCell(view);
        if (!cell) continue;
        NSMutableArray *stillBlank = [NSMutableArray array];
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        UYTVisitParts(cell, 0, &left, ^(UYTNode part, UYTPart state) {
            if (state == UYTPartDrawn || state == UYTPartNoLayer || (state == UYTPartNoPicture && kLooks[look] < kPictureGrace)) return;
            [blankNow addObject:part];
            if (![sBlankBefore containsObject:part]) return;
            [stillBlank addObject:part];
            if (names.count < 6) [names addObject:UYTNameOfPart(part, state, cell)];
        });
        int step = [[sSteps objectForKey:cell] intValue];
        if (!stillBlank.count) {
            if (step > 0) {
                UYTCommentEvent(@"  %.1fs: the blank parts are drawn now", kLooks[look]);
                sCellsDrawnAgain++;
                [sSteps removeObjectForKey:cell];
            }
            continue;
        }
        sSawBlank = YES;
        NSString *where = [NSString stringWithFormat:@"%@%@, state %x", NSStringFromClass([(id)cell class]), [[list indexPathForCell:view] isEqual:sTappedPath] ? @", the tapped one" : @"", [cell interfaceState]];
        if (step >= 2 || last) {
            if (step < 3) {
                UYTCommentEvent(@"  %.1fs: still blank in a cell (%@): %@", kLooks[look], where, [names componentsJoinedByString:@"; "]);
                sCellsStillBlank++;
                [sSteps setObject:@3 forKey:cell];
            }
            continue;
        }
        UYTCommentEvent(@"  %.1fs: blank in a cell (%@): %@. %@", kLooks[look], where, [names componentsJoinedByString:@"; "],
                        step == 0 ? @"Told the cell again that it is on screen" : @"Laid out and drawn again");
        if (step == 0) sCellsHelped++;
        [sSteps setObject:@(step + 1) forKey:cell];
        UYTHelpCell(cell, stillBlank, step);
    }
    sBlankBefore = blankNow;
    if (!last) return;

    NSInteger items = UYTItemsInList(list);
    CGFloat height = list.contentSize.height;
    BOOL changed = items != sItemsBefore || fabs(height - sHeightBefore) >= 1;
    if (!changed) sTapsWithoutChange++;
    UYTCommentEvent(@"  %.1fs: %@", kLooks[look], changed ? [NSString stringWithFormat:@"the list went from %ld to %ld items and from %.0f to %.0f pt", (long)sItemsBefore, (long)items, sHeightBefore, height]
                                                          : @"nothing in the list changed after this tap");
    UICollectionViewCell *tapped = sTappedPath ? [list cellForItemAtIndexPath:sTappedPath] : nil;
    UYTNode cell = tapped ? UYTNodeOfCell(tapped) : nil;
    if (cell) {
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        UYTVisitParts(cell, 0, &left, ^(UYTNode part, UYTPart state) {
            if (parts.count < 12) [parts addObject:UYTNameOfPart(part, state, cell)];
        });
        UYTCommentEvent(@"  the tapped cell now: %@", parts.count ? [parts componentsJoinedByString:@"; "] : @"no text or picture found in it");
    }
    if (sSawBlank) UYTDebugInfo(@"BlankComments: parts of a comment were blank after a tap, see COMMENTS in the debug report");
}

// ---- A tap

// The list around a node, and its cell the node is in. It is the outermost list: a comment can hold a small sideways one.
static UICollectionView *UYTListAround(UYTNode node, UICollectionViewCell **cellOfList) {
    UIView *view = nil;
    for (int hops = 0; node && !view && hops < kDeepest; hops++, node = [node supernode]) {
        if ([node isNodeLoaded] && ![node isLayerBacked]) view = [node view];
    }
    UICollectionView *list = nil;
    UICollectionViewCell *inCell = nil;
    for (; view; view = view.superview) {
        if ([view isKindOfClass:[UICollectionViewCell class]]) {
            inCell = (UICollectionViewCell *)view;
        } else if ([view isKindOfClass:[UICollectionView class]]) {
            list = (UICollectionView *)view;
            *cellOfList = inCell;
        }
    }
    return list;
}

static BOOL UYTShowsComments(UICollectionView *list) {
    if (sCommentClass) {
        for (UICollectionViewCell *cell in list.visibleCells) {
            if ([(id)UYTNodeOfCell(cell) isKindOfClass:sCommentClass]) return YES;
        }
    }
    int hops = 0;
    for (UIResponder *responder = list; responder && hops < kDeepest; responder = responder.nextResponder, hops++) {
        NSString *name = NSStringFromClass([responder class]);
        if ([name containsString:@"EngagementPanel"] || [name containsString:@"Comment"]) return YES;
    }
    return NO;
}

static NSString *UYTIdentifierNear(UYTNode node) {
    for (int hops = 0; node && hops < 8; hops++, node = [node supernode]) {
        NSString *identifier = [node accessibilityIdentifier];
        if (identifier.length) return identifier;
    }
    return @"(no name)";
}

static void UYTTapped(UYTNode node, NSString *kind) {
    if (!node || ![NSThread isMainThread] || ![node respondsToSelector:@selector(supernode)]) return;
    UICollectionViewCell *tapped = nil;
    UICollectionView *list = UYTListAround(node, &tapped);
    if (!list || !UYTShowsComments(list)) return;
    UYTNode cell = tapped ? UYTNodeOfCell(tapped) : nil;
    sTaps++;
    NSUInteger watch = ++sWatch;
    sList = list;
    sTappedPath = tapped ? [list indexPathForCell:tapped] : nil;
    sItemsBefore = UYTItemsInList(list);
    sHeightBefore = list.contentSize.height;
    sSawBlank = NO;
    sBlankBefore = [NSHashTable weakObjectsHashTable];
    sSteps = [NSMapTable weakToStrongObjectsMapTable];
    UYTCommentEvent(@"tap on %@ %@ in a %@, %ld items in the list", kind, UYTIdentifierNear(node), cell ? NSStringFromClass([(id)cell class]) : @"list", (long)sItemsBefore);
    for (int look = 0; look < kLookCount; look++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kLooks[look] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (watch != sWatch) return;   // another tap came, or the list is gone
            @try {
                UYTLook(look);
            } @catch (id exception) {
                sWatch++;
                UYTDebugWarn(@"BlankComments: a look raised %@", exception);
            }
        });
    }
}

static void UYTTappedSafely(id object, BOOL handler) {
    @try {
        if (!handler) {
            UYTTapped((UYTNode)object, @"a \"read more\" text");
            return;
        }
        id controller = object_getIvar(object, sControllerIvar);
        if ([controller respondsToSelector:@selector(node)]) UYTTapped((UYTNode)[controller node], @"a part");
    } @catch (id exception) {
        UYTDebugWarn(@"BlankComments: could not follow a tap: %@", exception);
    }
}

// ---- The report

// For the debug report (UYTLog.xm).
NSString *UYTCommentsReportSection(void) {
    NSMutableString *report = [NSMutableString string];
    [report appendString:@"---- COMMENTS ----\n"];
    [report appendFormat:@"  looks after a tap in the comments          : %@\n", sHooksInstalled ? @"yes" : @"NO (a class or method this tweak needs is missing in this YouTube)"];
    [report appendFormat:@"  Hide AI Summaries (YTweaks)                : %@\n", IS_ENABLED(@"hideAISummaries_enabled") ? @"ON (it takes parts named id.elements.inline_expander out of every cell, whatever is in them)" : @"off"];
    [report appendFormat:@"  taps followed                              : %lu (nothing changed after %lu of them)\n", sTaps, sTapsWithoutChange];
    [report appendFormat:@"  comments with blank parts                  : %lu helped, %lu drawn after that, %lu still blank at the end\n", sCellsHelped, sCellsDrawnAgain, sCellsStillBlank];
    NSString *events = nil;
    @synchronized (UYTCommentLock()) {
        if (sEvents.count) {
            NSString *dropped = sEventsDropped ? [NSString stringWithFormat:@"(%lu older line(s) dropped)\n", (unsigned long)sEventsDropped] : @"";
            events = [dropped stringByAppendingString:[sEvents componentsJoinedByString:@"\n"]];
        }
    }
    if (events.length) {
        [report appendString:@"  What happened, in order (+ seconds since the first tap):\n"];
        [report appendString:events];
        [report appendString:@"\n"];
    } else {
        [report appendString:@"  no tap in a list of comments has been seen in this session yet.\n"];
    }
    return [report copy];
}

// ---- The hooks

%group gBlankComments

// Every tap on a part of an Elements cell that has a command (the reply button, "1 reply", a like, ...).
%hook ELMTouchCommandPropertiesHandler

- (void)handleTap {
    UYTTappedSafely(self, YES);
    %orig;
}

%end

// "Read more" in a long text.
%hook ELMExpandableTextNode

- (void)handleTap {
    UYTTappedSafely(self, NO);
    %orig;
}

%end

%end

static BOOL UYTAllRespond(Class cls, NSArray<NSString *> *selectors) {
    if (!cls) return NO;
    for (NSString *name in selectors) {
        if (![cls instancesRespondToSelector:NSSelectorFromString(name)]) return NO;
    }
    return YES;
}

%ctor {
    sTextClass = objc_getClass("ASTextNode");
    sPictureClass = objc_getClass("ASImageNode");
    sCommentClass = objc_getClass("YTCommentNode");
    Class tapClass = objc_getClass("ELMTouchCommandPropertiesHandler");
    sControllerIvar = tapClass ? class_getInstanceVariable(tapClass, "_controller") : NULL;
    // Everything that is called on a node has to exist in this YouTube, as have the two methods that are hooked.
    NSArray<NSString *> *needed = @[@"isNodeLoaded", @"isLayerBacked", @"isHidden", @"alpha", @"bounds", @"view", @"layer", @"contents", @"supernode", @"subnodes", @"yogaChildren",
                                    @"accessibilityIdentifier", @"interfaceState", @"displaySuspended", @"setNeedsDisplay", @"setNeedsLayout", @"recursivelySetInterfaceState:",
                                    @"recursivelyEnsureDisplaySynchronously:"];
    if (sTextClass && sPictureClass && sControllerIvar && UYTAllRespond(objc_getClass("ASDisplayNode"), needed) &&
        UYTAllRespond(tapClass, @[@"handleTap"]) && UYTAllRespond(objc_getClass("ELMExpandableTextNode"), @[@"handleTap"])) {
        sHooksInstalled = YES;
        %init(gBlankComments);
    } else {
        UYTDebugInfo(@"BlankComments: this YouTube does not have what the check needs, nothing hooked");
    }
}
