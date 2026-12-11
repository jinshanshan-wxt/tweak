#import "Download/NFBImmersiveDownloadMenu.h"

int main(void) {
    @autoreleasepool {
        NFBImmersiveMenuItemKind (^classify)(id) = ^NFBImmersiveMenuItemKind(NSString* row) {
            if ([row isEqual:@"native"]) return NFBImmersiveMenuNativeDownload;
            if ([row isEqual:@"post"]) return NFBImmersiveMenuGoToPost;
            if ([row isEqual:@"fallback"]) return NFBImmersiveMenuFallbackDownload;
            if ([row isEqual:@"unknown"]) return NFBImmersiveMenuUnknown;
            return NFBImmersiveMenuOther;
        };
        __block NSUInteger builds = 0;
        id (^make)(id) = ^id(id existing) { builds++; return existing ?: @"fallback"; };
        NSArray* original = @[@[@"speed", @"post", @"offline", @"report"]];
        NSArray* expected = @[@[@"speed", @"post", @"fallback", @"offline", @"report"]];
        NSArray* added = NFBImmersiveDownloadSections(original, classify, make);
        NSCAssert([added isEqual:expected], @"Place fallback after Go to Post, before Offline");
        NSCAssert(NFBImmersiveDownloadSections(added, classify, make) == added,
                  @"Refreshing must not duplicate or reorder a correctly placed fallback");
        NSArray* hasNative = @[@[@"speed", @"post"], @[@"native", @"offline", @"report"]];
        NSCAssert(NFBImmersiveDownloadSections(hasNative, classify, make) == hasNative && builds == 2,
                  @"Native download in any section wins; no fallback allocation");
        NSArray* rebuild = @[@[@"speed", @"post", @"fallback"], @[@"native", @"offline", @"report"]];
        NSCAssert([NFBImmersiveDownloadSections(rebuild, classify, make) isEqual:hasNative],
                  @"Remove our stale row when native download becomes available");
        NSArray* duplicates = @[@[@"fallback", @"speed", @"post", @"offline", @"fallback", @"report"]];
        NSCAssert([NFBImmersiveDownloadSections(duplicates, classify, make) isEqual:expected],
                  @"Collapse and reposition stale fallback rows");
        NSCAssert([NFBImmersiveDownloadSections(added, classify, nil) isEqual:original],
                  @"Remove fallback when disabled or unavailable");
        for (NSArray* unsupported in @[@[@[@"post", @"unknown"]], @[@[@"offline"]], @[@"unexpected"]]) {
            NSCAssert(NFBImmersiveDownloadSections(unsupported, classify, make) == unsupported,
                      @"Do not inject without a valid anchor and known menu format");
        }
        puts("PASS: immersive video download row placement, native precedence, offline preservation and retry");
    }
}
