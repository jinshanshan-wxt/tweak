// Preserve the native photo animation and click-centered offset; only change
// the zoom-in target chosen by a double tap.
#import "HookHelpers.h"
#import "Core/NFBPhotoZoom.h"

@interface T1ZoomableImageView : UIView
- (CGFloat)initialZoomScale;
@end

static __thread const void *NFBActivePhotoTap = NULL;

%group NFBPhotoZoom1198
%hook T1ZoomableImageView

- (void)toggleZoomAtPoint:(CGPoint)point animated:(BOOL)animated {
    // In 11.98, the native animation block sets the scale synchronously.
    // Identify this exact view so other zoom calls can still run normally.
    const void *previous = NFBActivePhotoTap;
    NFBActivePhotoTap = (__bridge const void *)self;
    @try {
        %orig;
    } @finally {
        NFBActivePhotoTap = previous;
    }
}

- (void)_zoomAtPointInImageView:(CGPoint)point scale:(CGFloat)scale {
    if (NFBActivePhotoTap == (__bridge const void *)self &&
        [self respondsToSelector:@selector(initialZoomScale)]) {
        scale = NFBPhotoDoubleTapTarget([self initialZoomScale], scale);
    }
    %orig(point, scale);
}

%end
%end

%ctor {
    if ([[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] isEqualToString:@"11.98"]) {
        %init(NFBPhotoZoom1198);
    }
}
