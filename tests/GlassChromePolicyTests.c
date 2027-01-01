#include "Hooks/Theme/GlassChromePolicy.h"
#include <assert.h>

int main(void) {
    assert(NFBGlassChromeOpacity(false, 1.0) == 1.0);
    assert(NFBGlassChromeOpacity(true, NAN) == 1.0);
    assert(NFBGlassChromeOpacity(true, 0.02) == 1.0);
    assert(NFBGlassChromeOpacity(true, 0.30) == 0.0);
    assert(NFBGlassChromeOpacity(true, 1.0) == 0.0);
    assert(NFBGlassChromeOpacity(true, 0.24) > 0.0);
    assert(NFBGlassChromeOpacity(true, 0.24) < NFBGlassChromeOpacity(true, 0.12));
    assert(NFBGlassDockOpacity(true, false, false, 0.0) == 0.0);
    assert(NFBGlassDockOpacity(true, true, true, 0.0) == 0.0);
    assert(NFBGlassDockOpacity(false, false, false, 0.0) == 1.0);
    assert(NFBGlassDockOpacity(false, true, true, 1.0) == 1.0);
    assert(NFBGlassDockOpacity(false, true, false, 0.24) == NFBGlassChromeOpacity(true, 0.24));
    double previous = 1;
    for (int frame = 0; frame <= 100; frame++) {
        double opacity = NFBGlassChromeOpacity(true, frame / 100.0);
        assert(opacity >= 0.0 && opacity <= previous);
        previous = opacity;
    }
}
