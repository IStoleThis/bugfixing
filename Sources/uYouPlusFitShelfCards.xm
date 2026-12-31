// Keep a card that would come out wider than the screen, and the pictures in it, within the screen.
//
// What was seen (YouTube 21.38.2): the post cards of the Home feed's community shelves ("Communities you may like",
// "<channel>'s Community") came out wider than the screen, half of the picture and the text running off the right edge.
//
// Rows that already fit must not be touched. Builds 9, 10 and 12 got that wrong: they gave every item of every sideways row a
// maximum width (the row's width minus 32 pt), on the assumption that a narrower item keeps its size. It does not. The layout
// engine (Yoga) makes a cell that has no width of its own exactly as wide as the limit it is given, so every short item was
// stretched to almost the width of the screen. Measured in screenshots of build 12, from one item to the next: 358 pt (390 - 32) for
// the "All / Videos / Shorts" chips of History, for the chips and the video cards of Subscriptions, and 310 pt (342 - 32) for the
// channels there. The "blank gaps" of the History row in build 10 were the same thing. So now an item is first measured the way
// YouTube does it, and only one that comes out wider than the screen is limited. For every other item the answer YouTube gets is
// its own.
//
// What the code says (read from the arm64 code of 21.38.2). These rows are Elements: an ELMCollectionNode (a Texture
// ASCollectionNode) that scrolls sideways, with classic ELMCellNodes in it, so a picture in a card is an ELMImageNode.
// * A cell is measured with -[ASDisplayNode measure:], by the data controller (-_layoutNode:withConstrainedSize:immediatelyApply:)
//   and each time the list asks for its size (-[ASCollectionView sizeForElement:], with the size range kept in the cell's
//   ASCollectionElement). For an item of a sideways row the maximum width is left open (DBL_MAX or infinity).
// * The height of the row is worked out in -[ELMCollectionNode calculateSizeThatFitsByMeasuringCells:onlyMeasureFirstCell:
//   forCollectionType:]. It measures cells that have no size yet with -measure: too, at exactly the width the row is given.
// * -[ELMImageNode calculateSizeThatFits:] answers the width the element's CSS gives the picture, or the size it is offered (before
//   the picture has loaded), or else the picture's own size, which for a downloaded picture is usually its size in pixels. That
//   last case does not look at the width it is offered, so a large picture comes out as large as it is, and the card with it.
// * -measure: calls -willCalculateLayout: on the cell, runs the Yoga layout of everything in it (where the pictures are measured),
//   and then calls -didCalculateLayout:. A cell without Yoga2 (a flag of the node) is laid out in
//   -calculateLayoutThatFits:restrictedToSize:relativeToParentSize: instead. A cell whose size on screen is not the one it was
//   measured at is laid out again by the layout pass, with the range kept in its ASCollectionElement.
//
// What this file does, behind "Fit Shelf Cards to the Screen" (kFitShelfCards, on by default), and only for rows that are at least
// kUYTNarrowestRow wide and scroll sideways (-scrollableDirections has the left or right bit; it is read from the element's own
// data, so it is safe off the main thread):
// 1. A cell with an open width is measured as YouTube asks. If it is no wider than the screen (or than its row, if that is wider),
//    that is the answer. If it is wider, it is measured again with the row's width minus kUYTCardMargin as the maximum. The cell is
//    marked, and the limited range is stored in its ASCollectionElement so the layout pass uses it as well. A marked cell that
//    fits again later (the phone was turned) loses the mark and gets the open range back.
// 2. While the row works out its height, a cell is measured as YouTube asks. Only if a picture in it came out wider than the room
//    it had is the cell put to the same test, so the row is as high as its cards are going to be.
// 3. While a marked cell is laid out at a limited width, a picture wider than the room it has is scaled down to that room, keeping
//    its proportions; the card's height follows. The room is the width the picture is offered, or, when it is offered no width
//    limit, the card's width minus kUYTCardInnerPadding. The debug log notes the first few cards and pictures.
//
// The switch is kept in memory and follows changes to the settings; a row that is already on screen keeps its layout until the feed
// lays it out again.

#import "uYouPlus.h"
#import "UYTLog.h"

