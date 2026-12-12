#import <Foundation/Foundation.h>

// Only the stock four-photo limit is expanded; other limits stay intact.
FOUNDATION_EXPORT NSUInteger NFBPhotoLimit(NSUInteger original);
// Only relax a denial attributable to the stock limit. A replacement does
// not grow the array, and an addition may never grow past twenty.
FOUNDATION_EXPORT BOOL NFBPhotoCanExtend(NSUInteger count, BOOL replacing);
