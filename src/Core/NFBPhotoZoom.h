#pragma once

#include <math.h>

// Same rule as the 11.98 double-tap build: cap the fitted size, not the
// source-image coordinate scale. Reset and smaller native targets stay intact.
static inline double NFBPhotoDoubleTapTarget(double fittedScale, double nativeTarget) {
    if (!isfinite(fittedScale) || fittedScale <= 0.0 || !isfinite(nativeTarget)) {
        return nativeTarget;
    }
    return fmin(nativeTarget, fittedScale * 2.0);
}
