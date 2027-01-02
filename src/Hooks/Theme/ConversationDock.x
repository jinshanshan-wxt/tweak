#import "GlassChrome.h"

// These are the individual conversation screens in 12.53, not the inbox,
// PIN/recovery screens, or the separate Grok home tab.
%hook _TtC14DMConversation26ConversationViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    NFBSetChatConversationVisible((UIViewController*)self, YES);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    NFBSetChatConversationVisible((UIViewController*)self, YES);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    NFBSetChatConversationVisible((UIViewController*)self, NO);
}
%end

%hook _TtC16ChatConversation26ConversationViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    NFBSetChatConversationVisible((UIViewController*)self, YES);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    NFBSetChatConversationVisible((UIViewController*)self, YES);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    NFBSetChatConversationVisible((UIViewController*)self, NO);
}
%end

%hook _TtC11ChatGrokBot33GrokBotConversationViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    NFBSetChatConversationVisible((UIViewController*)self, YES);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    NFBSetChatConversationVisible((UIViewController*)self, YES);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    NFBSetChatConversationVisible((UIViewController*)self, NO);
}
%end
