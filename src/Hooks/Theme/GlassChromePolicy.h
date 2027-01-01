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

// Full-screen/keyboard transitions are owned by X. Chat can still explicitly
// suppress its dock, but scroll styling never overrides a native transition.
static inline double NFBGlassDockOpacity(bool hideForChat, bool hideOnScroll,
                                       bool nativeOwnsVisibility, double morph) {
    if (hideForChat) return 0.0;
    if (nativeOwnsVisibility) return 1.0;
    return NFBGlassChromeOpacity(hideOnScroll, morph);
}
