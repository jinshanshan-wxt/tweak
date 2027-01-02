#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/NFBPhotoZoom.h"

@interface T1ZoomableImageView : UIView
- (CGFloat)initialZoomScale;
@end

static __thread const void* NFBActivePhotoTap;

%group NFBPhotoZoom1253
%hook T1ZoomableImageView

- (void)toggleZoomAtPoint:(CGPoint)point animated:(BOOL)animated {
    const void* previous = NFBActivePhotoTap;
    NFBActivePhotoTap = (__bridge const void*)self;
    @try {
        %orig;
    } @finally {
        NFBActivePhotoTap = previous;
    }
}

- (void)_zoomToScale:(CGFloat)scale centeringContainerPoint:(CGPoint)point {
    // The native tap animation calls this method synchronously on 12.53.
    // Preserve its centering point and leave pinch and other zoom calls alone.
    if (NFBActivePhotoTap == (__bridge const void*)self) {
        scale = NFBPhotoDoubleTapTarget([self initialZoomScale], scale);
    }
    %orig(scale, point);
}

%end
%end

%ctor {
    NSBundle* bundle = NSBundle.mainBundle;
    if (![[bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] isEqual:@"12.53"] ||
        ![[bundle objectForInfoDictionaryKey:@"CFBundleVersion"] isEqual:@"29"]) return;
    Class cls = objc_getClass("T1ZoomableImageView");
    if (cls && class_getInstanceMethod(cls, @selector(toggleZoomAtPoint:animated:)) &&
        class_getInstanceMethod(cls, @selector(_zoomToScale:centeringContainerPoint:)) &&
        class_getInstanceMethod(cls, @selector(initialZoomScale))) {
        %init(NFBPhotoZoom1253);
    }
}
