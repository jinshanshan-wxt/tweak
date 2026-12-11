#import <Foundation/Foundation.h>

typedef NS_ENUM(NSUInteger, NFBImmersiveMenuItemKind) {
    NFBImmersiveMenuOther,
    NFBImmersiveMenuNativeDownload,
    NFBImmersiveMenuGoToPost,
    NFBImmersiveMenuFallbackDownload,
    NFBImmersiveMenuUnknown
};

NSArray* NFBImmersiveDownloadSections(
    NSArray* sections,
    NFBImmersiveMenuItemKind (^classify)(id),
    id (^makeFallback)(id existing));
