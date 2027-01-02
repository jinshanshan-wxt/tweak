#pragma once

#include <math.h>
#include <stdbool.h>

// Finish fading before the native bar reaches its two-button compact state.
// On reversal, the same scrubbed curve starts revealing the bar immediately
// as it re-enters this range, without waiting for the final spring frames.
static inline double NFBGlassChromeOpacity(bool enabled, double morph) {
    if (!enabled || !isfinite(morph) || morph <= 0.02) return 1.0;
    if (morph >= 0.30) return 0.0;
    double visible = (0.30 - morph) / 0.28;
    return visible * visible * (3.0 - 2.0 * visible);
}

typedef enum {
    NFBGlassDockNative,
    NFBGlassDockPinned,
    NFBGlassDockScroll,
    NFBGlassDockConversation,
} NFBGlassDockMode;

static inline NFBGlassDockMode NFBGlassDockModeForContext(
    bool horizontal, bool glass, bool conversation, bool nativeOwnsVisibility, bool alwaysShow) {
    if (!horizontal) return NFBGlassDockNative;
    if (conversation) return NFBGlassDockConversation;
    if (!glass || nativeOwnsVisibility) return NFBGlassDockNative;
    return alwaysShow ? NFBGlassDockPinned : NFBGlassDockScroll;
}

static inline double NFBGlassDockOpacity(NFBGlassDockMode mode, double morph) {
    if (mode == NFBGlassDockConversation) return 0.0;
    return NFBGlassChromeOpacity(mode == NFBGlassDockScroll, morph);
}

static inline double NFBGlassPostButtonOpacity(
    bool inConversation, double stripOpacity, bool hidePost, bool nestedInStrip) {
    if (inConversation) return 1.0;
    if (hidePost) return 0.0;
    return nestedInStrip ? 1.0 : stripOpacity;
}
