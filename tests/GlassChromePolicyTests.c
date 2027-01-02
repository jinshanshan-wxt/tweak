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
    for (unsigned mask = 0; mask < 32; mask++) {
        bool horizontal = mask & 1, glass = mask & 2, chat = mask & 4;
        bool native = mask & 8, pinned = mask & 16;
        NFBGlassDockMode mode = NFBGlassDockModeForContext(horizontal, glass, chat, native, pinned);
        if (!horizontal) assert(mode == NFBGlassDockNative);
        else if (chat) assert(mode == NFBGlassDockConversation);
        else if (!glass || native) assert(mode == NFBGlassDockNative);
        else assert(mode == (pinned ? NFBGlassDockPinned : NFBGlassDockScroll));
    }
    assert(NFBGlassDockOpacity(NFBGlassDockConversation, 0.0) == 0.0);
    assert(NFBGlassDockOpacity(NFBGlassDockConversation, 1.0) == 0.0);
    assert(NFBGlassDockOpacity(NFBGlassDockNative, 1.0) == 1.0);
    assert(NFBGlassDockOpacity(NFBGlassDockPinned, 1.0) == 1.0);
    assert(NFBGlassDockOpacity(NFBGlassDockScroll, 0.0) == 1.0);
    assert(NFBGlassDockOpacity(NFBGlassDockScroll, 0.24) == NFBGlassChromeOpacity(true, 0.24));
    assert(NFBGlassDockOpacity(NFBGlassDockScroll, 1.0) == 0.0);
    assert(NFBGlassPostButtonOpacity(false, 0.0, false, false) == 0.0);
    assert(NFBGlassPostButtonOpacity(false, 0.0, false, true) == 1.0);
    assert(NFBGlassPostButtonOpacity(false, 1.0, true, false) == 0.0);
    assert(NFBGlassPostButtonOpacity(true, 0.0, true, false) == 1.0);
    assert(NFBGlassPostButtonOpacity(true, 1.0, true, false) == 1.0);
    double previous = 1;
    for (int frame = 0; frame <= 100; frame++) {
        double opacity = NFBGlassChromeOpacity(true, frame / 100.0);
        assert(opacity >= 0.0 && opacity <= previous);
        previous = opacity;
    }
}
