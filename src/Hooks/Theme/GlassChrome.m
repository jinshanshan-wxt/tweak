#import "GlassChrome.h"
#import "GlassChromePolicy.h"
#import "../HookHelpers.h"
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>

typedef struct {
    double scrub;
    double morph;
    uint8_t isLatched;
    uint8_t padding[7];
    double scale;
} NFB1253TabBarCollapse;

_Static_assert(sizeof(NFB1253TabBarCollapse) == 32, "Unexpected 12.53 collapse layout");

@interface NFBGlassChromeOpacityState : NSObject
@property(nonatomic) CGFloat baseline;
@property(nonatomic) CGFloat applied;
@end
@implementation NFBGlassChromeOpacityState
@end

static NSHashTable<UIViewController*>* controllers;
static NSHashTable<UIViewController*>* visibleConversations;
static char opacityStateKey;
static char postButtonKey;
static UIView* NFBGlassPostButton(UIViewController* controller);
static void NFBRefreshPinnedStrip(UIView* bar);

static BOOL NFBBuildHasVerifiedGlassLayout(void) {
    static BOOL supported;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSBundle* bundle = NSBundle.mainBundle;
        supported = [[bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]
                         isEqual:@"12.53"] &&
                    [[bundle objectForInfoDictionaryKey:@"CFBundleVersion"] isEqual:@"29"];
    });
    return supported;
}

static UIView* NFBGlassView(id owner, const char* field) {
    id value = owner ? objectIvar(owner, field) : nil;
    return [value isKindOfClass:UIView.class] ? value : nil;
}

