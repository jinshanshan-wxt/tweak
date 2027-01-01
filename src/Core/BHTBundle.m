//
//  BHTBundle.m
//  NeoFreeBird
//
//  Created by BandarHelal on 07/08/2022.
//

#import "BHTBundle.h"
#import "BHTLocale.h"

@interface BHTBundle ()
@property (nonatomic, strong) NSBundle* mainBundle;
@property (nonatomic, strong) NSBundle* preferredChineseBundle;
@property (nonatomic, strong) NSBundle* englishBundle;
@end

@implementation BHTBundle
+ (instancetype)sharedBundle {
    static BHTBundle* sharedBundle = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSFileManager* fileManager = [NSFileManager defaultManager];
        NSURL* bundlePath = nil;
        if ([fileManager
                fileExistsAtPath:
                    @"/Library/Application Support/BHT/BHTwitter.bundle"]) {
            bundlePath = [NSURL
                fileURLWithPath:@"/Library/Application Support/BHT/BHTwitter.bundle"];
        } else if ([fileManager fileExistsAtPath:@"/var/jb/Library/Application "
                                                 @"Support/BHT/BHTwitter.bundle"]) {
            bundlePath = [NSURL
                fileURLWithPath:
                    @"/var/jb/Library/Application Support/BHT/BHTwitter.bundle"];
        } else {
            bundlePath = [[NSBundle mainBundle] URLForResource:@"BHTwitter"
                                                 withExtension:@"bundle"];
        }

        sharedBundle = [[self alloc] initWithBundlePath:bundlePath];
    });
    return sharedBundle;
}
- (instancetype)initWithBundlePath:(NSURL*)bundlePath {
    if (self = [super init]) {
        self.mainBundle = [NSBundle bundleWithPath:[bundlePath path]];
        NSString* hostLanguage = NSBundle.mainBundle.preferredLocalizations.firstObject;
        NSString* chinese = BHTChineseLocalizationForLanguage(hostLanguage);
        if (chinese) {
            NSString* path = [self.mainBundle pathForResource:chinese ofType:@"lproj"];
            if (path) self.preferredChineseBundle = [NSBundle bundleWithPath:path];
        }
        NSString* english = [self.mainBundle pathForResource:@"en" ofType:@"lproj"];
        if (english) self.englishBundle = [NSBundle bundleWithPath:english];
    }

    return self;
}

- (NSString*)localizedStringForKey:(NSString*)key {
    NSString* chinese = [self.preferredChineseBundle localizedStringForKey:key value:key table:nil];
    if (chinese.length && ![chinese isEqualToString:key]) return chinese;
    NSString* localized = [self.mainBundle localizedStringForKey:key value:key table:nil];
    if (!localized.length || [localized isEqualToString:key]) {
        return [self.englishBundle localizedStringForKey:key value:key table:nil] ?: key;
    }
    return localized;
}

// Fetches one of Twitter's own strings, reusing the app's translations for
// every language. These flow through the terminology rename hook like any app
// string.
- (NSString*)localizedTwitterStringForKey:(NSString*)key {
    static NSBundle* twitterBundle = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString* path =
            [[NSBundle mainBundle] pathForResource:@"Localization_Localization"
                                            ofType:@"bundle"];
        twitterBundle =
            path ? [NSBundle bundleWithPath:path] : [NSBundle mainBundle];
    });
    return [twitterBundle localizedStringForKey:key value:key table:nil];
}
- (NSURL*)pathForFile:(NSString*)fileName {
    return [self.mainBundle URLForResource:fileName withExtension:nil];
}
@end
