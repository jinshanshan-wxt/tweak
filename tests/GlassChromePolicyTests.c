#include "Hooks/Theme/GlassChromePolicy.h"
#include <assert.h>

int main(void) {
    for (int mask = 0; mask < 32; mask++) {
        bool horizontal = mask & 1, glass = mask & 2, chat = mask & 4;
        bool native = mask & 8, pinned = mask & 16;
        NFBGlassDockMode mode = NFBGlassDockModeForContext(horizontal, glass, chat, native, pinned);
        NFBGlassDockMode expected = !horizontal ? NFBGlassDockNative :
            (chat ? NFBGlassDockConversation :
                ((!glass || native) ? NFBGlassDockNative :
                    (pinned ? NFBGlassDockPinned : NFBGlassDockScroll)));
        assert(mode == expected);
        assert(NFBGlassDockOpacity(mode, 1) == (mode == NFBGlassDockScroll ? 0 : 1));
    }
    assert(NFBGlassDockOpacity(NFBGlassDockScroll, 0) == 1);
    assert(NFBGlassDockOpacity(NFBGlassDockScroll, 0.3) == 0);
    assert(NFBGlassPostButtonOpacity(0, false, false) == 0);
    assert(NFBGlassPostButtonOpacity(1, true, false) == 0);
}
