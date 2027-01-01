#include "Hooks/Theme/GlassChromePolicy.h"
#include <assert.h>

int main(void) {
    assert(!NFBGlassChromeShouldHide(true, false, 0.0));
    assert(!NFBGlassChromeShouldHide(true, false, 0.09));
    assert(NFBGlassChromeShouldHide(true, false, 0.11));
    assert(NFBGlassChromeShouldHide(true, true, 1.0));
    assert(NFBGlassChromeShouldHide(true, true, 0.05));
    assert(!NFBGlassChromeShouldHide(true, true, 0.03));
    assert(!NFBGlassChromeShouldHide(false, true, 1.0));
    assert(!NFBGlassChromeShouldHide(true, true, NAN));
}
