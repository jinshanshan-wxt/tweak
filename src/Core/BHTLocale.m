#import "BHTLocale.h"

NSString* BHTChineseLocalizationForLanguage(NSString* language) {
    NSArray<NSString*>* parts = [[language.lowercaseString
        stringByReplacingOccurrencesOfString:@"_" withString:@"-"] componentsSeparatedByString:@"-"];
    if (![parts.firstObject isEqualToString:@"zh"]) return nil;
    // Explicit script takes precedence over region, e.g. zh-Hans-HK.
    if ([parts containsObject:@"hans"]) return @"zh_CN";
    if ([parts containsObject:@"hant"]) return @"zh-Hant";
    if ([parts containsObject:@"tw"] || [parts containsObject:@"hk"] ||
        [parts containsObject:@"mo"]) return @"zh-Hant";
    return @"zh_CN";
}
