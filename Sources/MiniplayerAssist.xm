// Miniplayer: tapping the small floating video should bring it back to full size.
//
// Reported on YouTube 21.38.2: once the player has been shrunk to the miniplayer there is no way to bring it back up. The cause
// is not known. Reading the app showed what a tap on the miniplayer is supposed to do:
//
//   tap recognizer on YTWatchFloatingMiniplayerWithPersistentControlsView  (-didTapToExpand)
//     -> its observer, YTWatchFloatingMiniplayerViewController            (-miniplayerViewDidTapExpand:)
//     -> its delegate, YTWatchLayerViewController                          (-minibarViewControllerDidRequestWatchExpansion)
//     -> -expandWatchFlowWithAnimationStyle:, which does nothing at all unless -canExpandWatchFlow is YES and
//        -currentWatchController is not nil
//
// Any link of that chain can be dead without a visible error, and none of the tweak's default settings touches it. So this file
// does two things, and neither changes what YouTube does when its own tap works:
//
//  1. It records the chain. Each link counts and leaves a line (with the layout, canExpandWatchFlow and the watch controller at that
//     moment). The debug report has them under "MINIPLAYER", so one export after a few taps on the miniplayer shows which link is dead.
//
//  2. The expand assist (switch kMiniplayerExpandAssist, on by default). A tap that no recognizer claimed is handed on by UIKit to
//     the view under the finger and its superviews as an ordinary touch (a recognizer that recognizes a tap cancels the view's touches
//     instead). When such a touch ends on the miniplayer as a short, still tap, and YouTube has not started to expand the
//     miniplayer by itself within a moment, the assist calls the app's own -didTapToExpand, and if that does not get as far as the
//     watch layer controller, asks the layer controller to expand directly. It runs the app's own methods in the order the app runs
//     them. It cannot help when the tap is claimed and the expand is then refused (canExpandWatchFlow NO, no watch controller):
//     the report shows that case.
//
// This is a best effort. It has not been tried on a device. If it makes the miniplayer misbehave, turn the switch off.
#import "uYouPlus.h"
#import "UYTLog.h"
#import "UYTCastRuntime.h"
#import <objc/message.h>
#import <objc/runtime.h>

static const NSUInteger kMiniplayerEventCap = 60;       // lines kept for the report
static const NSTimeInterval kAssistDelay = 0.6;         // seconds YouTube gets to handle a tap before the assist steps in
static const NSTimeInterval kAssistRecheckDelay = 0.5;  // seconds after the assist's first try before it asks the layer controller itself
static const NSTimeInterval kAssistCooldown = 1.5;      // no second assist within this time
static const NSTimeInterval kTapMaxDuration = 0.45;     // a longer touch is a press, not a tap
static const double kTapSlop = 12.0;                    // points a finger may move and still be a tap

static unsigned long sMPTouchesBegan = 0;     // touches that reached the miniplayer view
static unsigned long sMPTouchesEnded = 0;
static unsigned long sMPTouchesCancelled = 0; // a recognizer claimed the touch
static unsigned long sMPNativeTaps = 0;       // -didTapToExpand from YouTube's own tap recognizer
static unsigned long sMPControllerTaps = 0;   // -[YTWatchFloatingMiniplayerViewController miniplayerViewDidTapExpand:]
static unsigned long sMPLayerRequests = 0;    // -[YTWatchLayerViewController minibarViewControllerDidRequestWatchExpansion]
static unsigned long sMPExpandCalls = 0;      // -[YTWatchLayerViewController expandWatchFlowWithAnimationStyle:]
static unsigned long sMPExpandBlocked = 0;    // ... of which YouTube would refuse (cannot expand, or no watch controller)
static unsigned long sMPAssistFired = 0;
static unsigned long sMPAssistSkipped = 0;
static int sMPAssistFiring = 0;               // 1 while the assist itself calls -didTapToExpand
static NSTimeInterval sMPAssistCooldownUntil = 0;

