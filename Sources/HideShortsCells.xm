// Hides Shorts in the feeds one item at a time, so that no blank space is left where they were.
//
// Why this exists: uYou's "Hide Shorts Cells" switch (key removeShortsCell) does not take Shorts out of the feed. uYou hooks
// -[YTIElementRenderer elementData] and returns nothing for an element that looks like a Shorts cell. The cell is still in the list,
// at its full size, with nothing in it. In a row that mixes videos and Shorts that leaves a blank gap between the videos.
//
// It was written for the blank gaps reported in the History row of the You tab. Those turned out to come from this fork's own
// uYouPlusFitShelfCards.xm, which stretched every item of a sideways row (see there); this filter was not what fixed them.
//
// What this file does instead:
//  1. Shorts items are taken out of the feed's data before anything is drawn, in the same places as the ad and "YouTube featured"
//     filters: the section arrays that the feed controller receives and the entries of an array section. Only the Shorts items go,
//     not the shelf or section around them, so a row that mixes Shorts and videos keeps its videos. A row or section that has
//     nothing left is dropped. No cell is created for a Shorts item, so there is no gap.
//  2. uYou's own blanking is held off. uYou installs its hook at launch, and only when it reads removeShortsCell as on. This
//     file answers "off" to that one read (only until the app's main queue starts running), so uYou does not install the hook.
//     Everything else sees the real value: the filter below and uYou's settings screen read it after launch.
//
// The filter is on when uYou's "Hide Shorts Cells" (removeShortsCell) or uYouEnhanced's own key (hideShortsCells, which has no switch
// in this build) is on. It is read each time a feed section arrives, so it takes effect on the next feed load. Shorts shown
// through other screens that do not go through these two places are not removed, and since uYou's hook is held off they are
// shown instead of blanked.
//
// Whether a renderer is a Shorts item is decided by UYTFeedText.h (a search of the serialized renderer for "shorts_shelf" and
// "shorts_video_cell", remembered per renderer), the same names the filter in uYouPlus.xm always used.
//
// Not confirmed on a device: that Shorts items in the History row carry one of those names. The debug report has a "SHORTS FILTER"
// section that says which switches are on, whether uYou's read was held off, and how many items this filter has removed.
#import "uYouPlus.h"
#import "UYTLog.h"
#import "UYTFeedText.h"

// uYou's key (Settings > uYou > "Hide Shorts Cells") and uYouEnhanced's older one.
static NSString *const kUYouRemoveShortsCellKey = @"removeShortsCell";
static NSString *const kLegacyHideShortsCellsKey = @"hideShortsCells";

// Debug lines about removals: this many per launch, then only the counters (shown in the report) go on.
static const unsigned long kShortsLogMax = 10;

static unsigned long sShortsLogged = 0;
static unsigned long sShortsBatches = 0;         // arrays of sections checked while the filter was on
static unsigned long sShortsEntryBatches = 0;    // arrays of entries checked while the filter was on
static unsigned long sShortsItemsRemoved = 0;    // Shorts items taken out of shelves, sections and entry arrays
static unsigned long sShortsSectionsRemoved = 0; // sections and shelves dropped because nothing was left in them
static unsigned long sShortsMaskReads = 0;       // times uYou's read of removeShortsCell was answered "off" at launch
static int sShortsMaskActive = 0;                // 1 from launch until the main queue starts running

// The stored value of a switch, read without going through -boolForKey: (which answers "off" for uYou's key during launch).
static BOOL UYTShortsFlag(NSString *key) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return [value respondsToSelector:@selector(boolValue)] && [value boolValue];
}

static BOOL UYTHideShortsOn(void) {
    return UYTShortsFlag(kUYouRemoveShortsCellKey) || UYTShortsFlag(kLegacyHideShortsCellsKey);
}

static NSString *UYTShortsSwitchText(NSString *key) {
    if (![[NSUserDefaults standardUserDefaults] objectForKey:key]) return @"not set (off)";
    return UYTShortsFlag(key) ? @"ON" : @"off";
}

// The element renderer inside an entry of a shelf, a section or an array section (or the element renderer itself).
static id UYTShortsElementOf(id entry) {
    if (!entry) return nil;
    if ([entry isKindOfClass:%c(YTIElementRenderer)]) return entry;
    if ([entry isKindOfClass:%c(YTIItemSectionSupportedRenderers)]) return ((YTIItemSectionSupportedRenderers *)entry).elementRenderer;
    if ([entry isKindOfClass:%c(YTIHorizontalListSupportedRenderers)]) return ((YTIHorizontalListSupportedRenderers *)entry).elementRenderer;
    return nil;
}