// Texture's ASSizeRange: {min, max}.
typedef struct {
    CGSize min;
    CGSize max;
} UYTSizeRange;

// Texture's ASDimension and ASLayoutElementSize (only passed on).
typedef struct {
    NSInteger unit;
    CGFloat value;
} UYTDimension;

typedef struct {
    UYTDimension width;
    UYTDimension height;
    UYTDimension minWidth;
    UYTDimension maxWidth;
    UYTDimension minHeight;
    UYTDimension maxHeight;
} UYTLayoutElementSize;

// What is used of an ELMCollectionNode (a Texture ASDisplayNode), of an ASCellNode and of its ASCollectionElement.
@protocol UYTSidewaysRow <NSObject>
- (unsigned char)scrollableDirections;
- (CGRect)bounds;
@end

@protocol UYTCellNode <NSObject>
- (id)collectionElement;
@end

@protocol UYTCollectionElement <NSObject>
- (id)owningNode;
- (UYTSizeRange)constrainedSize;
- (void)setConstrainedSize:(UYTSizeRange)range;
@end

static const CGFloat kUYTCardMargin = 32.0;        // room left beside a limited card: two 16 pt margins
static const CGFloat kUYTCardInnerPadding = 32.0;  // room inside a card around a picture that was offered no width limit
static const CGFloat kUYTUnbounded = 1.0e6;        // a maximum width above this means "no limit"
static const CGFloat kUYTNarrowestRow = 280.0;     // narrower than this is not a row across the screen: left alone
static const CGFloat kUYTFitTolerance = 0.5;       // this much wider than the room still fits (rounding)
static const unsigned char kUYTScrollHorizontal = 0x3; // ASScrollDirectionRight | ASScrollDirectionLeft
static const int kUYTFitLogMax = 5;                // debug lines per launch, for cards and for pictures each
static const int kUYTCardDepthMax = 8;             // cells inside cells that are followed (a row in a card, ...)

// On the thread that lays it out:
static __thread CGFloat tUYTRowWidth = 0;          // > 0 while a sideways row works out its height: the width it was given
static __thread CGFloat tUYTCardWidth = 0;         // > 0 while a card this file limited is laid out: its width
static __thread BOOL tUYTWidePicture = NO;         // a picture came out wider than the room it was offered

// The cells being laid out on this thread, with the card width to go back to when each is done.
typedef struct {
    const void *cell;
    CGFloat outerWidth;
} UYTCardEntry;

static __thread UYTCardEntry tUYTCards[kUYTCardDepthMax];
static __thread int tUYTCardDepth = 0;

static BOOL sUYTFitOn = YES;                       // kFitShelfCards, kept in memory (read on layout paths)
static BOOL sUYTAnyCardLimited = NO;               // no card has been limited in this session until this is set: no mark to look up
static CGFloat sUYTScreenWidth = 0;                // as last seen on the main thread; 0 until then
static Class sUYTELMCollectionNodeClass = Nil;
static Class sUYTELMCellNodeClass = Nil;
static int sUYTCardLogs = 0;
static int sUYTPictureLogs = 0;

static void UYTReadFitSwitch(void) {
    sUYTFitOn = IS_ENABLED(kFitShelfCards);
}

static BOOL UYTIsLimit(CGFloat width) {
    return width > 0 && width < kUYTUnbounded;   // false for NaN and infinity
}

// The widest a card may be in a row this wide; 0 when it is not a row across the screen.
static CGFloat UYTCardWidthForRow(CGFloat rowWidth) {
    if (!UYTIsLimit(rowWidth) || rowWidth < kUYTNarrowestRow) return 0;
    return rowWidth - kUYTCardMargin;
}

// The width to limit a cell to that is this wide by itself. 0 when it can be seen whole, at once or by scrolling the row: then it has
// to stay as it is.
static CGFloat UYTLimitForCard(CGFloat ownWidth, CGFloat rowWidth) {
    CGFloat screenWidth;
    __atomic_load(&sUYTScreenWidth, &screenWidth, __ATOMIC_RELAXED);
    return ownWidth > MAX(rowWidth, screenWidth) + kUYTFitTolerance ? UYTCardWidthForRow(rowWidth) : 0;
}