// The finger being followed (touch events arrive on the main thread, so no lock).
static BOOL sMPTracking = NO;
static CGPoint sMPTouchStart;
static NSTimeInterval sMPTouchStartTime = 0;
static unsigned long sMPNativeAtBegin = 0;  // the counters when the finger went down: a tap that YouTube handles after that is seen
static unsigned long sMPLayerAtBegin = 0;
static BOOL sMPHooksInstalled = NO;

static NSMutableArray<NSString *> *sMPEvents;
static NSTimeInterval sMPEventsStart = 0;
static NSUInteger sMPEventsDropped = 0;

static NSObject *UYTMPLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lock = [NSObject new];
        sMPEvents = [NSMutableArray array];
    });
    return lock;
}

static void UYTMPEvent(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void UYTMPEvent(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *text = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    NSObject *lock = UYTMPLock();
    @synchronized (lock) {
        if (sMPEventsStart == 0) sMPEventsStart = now;
        if (sMPEvents.count >= kMiniplayerEventCap) {
            [sMPEvents removeObjectAtIndex:0];
            sMPEventsDropped++;
        }
        [sMPEvents addObject:[NSString stringWithFormat:@"+%.3fs %@", now - sMPEventsStart, text]];
    }
}

static NSInteger UYTMPInteger(id target, NSString *selectorName, NSInteger fallback) {
    SEL sel = NSSelectorFromString(selectorName);
    if (!target || ![target respondsToSelector:sel]) return fallback;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(target, sel);
}

// A property or instance variable read through key-value coding; nil when it cannot be read.
static id UYTMPValue(id object, NSString *key) {
    if (!object) return nil;
    @try {
        return [object valueForKey:key];
    } @catch (id exception) {
        return nil;
    }
}

static NSString *UYTMPClassName(id object) {
    return object ? NSStringFromClass([object class]) : @"nil";
}

static BOOL UYTMPCastConnected(void) {
    return UYTCastBool(UYTCastSharedInstance(@"MDXSessionManager"), @"isConnectedToScreen", NO);
}

// What the watch layer controller says about expanding, for the report.
static NSString *UYTMPLayerState(id layerController) {
    if (!layerController) return @"layer controller: not found";
    return [NSString stringWithFormat:@"layout=%ld canExpandWatchFlow=%d watchController=%@ castConnected=%d",
            (long)UYTMPInteger(layerController, @"watchViewLayout", -1), UYTCastBool(layerController, @"canExpandWatchFlow", NO) ? 1 : 0,
            UYTCastObject(layerController, @"currentWatchController") ? @"yes" : @"NO", UYTMPCastConnected() ? 1 : 0];
}

// The watch layer controller that owns the miniplayer: the first one up the responder chain from the miniplayer view.
static id UYTMPLayerControllerFor(UIResponder *start) {
    Class layerClass = NSClassFromString(@"YTWatchLayerViewController");
    if (!layerClass) return nil;
    UIResponder *responder = start;
    for (int hops = 0; responder && hops < 80; hops++) {
        if ([responder isKindOfClass:layerClass]) return responder;
        responder = [responder nextResponder];
    }
    return nil;
}

// ---------------------------------------------------------------------------------------------------- the assist

static void UYTMPRunAssist(UIView *view, unsigned long nativeAtTouch, unsigned long layerAtTouch) {
    if (!view) return;
    if (__atomic_load_n(&sMPNativeTaps, __ATOMIC_RELAXED) != nativeAtTouch || __atomic_load_n(&sMPLayerRequests, __ATOMIC_RELAXED) != layerAtTouch) {
        __atomic_fetch_add(&sMPAssistSkipped, 1, __ATOMIC_RELAXED);
        UYTMPEvent(@"assist: YouTube handled the tap itself, nothing to do");
        return;
    }
    if (!view.window || view.hidden || view.alpha < 0.01) {
        __atomic_fetch_add(&sMPAssistSkipped, 1, __ATOMIC_RELAXED);
        UYTMPEvent(@"assist: the miniplayer is gone or hidden, nothing to do");
        return;
    }
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    if (now < sMPAssistCooldownUntil) {
        __atomic_fetch_add(&sMPAssistSkipped, 1, __ATOMIC_RELAXED);
        UYTMPEvent(@"assist: another assist ran a moment ago, skipped");
        return;
    }
    sMPAssistCooldownUntil = now + kAssistCooldown;
    __atomic_fetch_add(&sMPAssistFired, 1, __ATOMIC_RELAXED);
    id layerController = UYTMPLayerControllerFor(view);
    UYTMPEvent(@"assist: nobody handled the tap, calling didTapToExpand. %@", UYTMPLayerState(layerController));
    unsigned long layerBefore = __atomic_load_n(&sMPLayerRequests, __ATOMIC_RELAXED);  // before the call: it may reach the layer controller at once
    SEL tapSelector = NSSelectorFromString(@"didTapToExpand");
    if ([view respondsToSelector:tapSelector]) {
        __atomic_store_n(&sMPAssistFiring, 1, __ATOMIC_RELAXED);
        @try {
            ((void (*)(id, SEL))objc_msgSend)(view, tapSelector);
        } @catch (id exception) {
            UYTDebugWarn(@"Miniplayer assist: didTapToExpand raised %@", exception);
        }
        __atomic_store_n(&sMPAssistFiring, 0, __ATOMIC_RELAXED);
    }
    __weak UIView *weakView = view;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAssistRecheckDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *again = weakView;
        if (__atomic_load_n(&sMPLayerRequests, __ATOMIC_RELAXED) != layerBefore) {
            UYTMPEvent(@"assist: the request reached the layer controller");
            return;
        }
        id layer = UYTMPLayerControllerFor(again);
        SEL requestSelector = NSSelectorFromString(@"minibarViewControllerDidRequestWatchExpansion");
        if (!layer || ![layer respondsToSelector:requestSelector]) {
            UYTMPEvent(@"assist: the request never reached the layer controller and none was found to ask directly");
            return;
        }
        UYTMPEvent(@"assist: the request did not reach the layer controller, asking it directly. %@", UYTMPLayerState(layer));
        @try {
            ((void (*)(id, SEL))objc_msgSend)(layer, requestSelector);
        } @catch (id exception) {
            UYTDebugWarn(@"Miniplayer assist: the direct request raised %@", exception);
        }
    });
}