// A Shorts item: a Shorts cell, or the element of a Shorts shelf.
static BOOL UYTIsShortsEntry(id entry) {
    id element = nil;
    @try {
        element = UYTShortsElementOf(entry);
    } @catch (id exception) {
        return NO;
    }
    return element != nil && UYTFeedHas(element, UYTFeedFlagShortsShelf | UYTFeedFlagShortsCell);
}

static void UYTNoteShortsRemoved(const char *where, NSUInteger items, NSUInteger sections) {
    if (items == 0 && sections == 0) return;
    __atomic_fetch_add(&sShortsItemsRemoved, (unsigned long)items, __ATOMIC_RELAXED);
    __atomic_fetch_add(&sShortsSectionsRemoved, (unsigned long)sections, __ATOMIC_RELAXED);
    if (__atomic_load_n(&sShortsLogged, __ATOMIC_RELAXED) >= kShortsLogMax) return;
    if (__atomic_fetch_add(&sShortsLogged, 1, __ATOMIC_RELAXED) >= kShortsLogMax) return;
    UYTDebugInfo(@"HideShorts removed %lu item(s) and %lu whole section(s) in %s", (unsigned long)items, (unsigned long)sections, where);
}

// Takes the Shorts items out of one section (in place) and answers YES when the section has nothing left and should be dropped.
// *removed is increased by the number of items taken out.
static BOOL UYTStripShortsFromSection(id section, NSUInteger *removed) {
    @try {
        if ([section isKindOfClass:%c(YTIShelfRenderer)]) {
            NSMutableArray *items = ((YTIShelfRenderer *)section).content.horizontalListRenderer.itemsArray;
            if (![items isKindOfClass:[NSArray class]] || items.count == 0) return NO;
            NSIndexSet *shorts = [items indexesOfObjectsPassingTest:^BOOL(id item, NSUInteger index, BOOL *stop) {
                return UYTIsShortsEntry(item);
            }];
            if (shorts.count == 0) return NO;
            [items removeObjectsAtIndexes:shorts];
            *removed += shorts.count;
            return items.count == 0;
        }
        if ([section isKindOfClass:%c(YTIItemSectionRenderer)]) {
            NSMutableArray *contents = ((YTIItemSectionRenderer *)section).contentsArray;
            if (![contents isKindOfClass:[NSArray class]] || contents.count == 0) return NO;
            NSIndexSet *shorts = [contents indexesOfObjectsPassingTest:^BOOL(id item, NSUInteger index, BOOL *stop) {
                return UYTIsShortsEntry(item);
            }];
            if (shorts.count > 0) {
                [contents removeObjectsAtIndexes:shorts];
                *removed += shorts.count;
                return contents.count == 0;
            }
            // A small section that names a Shorts shelf in its own fields (not in an element) is a Shorts shelf as a whole. Long
            // sections are lists of videos and are only ever cut item by item above.
            if (contents.count <= 3 && UYTFeedHas(section, UYTFeedFlagShortsShelf)) return YES;
        }
    } @catch (id exception) {
        return NO;
    }
    return NO;
}

// The same array when no section has to be dropped (Shorts items taken out of a section stay out of it either way: they are
// removed in place), otherwise a mutable copy without the emptied sections.
static NSArray *UYTWithoutShorts(NSArray *sections, const char *where) {
    if (![sections isKindOfClass:[NSArray class]] || sections.count == 0 || !UYTHideShortsOn()) return sections;
    __atomic_fetch_add(&sShortsBatches, 1, __ATOMIC_RELAXED);
    @try {
        __block NSUInteger removedItems = 0;
        NSIndexSet *dropped = [sections indexesOfObjectsPassingTest:^BOOL(id section, NSUInteger index, BOOL *stop) {
            NSUInteger removedHere = 0;
            BOOL drop = UYTStripShortsFromSection(section, &removedHere);
            removedItems += removedHere;
            return drop;
        }];
        UYTNoteShortsRemoved(where, removedItems, dropped.count);
        if (dropped.count == 0) return sections;
        NSMutableArray *kept = [sections mutableCopy];
        [kept removeObjectsAtIndexes:dropped];
        return kept;
    } @catch (id exception) {
        return sections;  // whatever went wrong, the feed goes on exactly as YouTube built it
    }
}

// Entries of an array section (the elements that become its cells): the same array when none is a Shorts item.
static NSArray *UYTEntriesWithoutShorts(NSArray *entries) {
    if (![entries isKindOfClass:[NSArray class]] || entries.count == 0 || !UYTHideShortsOn()) return entries;
    __atomic_fetch_add(&sShortsEntryBatches, 1, __ATOMIC_RELAXED);
    @try {
        NSIndexSet *shorts = [entries indexesOfObjectsPassingTest:^BOOL(id entry, NSUInteger index, BOOL *stop) {
            return UYTIsShortsEntry(entry);
        }];
        if (shorts.count == 0) return entries;
        UYTNoteShortsRemoved("section entries", shorts.count, 0);
        NSMutableArray *kept = [entries mutableCopy];
        [kept removeObjectsAtIndexes:shorts];
        return kept;
    } @catch (id exception) {
        return entries;
    }
}