static UYTSizeRange UYTLimitWidth(UYTSizeRange range, CGFloat cardWidth) {
    range.max.width = cardWidth;
    if (range.min.width > cardWidth) range.min.width = cardWidth;
    return range;
}

static UYTSizeRange UYTOpenWidth(UYTSizeRange range) {
    range.min.width = 0;
    range.max.width = INFINITY;
    return range;
}

// A picture's size scaled down, with its proportions, to the room it has; unchanged when it fits.
static CGSize UYTFitPicture(CGSize size, CGFloat offeredWidth, CGFloat cardWidth) {
    if (cardWidth <= 0 || size.width <= 0 || size.height <= 0) return size;
    CGFloat room = (UYTIsLimit(offeredWidth) && offeredWidth <= cardWidth) ? offeredWidth : cardWidth - kUYTCardInnerPadding;
    if (room <= 0 || size.width <= room) return size;
    return CGSizeMake(room, size.height * room / size.width);
}

static BOOL UYTTakeLogTurn(int *counter) {
    if (__atomic_load_n(counter, __ATOMIC_RELAXED) >= kUYTFitLogMax) return NO;
    return __atomic_fetch_add(counter, 1, __ATOMIC_RELAXED) < kUYTFitLogMax;
}

// ---- Rows: the width of a sideways row is remembered on it, because its cells are measured on other threads as well.

#define kUYTRowWidthKey ((const void *)@selector(uytRowWidth))

static BOOL UYTIsSideways(id node) {
    if (![node respondsToSelector:@selector(scrollableDirections)]) return NO;
    return ([(id<UYTSidewaysRow>)node scrollableDirections] & kUYTScrollHorizontal) != 0;
}

static void UYTNoteRowWidth(id row, CGFloat width) {
    if (!UYTIsLimit(width)) return;   // not laid out yet, or no width of its own at the moment
    NSNumber *known = objc_getAssociatedObject(row, kUYTRowWidthKey);
    if (known && known.doubleValue == width) return;
    objc_setAssociatedObject(row, kUYTRowWidthKey, @(width), OBJC_ASSOCIATION_RETAIN);
}

// On the main thread, where the row's own bounds and the screen may be read.
static void UYTNoteRowBounds(id row) {
    if (!sUYTFitOn || ![NSThread isMainThread] || !UYTIsSideways(row)) return;
    CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
    __atomic_store(&sUYTScreenWidth, &screenWidth, __ATOMIC_RELAXED);
    UYTNoteRowWidth(row, [(id<UYTSidewaysRow>)row bounds].size.width);
}

// The width of the row a cell belongs to; 0 when it is not in a sideways Elements row, or the width is not known.
static CGFloat UYTWidthOfRow(id row) {
    if (!row || !sUYTELMCollectionNodeClass || ![row isKindOfClass:sUYTELMCollectionNodeClass]) return 0;
    NSNumber *width = objc_getAssociatedObject(row, kUYTRowWidthKey);
    return (width && UYTIsSideways(row)) ? width.doubleValue : 0;
}

// ---- Cards: the width a cell was limited to is kept on it (the mark).

#define kUYTCardLimitKey ((const void *)@selector(uytCardLimit))

static CGFloat UYTCardLimit(id cell) {
    if (!__atomic_load_n(&sUYTAnyCardLimited, __ATOMIC_RELAXED)) return 0;
    NSNumber *limit = objc_getAssociatedObject(cell, kUYTCardLimitKey);
    return limit ? limit.doubleValue : 0;
}

static void UYTSetCardLimit(id cell, CGFloat cardWidth, CGFloat ownWidth, CGFloat rowWidth) {
    if (UYTCardLimit(cell) == cardWidth) return;
    if (cardWidth > 0) __atomic_store_n(&sUYTAnyCardLimited, YES, __ATOMIC_RELAXED);
    objc_setAssociatedObject(cell, kUYTCardLimitKey, cardWidth > 0 ? @(cardWidth) : nil, OBJC_ASSOCIATION_RETAIN);
    if (cardWidth > 0 && UYTTakeLogTurn(&sUYTCardLogs)) {
        UYTDebugInfo(@"FitCards: a card that came out %.0f pt wide in a %.0f pt row limited to %.0f pt", ownWidth, rowWidth, cardWidth);
    }
}