static void UYTMPScheduleAssist(UIView *view) {
    if (!IS_ENABLED(kMiniplayerExpandAssist)) {
        UYTMPEvent(@"tap not assisted: the Miniplayer expand assist switch is off");
        return;
    }
    unsigned long nativeAtTouch = sMPNativeAtBegin;
    unsigned long layerAtTouch = sMPLayerAtBegin;
    __weak UIView *weakView = view;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAssistDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UYTMPRunAssist(weakView, nativeAtTouch, layerAtTouch);
    });
}

static void UYTMPTouchBegan(UIView *view, NSSet *touches, UIEvent *event) {
    __atomic_fetch_add(&sMPTouchesBegan, 1, __ATOMIC_RELAXED);
    UITouch *touch = [touches anyObject];
    sMPTracking = touch != nil && touches.count == 1 && event.allTouches.count == 1;
    sMPNativeAtBegin = __atomic_load_n(&sMPNativeTaps, __ATOMIC_RELAXED);
    sMPLayerAtBegin = __atomic_load_n(&sMPLayerRequests, __ATOMIC_RELAXED);
    if (sMPTracking) {
        sMPTouchStart = [touch locationInView:view];
        sMPTouchStartTime = touch.timestamp;
    }
    UYTMPEvent(@"touch began, finger on a %@ (single finger: %d)", UYTMPClassName(touch.view), sMPTracking ? 1 : 0);
}

static void UYTMPTouchEnded(UIView *view, NSSet *touches) {
    __atomic_fetch_add(&sMPTouchesEnded, 1, __ATOMIC_RELAXED);
    UITouch *touch = [touches anyObject];
    BOOL wasTracking = sMPTracking;
    sMPTracking = NO;
    if (!touch || !wasTracking || touches.count != 1) {
        UYTMPEvent(@"touch ended, not a single-finger tap");
        return;
    }
    CGPoint end = [touch locationInView:view];
    double dx = end.x - sMPTouchStart.x, dy = end.y - sMPTouchStart.y;
    NSTimeInterval duration = touch.timestamp - sMPTouchStartTime;
    BOOL moved = dx * dx + dy * dy > kTapSlop * kTapSlop;
    BOOL inside = CGRectContainsPoint(view.bounds, end);
    UYTMPEvent(@"touch ended (nobody claimed it) on a %@: moved=%d duration=%.2fs inside=%d", UYTMPClassName(touch.view), moved ? 1 : 0, duration, inside ? 1 : 0);
    if (moved || !inside || duration > kTapMaxDuration) return;
    UYTMPScheduleAssist(view);
}

