#import "Hooks/Profile/ProfileMediaGroups.h"

static void Check(BOOL passed, NSString* test) {
    if (!passed) {
        NSLog(@"Failed: %@", test);
        exit(EXIT_FAILURE);
    }
}

int main(void) {
    @autoreleasepool {
        id photo = [NSObject new];
        id video = [NSObject new];
        id live = [NSObject new];
        NSArray* posts = @[@"posts", @"replies"];
        NSArray* articles = @[@"articles"];
        NSArray* stock = @[posts, @[video, photo, live], articles];
        NSArray* split = NFBSplitProfileMediaGroups(stock, photo, video);
        Check([split isEqual:@[posts, @[photo], @[video], @[live], articles]], @"photos first, retain Live");
        Check(split[0] == posts && split[4] == articles, @"retain native groups");
        Check(NFBSplitProfileMediaGroups(split, photo, video) == split, @"already split");
        NSArray* noLive = @[posts, @[photo, video]];
        Check([NFBSplitProfileMediaGroups(noLive, photo, video)
            isEqual:@[posts, @[photo], @[video]]], @"no empty remainder");
        NSArray* photoOnly = @[posts, @[photo, live]];
        Check(NFBSplitProfileMediaGroups(photoOnly, photo, video) == photoOnly, @"no video");
        NSArray* partial = @[posts, @[video, live]];
        Check(NFBSplitProfileMediaGroups(partial, photo, video) == partial, @"no photo");
        NSArray* duplicate = @[@[photo], @[video, photo, live]];
        Check(NFBSplitProfileMediaGroups(duplicate, photo, video) == duplicate, @"duplicate entry");
        NSArray* malformed = @[@[photo, video], @"not a group"];
        Check(NFBSplitProfileMediaGroups(malformed, photo, video) == malformed, @"unexpected structure");
        Check(NFBSplitProfileMediaGroups(stock, photo, photo) == stock, @"ambiguous entry");
        Check(NFBSplitProfileMediaGroups(stock, nil, video) == stock, @"missing entry");
    }
}
