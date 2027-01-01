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
static NSHashTable<UIViewController*>* visibleConversations;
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

static UIWindow* NFBConversationWindow(UIViewController* conversation) {
    // On a push, viewWillAppear can run before the conversation view is attached.
    return conversation.viewIfLoaded.window ?: conversation.navigationController.viewIfLoaded.window ?:
           conversation.parentViewController.viewIfLoaded.window;
}

static BOOL NFBHasVisibleConversationInController(UIViewController* controller,
                                                 UIWindow* window) {
    UIView* host = controller.viewIfLoaded;
    for (UIViewController* conversation in visibleConversations) {
        if (NFBConversationWindow(conversation) != window) continue;
        for (UIViewController* ancestor = conversation; ancestor;
             ancestor = ancestor.parentViewController) {
            if (ancestor == controller) return YES;
        }
        // X can mount the conversation content before it has a controller parent.
        UIView* view = conversation.viewIfLoaded ?: conversation.navigationController.viewIfLoaded;
        if (view && [view isDescendantOfView:host]) return YES;
    }
    return NO;
}

void NFBSetChatConversationVisible(UIViewController* conversation, BOOL visible) {
    if (!NFBBuildHasVerifiedGlassLayout()) return;
    if (visible) {
        if (!visibleConversations) visibleConversations = [NSHashTable weakObjectsHashTable];
        [visibleConversations addObject:conversation];
    } else {
        [visibleConversations removeObject:conversation];
    }
    NFBUpdateActiveGlassChrome();
}

static void NFBApplyGlassOpacity(UIView* view, CGFloat factor, BOOL nativeOwnsVisibility) {
    if (!view) return;
    NFBGlassChromeOpacityState* state = objc_getAssociatedObject(view, &opacityStateKey);
    if (nativeOwnsVisibility && factor >= 1) {
        // Leave the native transition alone. Keep the baseline so the dock can
        // be restored afterwards even if X hid an ancestor instead of this view.
        return;
    }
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

static void NFBApplyDockRoots(UIView* chrome, UIView* hiddenChrome, UIView* bar,
                              CGFloat factor, BOOL nativeOwnsVisibility) {
    // UIKit inherits alpha; apply the factor once, including if fields alias.
    if (hiddenChrome == chrome || hiddenChrome == bar) hiddenChrome = nil;
    if (bar == chrome) bar = nil;
    BOOL chromeIsChild = (hiddenChrome && [chrome isDescendantOfView:hiddenChrome]) ||
                         (bar && [chrome isDescendantOfView:bar]);
    BOOL hideIsChild = [hiddenChrome isDescendantOfView:chrome] ||
                       (bar && [hiddenChrome isDescendantOfView:bar]);
    BOOL barIsChild = [bar isDescendantOfView:chrome] ||
                      (hiddenChrome && [bar isDescendantOfView:hiddenChrome]);
    NFBApplyGlassOpacity(chrome, chromeIsChild ? 1 : factor, nativeOwnsVisibility);
    NFBApplyGlassOpacity(hiddenChrome, hideIsChild ? 1 : factor, nativeOwnsVisibility);
    NFBApplyGlassOpacity(bar, barIsChild ? 1 : factor, nativeOwnsVisibility);
}

void NFBUpdateGlassChrome(UIViewController* controller) {
    UIWindow* window = controller.viewIfLoaded.window;
    if (!NFBBuildHasVerifiedGlassLayout() || !window) return;
    UIView* bar = NFBGlassView(controller, "barView");
    UIView* chrome = NFBGlassView(controller, "chromeContainer");
    UIView* hiddenChrome = NFBGlassView(controller, "hideContainer");
    UIView* fab = NFBGlassView(objectIvar(controller, "accessoryCoordinator"), "fabGroup");
    if (!bar || !chrome) return;

    if (!controllers) controllers = [NSHashTable weakObjectsHashTable];
    if (![controllers containsObject:controller]) [controllers addObject:controller];

    BOOL glass = NFBLiquidGlassEnabled();
    Ivar vertical = class_getInstanceVariable(object_getClass(controller), "isTabBarVertical");
    Ivar collapse = class_getInstanceVariable(object_getClass(bar), "appliedCollapse");
    const uint8_t* storage = (__bridge const void*)controller;
    BOOL horizontal = vertical && ivar_getOffset(vertical) >= 0 &&
        (size_t)ivar_getOffset(vertical) < class_getInstanceSize(object_getClass(controller)) &&
        !storage[ivar_getOffset(vertical)];
    BOOL hideForChat = horizontal && NFBHasVisibleConversationInController(controller, window);
    BOOL hideOnScroll = glass && horizontal && [BHTSettings boolForKey:@"fully_hide_glass_tab_bar"];
    double morph = 0;
    if (hideOnScroll && !hideForChat && collapse) {
        if (ivar_getOffset(collapse) >= 0 &&
            class_getInstanceSize(object_getClass(bar)) >=
                (size_t)ivar_getOffset(collapse) + sizeof(NFB1251TabBarCollapse)) {
            NFB1251TabBarCollapse value;
            const uint8_t* barStorage = (__bridge const void*)bar;
            memcpy(&value, barStorage + ivar_getOffset(collapse), sizeof(value));
            morph = value.morph;
        }
    }
    BOOL nativeOwnsVisibility = boolIvar(controller, "isBarHidden", NO) ||
                               boolIvar(controller, "isKeyboardUp", NO);
    CGFloat factor = NFBGlassDockOpacity(hideForChat, hideOnScroll, nativeOwnsVisibility, morph);

    NFBApplyDockRoots(chrome, hiddenChrome, bar, factor, nativeOwnsVisibility && !hideForChat);
    if (fab && fab != chrome && fab != hiddenChrome && fab != bar) {
        BOOL fabInChrome = [fab isDescendantOfView:chrome] || [fab isDescendantOfView:bar] ||
                           (hiddenChrome && [fab isDescendantOfView:hiddenChrome]);
        BOOL hideCompose = glass && [BHTSettings boolForKey:@"hide_tweet_button"];
        NFBApplyGlassOpacity(fab, hideCompose ? 0 : (fabInChrome ? 1 : factor),
                             nativeOwnsVisibility && !hideForChat);
    }
}

void NFBUpdateActiveGlassChrome(void) {
    for (UIViewController* controller in controllers.allObjects) {
        NFBUpdateGlassChrome(controller);
    }
}
