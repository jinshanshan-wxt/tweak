#pragma once

#include <CoreGraphics/CoreGraphics.h>
#include <math.h>

// Draw only under the existing horizontal tab row. Insets leave space for
// the pill's edge without moving or reducing the original touch targets.
static inline CGRect NFBGlassTabBarFrame(CGRect row) {
    if (CGRectIsNull(row) || CGRectIsInfinite(row) ||
        !isfinite(row.origin.x) || !isfinite(row.origin.y) ||
        !isfinite(row.size.width) || !isfinite(row.size.height) ||
        row.size.height < 40.0 || row.size.height > 76.0 ||
        row.size.width < 3.0 * row.size.height) return CGRectNull;
    return CGRectInset(row, 12.0, 3.0);
}
