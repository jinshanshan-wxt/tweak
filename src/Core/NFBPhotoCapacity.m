#import "NFBPhotoCapacity.h"

NSUInteger NFBPhotoLimit(NSUInteger original) {
    return original == 4 ? 20 : original;
}

BOOL NFBPhotoCanExtend(NSUInteger count, BOOL replacing) {
    if (replacing && count == 0) return NO;
    NSUInteger retained = count - (replacing ? 1 : 0);
    return retained >= 4 && retained < 20;
}
