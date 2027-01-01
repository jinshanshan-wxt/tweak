#include <assert.h>
#include <float.h>
#include <stdio.h>
#include "Core/NFBPhotoZoom.h"

int main(void) {
    assert(NFBPhotoDoubleTapTarget(1.0, 8.0) == 2.0);
    assert(NFBPhotoDoubleTapTarget(0.25, 4.0) == 0.5);
    assert(NFBPhotoDoubleTapTarget(1.5, 9.0) == 3.0);
    assert(NFBPhotoDoubleTapTarget(1.0, 1.5) == 1.5); // Respect native cap.
    assert(NFBPhotoDoubleTapTarget(0.25, 0.25) == 0.25); // Keep reset.
    assert(NFBPhotoDoubleTapTarget(0.25, 0.125) == 0.125);
    assert(NFBPhotoDoubleTapTarget(0.0, 4.0) == 4.0);
    assert(NFBPhotoDoubleTapTarget(-1.0, 4.0) == 4.0);
    assert(NFBPhotoDoubleTapTarget(NAN, 4.0) == 4.0);
    assert(isnan(NFBPhotoDoubleTapTarget(1.0, NAN)));
    assert(NFBPhotoDoubleTapTarget(DBL_MAX, DBL_MAX) == DBL_MAX);
    puts("PASS: double tap uses fitted scale, respects native cap and keeps reset");
}
