#import "NFBChatCompatibility.h"
#import "Core/BHTSettings.h"

BOOL NFBUseNativeChat(void) {
    return [BHTSettings boolForKey:@"native_chat_compatibility"];
}

BOOL NFBIsChatPresentationFlag(NSString* key) {
    return [key isEqualToString:@"xchat_ask_grok_enabled"] ||
           [key isEqualToString:@"xchat_liquid_glass_convo_header_enabled"];
}
