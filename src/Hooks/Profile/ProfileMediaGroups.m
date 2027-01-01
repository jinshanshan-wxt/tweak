#import "ProfileMediaGroups.h"

NSArray* NFBSplitProfileMediaGroups(NSArray* groups, id photoEntry, id videoEntry) {
    if (![groups isKindOfClass:[NSArray class]] || !photoEntry || !videoEntry ||
        photoEntry == videoEntry) {
        return groups;
    }

    NSUInteger mediaGroupIndex = NSNotFound;
    NSUInteger photoCount = 0;
    NSUInteger videoCount = 0;
    for (NSUInteger index = 0; index < groups.count; index++) {
        NSArray* group = groups[index];
        if (![group isKindOfClass:[NSArray class]]) {
            return groups;
        }
        BOOL hasPhoto = NO;
        BOOL hasVideo = NO;
        for (id entry in group) {
            if (entry == photoEntry) {
                photoCount++;
                hasPhoto = YES;
            } else if (entry == videoEntry) {
                videoCount++;
                hasVideo = YES;
            }
        }
        if (hasPhoto && hasVideo) {
            mediaGroupIndex = index;
        }
    }
    if (mediaGroupIndex == NSNotFound || photoCount != 1 || videoCount != 1) {
        return groups;
    }

    // Keep any other entries (e.g. Live) together, and leave other groups as-is.
    NSMutableArray* remainder = [NSMutableArray array];
    for (id entry in groups[mediaGroupIndex]) {
        if (entry != photoEntry && entry != videoEntry) {
            [remainder addObject:entry];
        }
    }
    NSMutableArray* result = [groups mutableCopy];
    [result replaceObjectAtIndex:mediaGroupIndex withObject:@[photoEntry]];
    [result insertObject:@[videoEntry] atIndex:mediaGroupIndex + 1];
    if (remainder.count) {
        [result insertObject:[remainder copy] atIndex:mediaGroupIndex + 2];
    }
    return [result copy];
}