static BOOL NFBReadGlassCollapse(UIView* bar, NFB1253TabBarCollapse* value) {
    Class cls = object_getClass(bar);
    Ivar collapse = class_getInstanceVariable(cls, "appliedCollapse");
    if (!collapse) return NO;
    ptrdiff_t offset = ivar_getOffset(collapse);
    if (offset < 0 || class_getInstanceSize(cls) < (size_t)offset + sizeof(*value)) return NO;
    const uint8_t* storage = (__bridge const void*)bar;
    memcpy(value, storage + offset, sizeof(*value));
    return YES;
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

void NFBUpdateGlassChrome(UIViewController* controller) {
    UIWindow* window = controller.viewIfLoaded.window;
    if (!NFBBuildHasVerifiedGlassLayout() || !window) return;
    UIView* bar = NFBGlassView(controller, "barView");
    if (!bar) return;

    if (!controllers) controllers = [NSHashTable weakObjectsHashTable];
    if (![controllers containsObject:controller]) [controllers addObject:controller];

    BOOL glass = NFBLiquidGlassEnabled();
    Ivar vertical = class_getInstanceVariable(object_getClass(controller), "isTabBarVertical");
    const uint8_t* storage = (__bridge const void*)controller;
    BOOL horizontal = vertical && ivar_getOffset(vertical) >= 0 &&
        (size_t)ivar_getOffset(vertical) < class_getInstanceSize(object_getClass(controller)) &&
        !storage[ivar_getOffset(vertical)];
    BOOL inConversation = NFBHasVisibleConversationInController(controller, window);
    BOOL nativeOwnsVisibility = boolIvar(controller, "isBarHidden", NO) ||
                               boolIvar(controller, "isKeyboardUp", NO);
    NFBGlassDockMode mode = NFBGlassDockModeForContext(horizontal, glass, inConversation,
        nativeOwnsVisibility, [BHTSettings boolForKey:@"no_tab_bar_hiding"]);
    double morph = 0;
    if (mode == NFBGlassDockPinned) {
        NFBRefreshPinnedStrip(bar);
    } else if (mode == NFBGlassDockScroll) {
        NFB1253TabBarCollapse value;
        if (NFBReadGlassCollapse(bar, &value)) {
            morph = value.morph;
        }
    }
    // QuickComposer can share the native tab accessory host. Never hide it in chat.
    CGFloat factor = NFBGlassDockOpacity(mode, morph);
    NFBApplyGlassOpacity(bar, factor, nativeOwnsVisibility && !inConversation);
    NSHashTable<UIView*>* previous = objc_getAssociatedObject(controller, &postButtonKey);
    UIView* fab = glass && horizontal && !inConversation && !nativeOwnsVisibility ?
        NFBGlassPostButton(controller) : nil;
    if (fab && (fab == bar || [bar isDescendantOfView:fab])) fab = nil;
    for (UIView* button in previous.allObjects) {
        if (button != fab) {
            NFBApplyGlassOpacity(button, 1, NO);
            [previous removeObject:button];
        }
    }
    if (fab) {
        if (!previous) {
            previous = [NSHashTable weakObjectsHashTable];
            objc_setAssociatedObject(controller, &postButtonKey, previous, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        double opacity = NFBGlassPostButtonOpacity(factor,
            [BHTSettings boolForKey:@"hide_tweet_button"], [fab isDescendantOfView:bar]);
        NFBApplyGlassOpacity(fab, opacity, NO);
        if (opacity < 1) [previous addObject:fab];
        else [previous removeObject:fab];
    }
}

#if defined(__arm64__)
// 12.53 XNavigation's Swift renderer takes d0/d1/w0/d2 plus self in x20.
// Render only the strip's expanded pose, not shared keyboard/modal visibility.
typedef void __attribute__((swiftcall)) NFBGlassCollapseRenderer(
    double scrub, double morph, bool latched, double scale,
    void* bar __attribute__((swift_context)));
static NFBGlassCollapseRenderer* renderGlassCollapse;
typedef UIView* __attribute__((swiftcall, ns_returns_retained)) NFBGlassPostButtonGetter(
    void* controller __attribute__((swift_context)));
static NFBGlassPostButtonGetter* getGlassPostButton;

static UIView* NFBGlassPostButton(UIViewController* controller) {
    UIViewController* child = controller.childViewControllers.firstObject;
    return getGlassPostButton && child ? getGlassPostButton((__bridge void*)child) : nil;
}

static void NFBRefreshPinnedStrip(UIView* bar) {
    if (!renderGlassCollapse || ![bar isKindOfClass:objc_getClass("_TtC11XNavigation10TabBarView")]) {
        return;
    }
    NFB1253TabBarCollapse state;
    if (NFBReadGlassCollapse(bar, &state) &&
        (state.scrub != 0 || state.morph != 0 || state.isLatched || state.scale != 1)) {
        // The active display-link/layout pass reapplies this only if X moved the strip.
        // Ordinary calls into the host renderer need no executable-memory patch.
        renderGlassCollapse(0, 0, false, 1, (__bridge void*)bar);
    }
}

static const void* NFBVerifiedCollapseEntry(const struct mach_header_64* image) {
    static const size_t offset = 0x26b8508;
    static const uint32_t expected[] = {0xd10303ff, 0x6d062beb, 0x6d0723e9, 0xa9085ff8};
    static const uint8_t uuid[] = {
        0x64, 0xea, 0x47, 0x8c, 0x53, 0x2a, 0x31, 0x87,
        0x93, 0x50, 0xc7, 0xde, 0x8c, 0xea, 0xe7, 0xc8,
    };
    if (!image || image->magic != MH_MAGIC_64 || image->cputype != CPU_TYPE_ARM64) return NULL;
    const uint8_t* cursor = (const uint8_t*)(image + 1);
    const uint8_t* end = cursor + image->sizeofcmds;
    BOOL matchedUUID = NO, textContainsEntry = NO;
    for (uint32_t i = 0; i < image->ncmds; i++) {
        if ((size_t)(end - cursor) < sizeof(struct load_command)) return NULL;
        const struct load_command* cmd = (const struct load_command*)cursor;
        if (cmd->cmdsize < sizeof(*cmd) || cmd->cmdsize > (size_t)(end - cursor)) return NULL;
        if (cmd->cmd == LC_UUID && cmd->cmdsize == sizeof(struct uuid_command)) {
            matchedUUID = memcmp(((const struct uuid_command*)cmd)->uuid, uuid, sizeof(uuid)) == 0;
        } else if (cmd->cmd == LC_SEGMENT_64 && cmd->cmdsize >= sizeof(struct segment_command_64)) {
            const struct segment_command_64* segment = (const struct segment_command_64*)cmd;
            if (strncmp(segment->segname, "__TEXT", sizeof(segment->segname)) == 0) {
                textContainsEntry = segment->vmaddr == 0 && segment->fileoff == 0 &&
                    segment->filesize >= offset + sizeof(expected) &&
                    segment->vmsize >= offset + sizeof(expected) &&
                    (segment->initprot & VM_PROT_EXECUTE);
            }
        }
        cursor += cmd->cmdsize;
    }
    if (!matchedUUID || !textContainsEntry) return NULL;
    const uint8_t* entry = (const uint8_t*)image + offset;
    return memcmp(entry, expected, sizeof(expected)) == 0 ? entry : NULL;
}
#else
static void NFBRefreshPinnedStrip(__unused UIView* bar) {}
static UIView* NFBGlassPostButton(__unused UIViewController* controller) { return nil; }
#endif

void NFBResolveGlassCollapseRenderer(void) {
#if defined(__arm64__)
    if (!NFBBuildHasVerifiedGlassLayout()) return;
    static const char suffix[] = "/XServiceLibraries.framework/XServiceLibraries";
    const size_t suffixLength = sizeof(suffix) - 1;
    for (uint32_t i = 0, count = _dyld_image_count(); i < count; i++) {
        const char* name = _dyld_get_image_name(i);
        size_t length = name ? strlen(name) : 0;
        if (length < suffixLength || strcmp(name + length - suffixLength, suffix) != 0) continue;
        const struct mach_header_64* image = (const struct mach_header_64*)_dyld_get_image_header(i);
        renderGlassCollapse = (NFBGlassCollapseRenderer*)NFBVerifiedCollapseEntry(image);
        if (renderGlassCollapse) {
            getGlassPostButton = (NFBGlassPostButtonGetter*)dlsym(RTLD_DEFAULT,
                "$sSo16UIViewControllerC11XNavigationE30tabBarFloatingActionButtonViewSo0A0CSgvg");
        }
        break;
    }
#endif
}

void NFBUpdateActiveGlassChrome(void) {
    for (UIViewController* controller in controllers.allObjects) {
        NFBUpdateGlassChrome(controller);
    }
}
