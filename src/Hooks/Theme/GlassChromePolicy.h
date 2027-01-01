#pragma once

#include <math.h>
#include <stdbool.h>

// Hide early in the morph and use hysteresis on the way back to avoid flicker.
static inline bool NFBGlassChromeShouldHide(bool enabled, bool wasHidden, double morph) {
    return enabled && isfinite(morph) && morph >= (wasHidden ? 0.035 : 0.10);
}