// ---------------------------------------------------------------------------------------------------- the report

static NSString *UYTMPSwitch(NSString *key) {
    return IS_ENABLED(key) ? @"ON" : @"off";
}

// For the debug report (UYTLog.xm).
NSString *UYTMiniplayerReportSection(void) {
    NSMutableString *report = [NSMutableString string];
    [report appendString:@"---- MINIPLAYER ----\n"];
    [report appendFormat:@"  floating miniplayer in this YouTube        : %@\n", NSClassFromString(@"YTWatchFloatingMiniplayerViewController") ? @"yes" : @"NO (class missing)"];
    [report appendFormat:@"  miniplayer hooks installed                 : %@\n", sMPHooksInstalled ? @"yes" : @"NO (a class or method this tweak hooks is missing in this YouTube)"];
    [report appendFormat:@"  Miniplayer expand assist (this tweak)      : %@\n", UYTMPSwitch(kMiniplayerExpandAssist)];
    [report appendFormat:@"  New miniplayer style                       : %@\n", UYTMPSwitch(kBigYTMiniPlayer)];
    [report appendFormat:@"  Enable miniplayer for all videos           : %@\n", UYTMPSwitch(kYTMiniPlayer)];
    [report appendFormat:@"  Keep casting on the Cast connection        : %@ (cast connected now: %@)\n",
        (IS_ENABLED(kFixCasting) && IS_ENABLED(kCastingStayOnCast)) ? @"ON" : @"off", UYTMPCastConnected() ? @"yes" : @"no"];
    [report appendFormat:@"  touches on the miniplayer view             : %lu began, %lu ended unclaimed, %lu claimed by a recognizer\n",
        __atomic_load_n(&sMPTouchesBegan, __ATOMIC_RELAXED), __atomic_load_n(&sMPTouchesEnded, __ATOMIC_RELAXED), __atomic_load_n(&sMPTouchesCancelled, __ATOMIC_RELAXED)];
    [report appendFormat:@"  YouTube's own expand tap (didTapToExpand)  : %lu\n", __atomic_load_n(&sMPNativeTaps, __ATOMIC_RELAXED)];
    [report appendFormat:@"  miniplayer controller got the tap          : %lu\n", __atomic_load_n(&sMPControllerTaps, __ATOMIC_RELAXED)];
    [report appendFormat:@"  layer controller asked to expand           : %lu\n", __atomic_load_n(&sMPLayerRequests, __ATOMIC_RELAXED)];
    [report appendFormat:@"  expandWatchFlow ran / refused              : %lu / %lu\n",
        __atomic_load_n(&sMPExpandCalls, __ATOMIC_RELAXED) - __atomic_load_n(&sMPExpandBlocked, __ATOMIC_RELAXED), __atomic_load_n(&sMPExpandBlocked, __ATOMIC_RELAXED)];
    [report appendFormat:@"  assist: stepped in %lu time(s), stayed out %lu time(s)\n",
        __atomic_load_n(&sMPAssistFired, __ATOMIC_RELAXED), __atomic_load_n(&sMPAssistSkipped, __ATOMIC_RELAXED)];
    NSString *events = nil;
    NSObject *lock = UYTMPLock();
    @synchronized (lock) {
        if (sMPEvents.count) {
            NSString *dropped = sMPEventsDropped ? [NSString stringWithFormat:@"(%lu older line(s) dropped)\n", (unsigned long)sMPEventsDropped] : @"";
            events = [dropped stringByAppendingString:[sMPEvents componentsJoinedByString:@"\n"]];
        }
    }
    if (events.length) {
        [report appendString:@"  What happened, in order (+ seconds since the first miniplayer event):\n"];
        [report appendString:events];
        [report appendString:@"\n"];
    } else {
        [report appendString:@"  no touch or tap on the miniplayer has been seen in this session yet.\n"];
    }
    return [report copy];
}

