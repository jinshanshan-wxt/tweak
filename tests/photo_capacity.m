#import <Foundation/Foundation.h>
#import "Core/NFBPhotoCapacity.h"

int main(void) {
    @autoreleasepool {
        NSCAssert(NFBPhotoLimit(4) == 20, @"Stock photo limit");
        NSCAssert(NFBPhotoLimit(1) == 1 && NFBPhotoLimit(0) == 0 && NFBPhotoLimit(8) == 8, @"Unrelated limits unchanged");
        for (NSUInteger count = 0; count <= 21; count++) {
            NSCAssert(NFBPhotoCanExtend(count, NO) == (count >= 4 && count < 20), @"Addition boundary");
            NSCAssert(NFBPhotoCanExtend(count, YES) == (count >= 5 && count <= 20), @"Replacement boundary");
        }
        NSCAssert(!NFBPhotoCanExtend(NSUIntegerMax, NO), @"Invalid count");
        puts("PASS: photo limit, additive/replacement boundaries and unrelated limits");
    }
}
