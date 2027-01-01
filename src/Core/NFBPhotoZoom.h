#pragma once

#include <math.h>

// Limit the native tap target relative to the fitted image, not to the
// image's pixel size. An already smaller target (including reset) stays put.
static inline double NFBPhotoDoubleTapTarget(double fittedScale, double nativeTarget) {
    if (!isfinite(fittedScale) || fittedScale <= 0.0 || !isfinite(nativeTarget)) {
        return nativeTarget;
    }
    return fmin(nativeTarget, fittedScale * 2.0);
}
