// Native material only. The classic tab buttons, badges, hit targets and
// layout remain the primary layer; the glass is a passive background.
#import "HookHelpers.h"
#import "Core/NFBGlassTabBar.h"

@interface T1TabBarViewController (NFBGlassTabBar)
- (UIView *)tabBar;
- (UIView *)tabBarBackgroundView;
- (UIView *)tabBarDivider;
- (id)blurHandler;
- (BOOL)_t1_usesNativeTabBar;
@end

@interface NFBGlassTabBarState : NSObject
@property(nonatomic, strong) UIVisualEffectView *glass;
@property(nonatomic, weak) UIView *stockBlur;
@property(nonatomic, weak) UIView *stockDivider;
@property(nonatomic) BOOL stockBlurHidden;
@property(nonatomic) BOOL stockDividerHidden;
@end

@implementation NFBGlassTabBarState
@end

static char NFBGlassStateKey;

static UIVisualEffect *NFBCreateGlassEffect(void) {
    // Look up the public iOS 26 API at runtime; the build still uses SDK 16.5.
    Class cls = NSClassFromString(@"UIGlassEffect");
    SEL selector = NSSelectorFromString(@"effectWithStyle:");
    if (![cls respondsToSelector:selector]) return nil;
    const NSInteger regularStyle = 0; // UIGlassEffectStyleRegular
    id effect = ((id (*)(id, SEL, NSInteger))objc_msgSend)(cls, selector, regularStyle);
    return [effect isKindOfClass:UIVisualEffect.class] ? effect : nil;
}

static void NFBRestoreClassicTabBar(T1TabBarViewController *controller, NFBGlassTabBarState *state) {
    if (!state) return;
    state.stockBlur.hidden = state.stockBlurHidden;
    state.stockDivider.hidden = state.stockDividerHidden;
    [state.glass removeFromSuperview];
    objc_setAssociatedObject(controller, &NFBGlassStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void NFBUpdateGlassTabBar(T1TabBarViewController *controller) {
    NFBGlassTabBarState *state = objc_getAssociatedObject(controller, &NFBGlassStateKey);
    if (![BHTSettings boolForKey:@"liquid_glass_tab_bar"] ||
        UIAccessibilityIsReduceTransparencyEnabled() ||
        ![controller respondsToSelector:@selector(tabBar)] ||
        ![controller respondsToSelector:@selector(tabBarBackgroundView)] ||
        ![controller respondsToSelector:@selector(tabBarDivider)] ||
        ![controller respondsToSelector:@selector(blurHandler)] ||
        ![controller respondsToSelector:@selector(_t1_usesNativeTabBar)] ||
        [controller _t1_usesNativeTabBar]) {
        NFBRestoreClassicTabBar(controller, state);
        return;
    }

    UIView *host = [controller tabBarBackgroundView];
    UIView *tabs = [controller tabBar];
    UIView *divider = [controller tabBarDivider];
    id blurHandler = [controller blurHandler];
    SEL blurSelector = NSSelectorFromString(@"blurContainerView");
    UIView *blur = [blurHandler respondsToSelector:blurSelector]
        ? ((id (*)(id, SEL))objc_msgSend)(blurHandler, blurSelector) : nil;
    if (![host isKindOfClass:UIView.class] || ![tabs isKindOfClass:UIView.class] ||
        ![divider isKindOfClass:UIView.class] || ![blur isKindOfClass:UIView.class] ||
        tabs.superview != host || blur.superview != host || divider.superview != tabs) {
        NFBRestoreClassicTabBar(controller, state);
        return;
    }

    CGRect frame = NFBGlassTabBarFrame(tabs.frame);
    if (CGRectIsNull(frame) || !host.window || host.hidden || tabs.hidden ||
        host.alpha < 0.99 || tabs.alpha < 0.99) {
        NFBRestoreClassicTabBar(controller, state);
        return;
    }
    // Theme changes can replace the blur handler. Restore only the original
    // views, then capture the replacement on its own terms.
    if (state && (state.stockBlur != blur || state.stockDivider != divider ||
                  state.glass.superview != host)) {
        NFBRestoreClassicTabBar(controller, state);
        state = nil;
    }
    if (!state) {
        UIVisualEffect *effect = NFBCreateGlassEffect();
        if (!effect) return;
        state = [NFBGlassTabBarState new];
        state.stockBlur = blur;
        state.stockBlurHidden = blur.hidden;
        state.stockDivider = divider;
        state.stockDividerHidden = divider.hidden;
        state.glass = [[UIVisualEffectView alloc] initWithEffect:effect];
        state.glass.frame = frame;
        state.glass.userInteractionEnabled = NO;
        state.glass.accessibilityElementsHidden = YES;
        [host insertSubview:state.glass belowSubview:tabs];
        objc_setAssociatedObject(controller, &NFBGlassStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!CGRectEqualToRect(state.glass.frame, frame)) state.glass.frame = frame;
    blur.hidden = YES;
    divider.hidden = YES;
}

%group NFBGlassTabBar1198
%hook T1TabBarViewController

- (void)_t1_layoutTabBar {
    %orig;
    NFBUpdateGlassTabBar(self);
}

- (void)_t1_updateBackground {
    %orig;
    NFBUpdateGlassTabBar(self);
}

%end
%end

%ctor {
    if (@available(iOS 26.0, *)) {
        if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
            [[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] isEqualToString:@"11.98"]) {
            %init(NFBGlassTabBar1198);
        }
    }
}