// ---------------------------------------------------------------------------------------------------- the hooks

%group gMiniplayerAssist

%hook YTWatchFloatingMiniplayerWithPersistentControlsView

- (void)didTapToExpand {
    if (__atomic_load_n(&sMPAssistFiring, __ATOMIC_RELAXED)) {
        UYTMPEvent(@"didTapToExpand called by the assist (observer: %@)", UYTMPClassName(UYTMPValue(self, @"observer")));
    } else {
        __atomic_fetch_add(&sMPNativeTaps, 1, __ATOMIC_RELAXED);
        UYTMPEvent(@"YouTube's own expand tap fired (observer: %@)", UYTMPClassName(UYTMPValue(self, @"observer")));
    }
    %orig;
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    %orig;
    UYTMPTouchBegan((UIView *)self, touches, event);
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    %orig;
    UYTMPTouchEnded((UIView *)self, touches);
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    %orig;
    __atomic_fetch_add(&sMPTouchesCancelled, 1, __ATOMIC_RELAXED);
    sMPTracking = NO;
    UYTMPEvent(@"touch claimed by a recognizer (YouTube's own handling took it)");
}

%end

%hook YTWatchFloatingMiniplayerViewController

- (void)miniplayerViewDidTapExpand:(id)view {
    __atomic_fetch_add(&sMPControllerTaps, 1, __ATOMIC_RELAXED);
    UYTMPEvent(@"miniplayer controller got the expand tap (its delegate: %@)", UYTMPClassName(UYTMPValue(self, @"delegate")));
    %orig;
}

%end

%hook YTWatchLayerViewController

- (void)minibarViewControllerDidRequestWatchExpansion {
    __atomic_fetch_add(&sMPLayerRequests, 1, __ATOMIC_RELAXED);
    UYTMPEvent(@"layer controller asked to expand. %@", UYTMPLayerState(self));
    %orig;
}

- (void)expandWatchFlowWithAnimationStyle:(NSInteger)style {
    __atomic_fetch_add(&sMPExpandCalls, 1, __ATOMIC_RELAXED);
    BOOL allowed = UYTCastBool(self, @"canExpandWatchFlow", NO) && UYTCastObject(self, @"currentWatchController") != nil;
    if (!allowed) __atomic_fetch_add(&sMPExpandBlocked, 1, __ATOMIC_RELAXED);
    UYTMPEvent(@"expandWatchFlow style=%ld: %@. %@", (long)style, allowed ? @"runs" : @"REFUSED by YouTube", UYTMPLayerState(self));
    %orig;
}

%end

%end

static BOOL UYTMPHas(NSString *className, NSString *selectorName) {
    Class cls = NSClassFromString(className);
    return cls != nil && [cls instancesRespondToSelector:NSSelectorFromString(selectorName)];
}

%ctor {
    // Every method that is hooked above has to exist, as the app has it: a hook on a method that does not exist would add one.
    // On a YouTube version without the floating miniplayer nothing is hooked.
    if (UYTMPHas(@"YTWatchFloatingMiniplayerWithPersistentControlsView", @"didTapToExpand") &&
        UYTMPHas(@"YTWatchFloatingMiniplayerViewController", @"miniplayerViewDidTapExpand:") &&
        UYTMPHas(@"YTWatchLayerViewController", @"minibarViewControllerDidRequestWatchExpansion") &&
        UYTMPHas(@"YTWatchLayerViewController", @"expandWatchFlowWithAnimationStyle:")) {
        // The switch is read when a tap ends, so the group is installed either way (the counters work with the switch off too).
        sMPHooksInstalled = YES;
        %init(gMiniplayerAssist);
    } else {
        UYTDebugInfo(@"MiniplayerAssist: this YouTube does not have the floating miniplayer's expand chain, nothing hooked");
    }
}