// The range stored for a card this file limited before, after its limit changed or was taken away.
static void UYTUpdateStoredRange(id cell, CGFloat cardWidth) {
    id<UYTCollectionElement> element = [(id<UYTCellNode>)cell collectionElement];
    if (!element) return;
    UYTSizeRange range = [element constrainedSize];
    [element setConstrainedSize:cardWidth > 0 ? UYTLimitWidth(range, cardWidth) : UYTOpenWidth(range)];
}

// The width a limited card is being laid out at; 0 for every other cell, and while a limited card is asked for its own width.
static CGFloat UYTCardWidthInLayout(id cell, CGFloat maxWidth) {
    CGFloat limit = UYTCardLimit(cell);
    if (limit <= 0 || !UYTIsLimit(maxWidth)) return 0;
    return MIN(limit, maxWidth);
}

static BOOL UYTEnterCell(id cell, CGFloat cardWidth) {
    if (cardWidth <= 0 && tUYTCardDepth == 0) return NO;   // nothing to keep track of (nearly every cell)
    if (tUYTCardDepth >= kUYTCardDepthMax) return NO;
    tUYTCards[tUYTCardDepth].cell = (__bridge const void *)cell;
    tUYTCards[tUYTCardDepth].outerWidth = tUYTCardWidth;
    tUYTCardDepth++;
    tUYTCardWidth = cardWidth;   // 0 for an ordinary cell inside a card: its pictures are not the card's
    return YES;
}

// Back to the card width from before this cell (and anything entered after it on this thread).
static void UYTLeaveCell(id cell) {
    for (int i = tUYTCardDepth - 1; i >= 0; i--) {
        if (tUYTCards[i].cell != (__bridge const void *)cell) continue;
        tUYTCardWidth = tUYTCards[i].outerWidth;
        tUYTCardDepth = i;
        return;
    }
}

%group gFitShelfCards

// The size limits of the items are left as YouTube sets them; the calls are only used to learn how wide the row is.
%hook ELMCollectionNode

- (UYTSizeRange)collectionNode:(id)collectionNode constrainedSizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    UYTNoteRowBounds(self);
    return %orig;
}

- (UYTSizeRange)constrainedSizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    UYTNoteRowBounds(self);
    return %orig;
}

- (CGSize)calculateSizeThatFitsByMeasuringCells:(CGSize)constrainedSize onlyMeasureFirstCell:(BOOL)onlyFirstCell forCollectionType:(const void *)collectionType {
    if (!sUYTFitOn) return %orig;
    BOOL sideways = UYTIsSideways(self);
    if (sideways) UYTNoteRowWidth(self, constrainedSize.width);
    CGFloat outerRow = tUYTRowWidth;
    // 0 for a list that is not such a row: its cells are not cards of a row around it either.
    tUYTRowWidth = (sideways && UYTCardWidthForRow(constrainedSize.width) > 0) ? constrainedSize.width : 0;
    CGSize size = %orig;
    tUYTRowWidth = outerRow;
    return size;
}

%end

// Both methods are ASDisplayNode's own; an Elements cell only inherits them, and only Elements cells go further than the class
// check. (Substrate wraps a method a class only inherits in a stub that does not keep the floating-point argument registers, so no
// inherited method is hooked here.)
%hook ASDisplayNode

