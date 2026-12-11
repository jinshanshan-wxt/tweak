#import "NFBImmersiveDownloadMenu.h"

NSArray* NFBImmersiveDownloadSections(NSArray* sections,
                                      NFBImmersiveMenuItemKind (^classify)(id),
                                      id (^makeFallback)(id existing)) {
    if (![sections isKindOfClass:NSArray.class]) return sections;
    BOOL native = NO;
    NSUInteger anchorSection = NSNotFound, anchorRow = NSNotFound, fallbackCount = 0;
    id existing = nil;
    BOOL existingInPlace = NO;
    for (NSUInteger s = 0; s < sections.count; s++) {
        NSArray* rows = sections[s];
        if (![rows isKindOfClass:NSArray.class]) return sections;
        for (NSUInteger r = 0; r < rows.count; r++) {
            switch (classify(rows[r])) {
                case NFBImmersiveMenuNativeDownload: native = YES; break;
                case NFBImmersiveMenuGoToPost: anchorSection = s; anchorRow = r; break;
                case NFBImmersiveMenuFallbackDownload:
                    existing = rows[r];
                    fallbackCount++;
                    existingInPlace = s == anchorSection && r == anchorRow + 1;
                    break;
                case NFBImmersiveMenuUnknown: native = YES; break; // Fail closed.
                case NFBImmersiveMenuOther: break;
            }
        }
    }
    id fallback = !native && anchorSection != NSNotFound && makeFallback ? makeFallback(existing) : nil;
    if ((!fallback && !fallbackCount) ||
        (fallback && fallback == existing && fallbackCount == 1 && existingInPlace)) return sections;

    NSMutableArray* updated = [NSMutableArray arrayWithCapacity:sections.count];
    for (NSUInteger s = 0; s < sections.count; s++) {
        NSArray* rows = sections[s];
        NSMutableArray* replacement = [NSMutableArray arrayWithCapacity:rows.count + 1];
        for (NSUInteger r = 0; r < rows.count; r++) {
            if (classify(rows[r]) != NFBImmersiveMenuFallbackDownload) [replacement addObject:rows[r]];
            if (fallback && s == anchorSection && r == anchorRow) [replacement addObject:fallback];
        }
        [updated addObject:[replacement isEqualToArray:rows] ? rows : replacement.copy];
    }
    return updated.copy;
}
