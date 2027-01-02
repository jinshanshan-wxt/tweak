#import "Core/BHTLocale.h"
#include <assert.h>

int main(void) {
    @autoreleasepool {
        assert([BHTChineseLocalizationForLanguage(@"zh-Hans-CN") isEqual:@"zh_CN"]);
        assert([BHTChineseLocalizationForLanguage(@"zh_CN") isEqual:@"zh_CN"]);
        assert([BHTChineseLocalizationForLanguage(@"zh-Hans-HK") isEqual:@"zh_CN"]);
        assert([BHTChineseLocalizationForLanguage(@"zh-Hant") isEqual:@"zh-Hant"]);
        assert([BHTChineseLocalizationForLanguage(@"zh_HK") isEqual:@"zh-Hant"]);
        assert([BHTChineseLocalizationForLanguage(@"zh-TW") isEqual:@"zh-Hant"]);
        assert(!BHTChineseLocalizationForLanguage(@"en-CN"));
        assert(!BHTChineseLocalizationForLanguage(nil));
    }
}