// For the debug report (UYTLog.xm).
NSString *UYTShortsReportSection(void) {
    NSMutableString *report = [NSMutableString string];
    [report appendString:@"---- SHORTS FILTER ----\n"];
    [report appendFormat:@"  uYou \"Hide Shorts Cells\" (removeShortsCell) : %@\n", UYTShortsSwitchText(kUYouRemoveShortsCellKey)];
    [report appendFormat:@"  hideShortsCells (uYouEnhanced, no switch)    : %@\n", UYTShortsSwitchText(kLegacyHideShortsCellsKey)];
    [report appendFormat:@"  filter active                                : %@\n", UYTHideShortsOn() ? @"yes" : @"no"];
    unsigned long reads = __atomic_load_n(&sShortsMaskReads, __ATOMIC_RELAXED);
    [report appendFormat:@"  uYou's launch-time read of its switch        : %@\n",
        reads ? [NSString stringWithFormat:@"answered \"off\" %lu time(s), so uYou did not install its blanking hook", reads]
              : @"not seen (uYou did not read it, or read it before this tweak loaded)"];
    [report appendFormat:@"  this launch: %lu feed batch(es) and %lu entry batch(es) checked, %lu Shorts item(s) removed, %lu whole section(s) dropped\n",
        __atomic_load_n(&sShortsBatches, __ATOMIC_RELAXED), __atomic_load_n(&sShortsEntryBatches, __ATOMIC_RELAXED),
        __atomic_load_n(&sShortsItemsRemoved, __ATOMIC_RELAXED), __atomic_load_n(&sShortsSectionsRemoved, __ATOMIC_RELAXED)];
    return [report copy];
}

%group gHideShortsMask

// uYou decides at launch whether to install its blanking hook, by reading removeShortsCell. Answer "off" to that read while the
// app is still starting up (the flag is cleared as soon as the main queue runs). Every other key, and every later read, passes through.
%hook NSUserDefaults

- (BOOL)boolForKey:(NSString *)key {
    if (__atomic_load_n(&sShortsMaskActive, __ATOMIC_RELAXED) && [key isEqualToString:kUYouRemoveShortsCellKey]) {
        __atomic_fetch_add(&sShortsMaskReads, 1, __ATOMIC_RELAXED);
        return NO;
    }
    return %orig;
}

%end

%end

%group gHideShortsCells

%hook YTInnerTubeCollectionViewController

- (void)displaySectionsWithReloadingSectionControllerByRenderer:(id)renderer {
    if (UYTHideShortsOn()) {
        @try {
            NSArray *current = [self valueForKey:@"_sectionRenderers"];
            NSArray *kept = UYTWithoutShorts(current, "displaySections");
            if (kept != current) [self setValue:kept forKey:@"_sectionRenderers"];
        } @catch (id exception) {}
    }
    %orig;
}

- (void)addSectionsFromArray:(NSArray *)array {
    %orig(UYTWithoutShorts(array, "addSections"));
}

%end

%hook YTArraySectionViewModel

- (id)initWithEntries:(NSArray *)entries {
    return %orig(UYTEntriesWithoutShorts(entries));
}

- (id)initWithTransform:(id)transform entries:(NSArray *)entries {
    return %orig(transform, UYTEntriesWithoutShorts(entries));
}

- (void)insertEntries:(NSArray *)entries atIndex:(NSUInteger)index {
    NSArray *kept = UYTEntriesWithoutShorts(entries);
    if (kept.count) %orig(kept, index);
}

- (void)replaceEntry:(id)oldEntry withEntry:(id)newEntry {
    if (UYTHideShortsOn() && UYTIsShortsEntry(newEntry)) return;
    %orig;
}

%end

%end

%ctor {
    // The mask goes in first, before uYou's own constructor runs (uYouEnhanced.dylib is loaded before uYou.dylib).
    __atomic_store_n(&sShortsMaskActive, 1, __ATOMIC_RELAXED);
    %init(gHideShortsMask);
    dispatch_async(dispatch_get_main_queue(), ^{
        __atomic_store_n(&sShortsMaskActive, 0, __ATOMIC_RELAXED);
    });
    // The switches are read each time a feed section arrives, so the filter group is always installed.
    %init(gHideShortsCells);
}
