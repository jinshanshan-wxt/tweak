#import "GlassChrome.h"
#import "GlassChromePolicy.h"
#import "../HookHelpers.h"

typedef struct {
    double scrub;
    double morph;
    uint8_t isLatched;
    uint8_t padding[7];
    double scale;
} NFB1255TabBarCollapse;

_Static_assert(sizeof(NFB1255TabBarCollapse) == 32, "Unexpected 12.55 collapse layout");

static NSHashTable<UIViewController*>* controllers;
static char hiddenStateKey;
static char collapseStateKey;

// Match the inspected build. Never use these private Swift fields on another build.
static BOOL NFBIsSupportedGlassBuild(void) {
    static BOOL supported;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSBundle* bundle = NSBundle.mainBundle;
        supported = [[bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]
                         isEqual:@"12.55"] &&
                    [[bundle objectForInfoDictionaryKey:@"CFBundleVersion"] isEqual:@"55"];
    });
    return supported;
}

static UIView* NFBGlassView(id owner, const char* field) {
    id value = objectIvar(owner, field);
    return [value isKindOfClass:UIView.class] ? value : nil;
}

static void NFBSetGlassViewSuppressed(UIView* view, BOOL suppressed) {
    if (!view) return;
    NSNumber* original = objc_getAssociatedObject(view, &hiddenStateKey);
    if (suppressed) {
        if (!original) {
            objc_setAssociatedObject(view, &hiddenStateKey, @(view.hidden),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!view.hidden) view.hidden = YES;
    } else if (original) {
        objc_setAssociatedObject(view, &hiddenStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.hidden = original.boolValue;
    }
}

void NFBUpdateGlassChrome(UIViewController* controller) {
    if (!NFBIsSupportedGlassBuild() || !controller.viewIfLoaded.window) return;
    UIView* bar = NFBGlassView(controller, "barView");
    UIView* chrome = NFBGlassView(controller, "chromeContainer");
    UIView* hideContainer = NFBGlassView(controller, "hideContainer");
    id coordinator = objectIvar(controller, "accessoryCoordinator");
    UIView* fab = NFBGlassView(coordinator, "fabGroup");
    if (!bar || !chrome) return;

    if (!controllers) controllers = [NSHashTable weakObjectsHashTable];
    if (![controllers containsObject:controller]) [controllers addObject:controller];

    Ivar verticalField = class_getInstanceVariable(object_getClass(controller), "isTabBarVertical");
    Ivar collapseField = class_getInstanceVariable(object_getClass(bar), "appliedCollapse");
    BOOL useGlass = NFBLiquidGlassEnabled();
    BOOL collapsed = NO;
    if (useGlass && verticalField && collapseField &&
        class_getInstanceSize(object_getClass(bar)) >=
            (size_t)ivar_getOffset(collapseField) + sizeof(NFB1255TabBarCollapse)) {
        const uint8_t* controllerStorage = (__bridge const void*)controller;
        BOOL vertical = controllerStorage[ivar_getOffset(verticalField)] != 0;
        NFB1255TabBarCollapse collapse;
        memcpy(&collapse, (const uint8_t*)(__bridge const void*)bar + ivar_getOffset(collapseField),
               sizeof(collapse));
        BOOL wasHidden = [objc_getAssociatedObject(controller, &collapseStateKey) boolValue];
        if (collapse.morph >= 0.0 && collapse.morph < 1.5) {
            collapsed = NFBGlassChromeShouldHide(
                !vertical && [BHTSettings boolForKey:@"fully_hide_glass_tab_bar"],
                wasHidden, collapse.morph);
        }
        if (wasHidden != collapsed) {
            objc_setAssociatedObject(controller, &collapseStateKey, collapsed ? @YES : nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    NFBSetGlassViewSuppressed(chrome, collapsed);
    NFBSetGlassViewSuppressed(hideContainer, collapsed);
    NFBSetGlassViewSuppressed(bar, collapsed);
    NFBSetGlassViewSuppressed(fab, useGlass &&
        (collapsed || [BHTSettings boolForKey:@"hide_tweet_button"]));
}

void NFBUpdateActiveGlassChrome(void) {
    // Called after X's own glass-animation tick, including the reverse animation on scroll up.
    for (UIViewController* controller in controllers.allObjects) {
        NFBUpdateGlassChrome(controller);
    }
}