- (CGSize)measure:(UYTSizeRange)range {
    if (!sUYTFitOn || !sUYTELMCellNodeClass || ![(id)self isKindOfClass:sUYTELMCellNodeClass]) return %orig;

    CGFloat rowWidth = tUYTRowWidth;
    if (rowWidth > 0) {
        // The row is working out its height, and measures this cell at exactly the width of the row.
        BOOL outerPicture = tUYTWidePicture;
        tUYTRowWidth = 0;
        tUYTWidePicture = NO;
        CGSize size = CGSizeZero;
        BOOL limitedBefore = UYTCardLimit(self) > 0;
        if (!limitedBefore) size = %orig;
        if (limitedBefore || tUYTWidePicture) {
            CGFloat ownWidth = %orig(UYTOpenWidth(range)).width;
            CGFloat cardWidth = UYTLimitForCard(ownWidth, rowWidth);
            UYTSetCardLimit(self, cardWidth, ownWidth, rowWidth);
            if (limitedBefore) UYTUpdateStoredRange(self, cardWidth);
            size = %orig(cardWidth > 0 ? UYTLimitWidth(range, cardWidth) : range);
        }
        tUYTWidePicture = outerPicture;
        tUYTRowWidth = rowWidth;
        return size;
    }

    // A width that was set, by the app or (for a card that was limited before) by this file, stays.
    if (UYTIsLimit(range.max.width)) return %orig;
    id<UYTCollectionElement> element = [(id<UYTCellNode>)self collectionElement];
    rowWidth = UYTWidthOfRow([element owningNode]);
    if (rowWidth <= 0) return %orig;

    CGSize size = %orig;
    CGFloat cardWidth = UYTLimitForCard(size.width, rowWidth);
    if (cardWidth <= 0) {
        if (UYTCardLimit(self) > 0) {
            UYTSetCardLimit(self, 0, size.width, rowWidth);
            [element setConstrainedSize:range];
        }
        return size;   // it fits: exactly what YouTube got from its own call
    }
    UYTSizeRange limited = UYTLimitWidth(range, cardWidth);
    UYTSetCardLimit(self, cardWidth, size.width, rowWidth);
    [element setConstrainedSize:limited];
    return %orig(limited);
}

// Without Yoga2, a cell is laid out here.
- (id)calculateLayoutThatFits:(UYTSizeRange)constrainedSize restrictedToSize:(UYTLayoutElementSize)size relativeToParentSize:(CGSize)parentSize {
    if (!sUYTFitOn || !__atomic_load_n(&sUYTAnyCardLimited, __ATOMIC_RELAXED) || !sUYTELMCellNodeClass || ![(id)self isKindOfClass:sUYTELMCellNodeClass]) return %orig;
    BOOL entered = UYTEnterCell(self, UYTCardWidthInLayout(self, constrainedSize.max.width));
    id layout = %orig;
    if (entered) UYTLeaveCell(self);
    return layout;
}

%end

// With Yoga2, a cell is laid out between these two calls (its own methods).
%hook ELMCellNode

- (void)willCalculateLayout:(UYTSizeRange)range {
    %orig;
    if (sUYTFitOn) UYTEnterCell(self, UYTCardWidthInLayout(self, range.max.width));
}

- (void)didCalculateLayout:(UYTSizeRange)range {
    if (tUYTCardDepth > 0) UYTLeaveCell(self);
    %orig;
}

%end

%hook ELMImageNode

- (CGSize)calculateSizeThatFits:(CGSize)constrainedSize {
    CGSize size = %orig;
    if (UYTIsLimit(constrainedSize.width) && size.width > constrainedSize.width + kUYTFitTolerance) tUYTWidePicture = YES;
    CGFloat cardWidth = tUYTCardWidth;
    if (cardWidth <= 0 || !sUYTFitOn) return size;
    CGSize fitted = UYTFitPicture(size, constrainedSize.width, cardWidth);
    if ((fitted.width != size.width || fitted.height != size.height) && UYTTakeLogTurn(&sUYTPictureLogs)) {
        UYTDebugInfo(@"FitCards: a picture in a card scaled from %.0fx%.0f to %.0fx%.0f pt (offered width %.0f, card %.0f)", size.width, size.height, fitted.width, fitted.height, UYTIsLimit(constrainedSize.width) ? constrainedSize.width : -1, cardWidth);
    }
    return fitted;
}

%end

%end

%ctor {
    sUYTELMCollectionNodeClass = objc_getClass("ELMCollectionNode");
    sUYTELMCellNodeClass = objc_getClass("ELMCellNode");
    UYTReadFitSwitch();
    [[NSNotificationCenter defaultCenter] addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        UYTReadFitSwitch();
    }];
    %init(gFitShelfCards);
}
