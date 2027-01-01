#include <assert.h>
#include <stdio.h>
#include "Core/NFBGlassTabBar.h"

int main(void) {
    CGRect portrait = NFBGlassTabBarFrame(CGRectMake(0, 0, 393, 49));
    assert(CGRectEqualToRect(portrait, CGRectMake(12, 3, 369, 43)));
    CGRect offset = NFBGlassTabBarFrame(CGRectMake(0, 16, 844, 49));
    assert(CGRectEqualToRect(offset, CGRectMake(12, 19, 820, 43)));
    assert(CGRectIsNull(NFBGlassTabBarFrame(CGRectMake(0, 0, 58, 700))));
    assert(CGRectIsNull(NFBGlassTabBarFrame(CGRectMake(0, 0, 393, 20))));
    assert(CGRectIsNull(NFBGlassTabBarFrame(CGRectZero)));
    assert(CGRectIsNull(NFBGlassTabBarFrame(CGRectNull)));
    assert(CGRectIsNull(NFBGlassTabBarFrame(CGRectInfinite)));
    assert(CGRectIsNull(NFBGlassTabBarFrame(CGRectMake(NAN, 0, 393, 49))));
    puts("PASS: glass follows the horizontal tab row; non-tab geometry falls back");
}
