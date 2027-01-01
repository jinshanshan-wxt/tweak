#import "GlassChrome.h"
#import "GlassChromePolicy.h"
#import "../HookHelpers.h"

typedef struct {
    double scrub;
    double morph;
    uint8_t isLatched;
    uint8_t padding[7];
    double scale;
} NFB1251TabBarCollapse;

_Static_assert(sizeof(NFB1251TabBarCollapse) == 32, "Unexpected 12.51 collapse layout");

@interface NFBGlassChromeOpacityState : NSObject
@property(nonatomic) CGFloat baseline;
@property(nonatomic) CGFloat applied;
@end
@implementation NFBGlassChromeOpacityState
@end

static NSHashTable<UIViewController*>* controllers;
static char opacityStateKey;

static BOOL NFBBuildHasVerifiedGlassLayout(void) {
    static BOOL supported;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSBundle* bundle = NSBundle.mainBundle;
        supported = [[bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]
                         isEqual:@"12.51"] &&
                    [[bundle objectForInfoDictionaryKey:@"CFBundleVersion"] isEqual:@"29"];
    });
    return supported;
}

static UIView* NFBGlassView(id owner, const char* field) {
    id value = owner ? objectIvar(owner, field) : nil;
    return [value isKindOfClass:UIView.class] ? value : nil;
}

static void NFBApplyGlassOpacity(UIView* view, CGFloat factor) {
    if (!view) return;
    NFBGlassChromeOpacityState* state = objc_getAssociatedObject(view, &opacityStateKey);
    if (!state && factor >= 1) return;
    CGFloat current = view.alpha;
    if (!state) {
        state = [NFBGlassChromeOpacityState new];
        state.baseline = current;
        objc_setAssociatedObject(view, &opacityStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (fabs(current - state.applied) > 0.0001) {
        // The host can independently change alpha for modals/full-screen media.
        state.baseline = current;
    }
    CGFloat target = state.baseline * factor;
    if (fabs(current - target) > 0.0001) {
        [UIView performWithoutAnimation:^{ view.alpha = target; }];
    }
    state.applied = view.alpha;
    if (factor >= 1) {
        objc_setAssociatedObject(view, &opacityStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

void NFBUpdateGlassChrome(UIViewController* controller) {
    if (!NFBBuildHasVerifiedGlassLayout() || !controller.viewIfLoaded.window) return;
    UIView* bar = NFBGlassView(controller, "barView");
    UIView* chrome = NFBGlassView(controller, "chromeContainer");
    UIView* hiddenChrome = NFBGlassView(controller, "hideContainer");
    UIView* fab = NFBGlassView(objectIvar(controller, "accessoryCoordinator"), "fabGroup");
    if (!bar || !chrome) return;

    if (!controllers) controllers = [NSHashTable weakObjectsHashTable];
    if (![controllers containsObject:controller]) [controllers addObject:controller];

    CGFloat factor = 1;
    BOOL glass = NFBLiquidGlassEnabled();
    Ivar vertical = class_getInstanceVariable(object_getClass(controller), "isTabBarVertical");
    Ivar collapse = class_getInstanceVariable(object_getClass(bar), "appliedCollapse");
    if (glass && vertical && collapse && [BHTSettings boolForKey:@"fully_hide_glass_tab_bar"]) {
        const uint8_t* storage = (__bridge const void*)controller;
        if (ivar_getOffset(vertical) >= 0 &&
            (size_t)ivar_getOffset(vertical) < class_getInstanceSize(object_getClass(controller)) &&
            !storage[ivar_getOffset(vertical)] && ivar_getOffset(collapse) >= 0 &&
            class_getInstanceSize(object_getClass(bar)) >=
                (size_t)ivar_getOffset(collapse) + sizeof(NFB1251TabBarCollapse)) {
            NFB1251TabBarCollapse value;
            const uint8_t* barStorage = (__bridge const void*)bar;
            memcpy(&value, barStorage + ivar_getOffset(collapse), sizeof(value));
            factor = NFBGlassChromeOpacity(YES, value.morph);
        }
    }

    // Alpha is inherited: fade each independent root once, never a parent and its child.
    BOOL hiddenContainsChrome = hiddenChrome && hiddenChrome != chrome &&
                                [chrome isDescendantOfView:hiddenChrome];
    NFBApplyGlassOpacity(chrome, hiddenContainsChrome ? 1 : factor);
    NFBApplyGlassOpacity(hiddenChrome, hiddenChrome != chrome &&
                         ![hiddenChrome isDescendantOfView:chrome] ? factor : 1);
    BOOL barInChrome = [bar isDescendantOfView:chrome] ||
                       (hiddenChrome && [bar isDescendantOfView:hiddenChrome]);
    NFBApplyGlassOpacity(bar, barInChrome ? 1 : factor);
    if (fab) {
        BOOL fabInChrome = [fab isDescendantOfView:chrome] || [fab isDescendantOfView:bar] ||
                           (hiddenChrome && [fab isDescendantOfView:hiddenChrome]);
        BOOL hideCompose = glass && [BHTSettings boolForKey:@"hide_tweet_button"];
        NFBApplyGlassOpacity(fab, hideCompose ? 0 : (fabInChrome ? 1 : factor));
    }
}

void NFBUpdateActiveGlassChrome(void) {
    for (UIViewController* controller in controllers.allObjects) {
        NFBUpdateGlassChrome(controller);
    }
}
