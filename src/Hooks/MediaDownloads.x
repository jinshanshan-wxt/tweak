//
//  MediaDownloads.x
//  NeoFreeBird
//

#import "HookHelpers.h"
#import "Download/NFBImmersiveDownloadMenu.h"
#import <mach-o/loader.h>
#import <objc/runtime.h>

static NSURL* nfbLastCapturedVoiceURL = nil;

static BOOL IsVoiceMediaURL(NSURL* url) {
    if (url == nil) {
        return NO;
    }
    if ([url.path containsString:@"/decrypted-media-v2/"]) {
        return YES;
    }
    static NSSet* audioExtensions = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        audioExtensions = [NSSet setWithArray:@[@"m4a", @"aac", @"caf", @"wav", @"mp3"]];
    });
    return [audioExtensions containsObject:url.pathExtension.lowercaseString];
}

static void CaptureVoiceURL(NSURL* url, NSString* source) {
    if (![BHTSettings boolForKey:@"download_voice_messages"]) {
        return;
    }
    BOOL kept = IsVoiceMediaURL(url);
    NSLog(@"[NFB] voice capture (%@) %@: %@", source, kept ? @"kept" : @"ignored", url);
    if (kept) {
        nfbLastCapturedVoiceURL = url;
    }
}

%hook AVURLAsset
- (id)initWithURL:(NSURL*)url options:(NSDictionary*)options {
    CaptureVoiceURL(url, @"AVURLAsset");
    return %orig;
}
%end

// AVAudioPlayer is covered as well as AVURLAsset because the Chat stack no
// longer has to build an AVPlayer to play a short local note.
%hook AVAudioPlayer
- (id)initWithContentsOfURL:(NSURL*)url error:(NSError**)outError {
    CaptureVoiceURL(url, @"AVAudioPlayer");
    return %orig;
}
- (id)initWithContentsOfURL:(NSURL*)url
               fileTypeHint:(NSString*)utiString
                      error:(NSError**)outError {
    CaptureVoiceURL(url, @"AVAudioPlayer/fileTypeHint");
    return %orig;
}
%end

// DM voice notes are pre-decrypted straight to disk (Documents/dm/.../
// decrypted-media-v2/.../*.m4a), so the captured URL is normally a local
// file URL already -- just copy it out and hand it to the share sheet. The
// network branch is kept as a fallback in case that ever changes.
static void DownloadVoiceMessage(NSURL* sourceURL) {
    NSString* extension = sourceURL.pathExtension.length ? sourceURL.pathExtension : @"m4a";
    NSURL* destination = [[NSURL fileURLWithPath:NSTemporaryDirectory()]
        URLByAppendingPathComponent:[NSString
                                         stringWithFormat:@"%@.%@", NSUUID.UUID.UUIDString, extension]];

    if (sourceURL.isFileURL) {
        NSError* copyError = nil;
        [[NSFileManager defaultManager] copyItemAtURL:sourceURL toURL:destination error:&copyError];
        if (copyError) {
            NSLog(@"[NFB] DownloadVoiceMessage copy failed: %@", copyError);
            return;
        }
        [BHTManager showSaveVC:destination];
        return;
    }

    TFNHUD* hud = [[objc_getClass("TFNHUD") alloc]
        initWithText:[[BHTBundle sharedBundle]
                          localizedStringForKey:@"DOWNLOAD_LIVE_ACTIVITY_DOWNLOADING"]];
    [hud show];
    NSURLSessionDownloadTask* task = [[NSURLSession sharedSession]
        downloadTaskWithURL:sourceURL
          completionHandler:^(NSURL* location, NSURLResponse* response, NSError* error) {
              dispatch_async(dispatch_get_main_queue(), ^{
                  [hud hide];
                  if (!location || error) {
                      return;
                  }
                  NSError* moveError = nil;
                  [[NSFileManager defaultManager] moveItemAtURL:location toURL:destination error:&moveError];
                  if (moveError) {
                      return;
                  }
                  [BHTManager showSaveVC:destination];
              });
          }];
    [task resume];
}

// MARK: - DM video download

// The DM UI is Swift now: media messages live in DMConversation.MessageAttachmentView,
// which hosts a shared TweetMediaAttachments media view exposing its models through
// -inlineMediaInfos. Collect the entities from whichever descendant carries them.
static NSArray* DMVideoEntities(UIView* attachmentView) {
    NSMutableArray* entities = [NSMutableArray new];

    EnumerateSubviewsRecursively(attachmentView, ^(UIView* view) {
        if (![view respondsToSelector:@selector(inlineMediaInfos)]) {
            return;
        }

        for (TFSTwitterMediaInfo* info in
             [(_TtC21TweetMediaAttachments14MultiMediaView*)view inlineMediaInfos]) {
            TFSTwitterEntityMedia* media = info.mediaEntity;
            if (media.videoInfo.variants.count > 0) {
                [entities addObject:media];
            }
        }
    });

    return [entities copy];
}

%hook _TtC14DMConversation21MessageAttachmentView
%property (nonatomic, strong) UIContextMenuInteraction* downloadMenuInteraction;
%property (nonatomic, strong) DownloadInlineButton* downloadHandler;
- (void)layoutSubviews {
    %orig;

    if ([BHTSettings boolForKey:@"download_videos"] && self.downloadMenuInteraction == nil) {
        self.downloadMenuInteraction = [[UIContextMenuInteraction alloc] initWithDelegate:self];
        [self addInteraction:self.downloadMenuInteraction];
    }
}
%new
- (UIContextMenuConfiguration*)contextMenuInteraction:(UIContextMenuInteraction*)interaction
                       configurationForMenuAtLocation:(CGPoint)location {
    NSArray* videoEntities = DMVideoEntities(self);
    if (videoEntities.count == 0) {
        return nil;
    }

    return [UIContextMenuConfiguration
        configurationWithIdentifier:nil
                    previewProvider:nil
                     actionProvider:^UIMenu* _Nullable(
                         NSArray<UIMenuElement*>* _Nonnull suggestedActions) {
                         UIAction* saveAction = [UIAction
                             actionWithTitle:
                                 [[BHTBundle sharedBundle]
                                     localizedTwitterStringForKey:@"DOWNLOAD_ACTIVITY_VIEW_LABEL"]
                                       image:[UIImage systemImageNamed:@"square.and.arrow.down"]
                                  identifier:nil
                                     handler:^(__kindof UIAction* _Nonnull action) {
                                         if (self.downloadHandler == nil) {
                                             self.downloadHandler = [%c(DownloadInlineButton) new];
                                         }
                                         [self.downloadHandler
                                             presentDownloadOptionsForMediaEntities:videoEntities];
                                     }];
                         return [UIMenu menuWithTitle:@"" children:@[saveAction]];
                     }];
}
%end


// MARK: - Chat voice bubble
//
// The audio view sits inside MessageAttachmentView but carries its own gesture
// rather than sharing the video download menu above, so that a long press on a
// voice note wins over the stock chat context menu.

static const void* kVoiceDownloadLongPressKey = &kVoiceDownloadLongPressKey;

static UILongPressGestureRecognizer* VoiceDownloadLongPressRecognizer(UIView* view) {
    return objc_getAssociatedObject(view, kVoiceDownloadLongPressKey);
}

static void SetVoiceDownloadLongPressRecognizer(UIView* view,
                                                UILongPressGestureRecognizer* recognizer) {
    objc_setAssociatedObject(view, kVoiceDownloadLongPressKey, recognizer,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%hook _TtC16ChatConversation26MessageAttachmentAudioView

- (void)layoutSubviews {
    %orig;

    if (![BHTSettings boolForKey:@"download_voice_messages"] ||
        VoiceDownloadLongPressRecognizer(self) != nil) {
        return;
    }

    UILongPressGestureRecognizer* longPress = [[UILongPressGestureRecognizer alloc]
        initWithTarget:self
                action:@selector(nfb_handleVoiceDownloadLongPress:)];
    longPress.minimumPressDuration = 0.5;
    longPress.numberOfTouchesRequired = 2;
    longPress.cancelsTouchesInView = NO;

    [self addGestureRecognizer:longPress];
    SetVoiceDownloadLongPressRecognizer(self, longPress);
}

// The view overrides -gestureRecognizerShouldBegin: for its own waveform pan
// gesture, and UIKit routes that override through for *every* recognizer
// attached to the view -- ours included. Without this passthrough the long
// press installs cleanly and then never begins.
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer*)gestureRecognizer {
    if (gestureRecognizer == VoiceDownloadLongPressRecognizer(self)) {
        return YES;
    }
    return %orig;
}

%new
- (void)nfb_handleVoiceDownloadLongPress:(UILongPressGestureRecognizer*)recognizer {
    if (recognizer.state != UIGestureRecognizerStateBegan) {
        return;
    }

    NSURL* voiceURL = nfbLastCapturedVoiceURL;
    if (voiceURL == nil) {
        return;
    }

    TFNActionItem* downloadItem = [objc_getClass("TFNActionItem")
        actionItemWithTitle:[[BHTBundle sharedBundle]
                                localizedStringForKey:@"DOWNLOAD_ACTIVITY_VIEW_LABEL"]
                  imageName:@"arrow_down_circle_stroke"
                     action:^{
                         DownloadVoiceMessage(voiceURL);
                     }];

    TFNMenuSheetViewController* sheet = [[objc_getClass("TFNMenuSheetViewController") alloc]
        initWithActionItems:@[downloadItem]];

    [sheet tfnPresentedCustomPresentFromViewController:topMostController()
                                              animated:YES
                                            completion:nil];
}

%end

// MARK: - Upload custom voice

// Overwrites the recording at the attachment's existing file path, so the
// composer picks up the replacement without any model changes.
%hook T1MediaAttachmentsViewCell
%property (nonatomic, strong) UIButton* uploadButton;
- (void)updateCellElements {
    %orig;

    BOOL isVoiceRecording = [self.attachment isKindOfClass:%c(TTMAssetVoiceRecording)];

    if (isVoiceRecording && self.uploadButton == nil) {
        TFNButton* removeButton = [self valueForKey:@"_removeButton"];
        if (removeButton == nil) {
            return;
        }

        self.uploadButton = [UIButton buttonWithType:UIButtonTypeCustom];
        UIImageSymbolConfiguration* smallConfig =
            [UIImageSymbolConfiguration configurationWithScale:UIImageSymbolScaleSmall];
        UIImage* arrowUpImage = [UIImage systemImageNamed:@"arrow.up" withConfiguration:smallConfig];
        [self.uploadButton setImage:arrowUpImage forState:UIControlStateNormal];
        [self.uploadButton addTarget:self
                              action:@selector(handleUploadButton:)
                    forControlEvents:UIControlEventTouchUpInside];
        [self.uploadButton setTintColor:UIColor.labelColor];
        [self.uploadButton setBackgroundColor:[UIColor blackColor]];
        [self.uploadButton.layer setCornerRadius:29 / 2];
        [self.uploadButton setTranslatesAutoresizingMaskIntoConstraints:false];

        [self addSubview:self.uploadButton];
        [NSLayoutConstraint activateConstraints:@[
            [self.uploadButton.trailingAnchor constraintEqualToAnchor:removeButton.leadingAnchor
                                                             constant:-10],
            [self.uploadButton.topAnchor constraintEqualToAnchor:removeButton.topAnchor],
            [self.uploadButton.widthAnchor constraintEqualToConstant:29],
            [self.uploadButton.heightAnchor constraintEqualToConstant:29],
        ]];
    }

    self.uploadButton.hidden = !isVoiceRecording;
}
%new
- (void)handleUploadButton:(UIButton*)sender {
    UIImagePickerController* videoPicker = [[UIImagePickerController alloc] init];
    videoPicker.mediaTypes = @[(NSString*)kUTTypeMovie];
    videoPicker.delegate = self;

    [topMostController() presentViewController:videoPicker animated:YES completion:nil];
}
%new
- (void)imagePickerController:(UIImagePickerController*)picker
    didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id>*)info {
    NSURL* videoURL = info[UIImagePickerControllerMediaURL];
    TTMAssetVoiceRecording* attachment = self.attachment;
    NSURL* recorder_url = [NSURL fileURLWithPath:attachment.filePath];

    if (recorder_url != nil) {
        NSFileManager* fileManager = [NSFileManager defaultManager];

        NSError* error = nil;
        if ([fileManager fileExistsAtPath:[recorder_url path]]) {
            [fileManager removeItemAtURL:recorder_url error:&error];
            if (error) {
                NSLog(@"[BHTwitter] Error removing existing file: %@", error);
            }
        }

        [fileManager copyItemAtURL:videoURL toURL:recorder_url error:&error];
        if (error) {
            NSLog(@"[BHTwitter] Error copying file: %@", error);
        }
    }

    [picker dismissViewControllerAnimated:true completion:nil];
}
%new
- (void)imagePickerControllerDidCancel:(UIImagePickerController*)picker {
    [picker dismissViewControllerAnimated:true completion:nil];
}
%end

// MARK: - Save tweet as an image

%hook TTAStatusInlineShareButton
- (void)didLongPressActionButton:(UILongPressGestureRecognizer*)gestureRecognizer {
    if ([BHTSettings boolForKey:@"tweet_to_image"]) {
        if (gestureRecognizer.state == UIGestureRecognizerStateBegan) {
            UIView* statusView = self.superview;
            while (statusView && ![statusView respondsToSelector:@selector(eventHandler)]) {
                statusView = statusView.superview;
            }

            UIView* tweetView = nil;
            id eventHandler = [(T1StandardStatusView*)statusView eventHandler];
            if ([eventHandler isKindOfClass:UIView.class]) {
                tweetView = eventHandler;
            }

            if (tweetView == nil) {
                UIView* ancestor = self.superview;
                while (ancestor && ![ancestor isKindOfClass:UITableViewCell.class] &&
                       ![ancestor isKindOfClass:UICollectionViewCell.class]) {
                    ancestor = ancestor.superview;
                }
                tweetView = ancestor;
            }

            if (tweetView == nil) {
                return %orig;
            }

            UIImage* tweetImage = imageFromView(tweetView);
            NSData* pngData = UIImagePNGRepresentation(tweetImage);
            NSURL* pngURL = [[NSURL fileURLWithPath:NSTemporaryDirectory()]
                URLByAppendingPathComponent:[NSString
                                                stringWithFormat:@"%@.png", [[NSUUID UUID] UUIDString]]];
            [pngData writeToURL:pngURL atomically:YES];
            UIActivityViewController* acVC =
                [[UIActivityViewController alloc] initWithActivityItems:@[pngURL]
                                                  applicationActivities:nil];
            if (is_iPad()) {
                acVC.popoverPresentationController.sourceView = self;
                acVC.popoverPresentationController.sourceRect = self.frame;
            }
            [topMostController() presentViewController:acVC animated:true completion:nil];
            return;
        }
    }
    return %orig;
}
%end

// MARK: - Tweet video download

// 11.98's TFNActionItem exposes -isDisabled, while the newer action-list
// renderer asks each item for -enabled. Keep that compatibility method local
// to our injected item rather than changing every native action item.
static BOOL NFBVideoActionItemEnabled(id item, SEL selector) {
    SEL isDisabled = @selector(isDisabled);
    if (![item respondsToSelector:isDisabled]) return YES;
    IMP implementation = [item methodForSelector:isDisabled];
    return !((BOOL (*)(id, SEL))implementation)(item, isDisabled);
}

static Class NFBVideoActionItemClass(void) {
    static Class itemClass = Nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class baseClass = objc_getClass("TFNActionItem");
        if (!baseClass) return;
        itemClass = objc_allocateClassPair(baseClass, "NFBVideoDownloadActionItem", 0);
        if (!itemClass) return;
        if (!class_addMethod(itemClass, @selector(enabled),
                             (IMP)NFBVideoActionItemEnabled, "B@:")) {
            objc_disposeClassPair(itemClass);
            itemClass = Nil;
            return;
        }
        objc_registerClassPair(itemClass);
    });
    return itemClass;
}

// Read only Objective-C object getters, never Swift ivars or arbitrary KVC paths.
static id NFBMediaObject(id object, SEL selector) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    if (!method || method_getNumberOfArguments(method) != 2) return nil;
    char result[8] = {0};
    method_getReturnType(method, result, sizeof(result));
    if (result[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static void NFBCollectDownloadableMedia(id collection, NSMutableOrderedSet* result) {
    if (![collection isKindOfClass:NSArray.class]) return;
    Class mediaClass = objc_getClass("TFSTwitterEntityMedia");
    for (TFSTwitterEntityMedia* media in collection) {
        if (!mediaClass || ![media isKindOfClass:mediaClass] ||
            (media.mediaType != 2 && media.mediaType != 3)) continue;
        for (TFSTwitterEntityMediaVideoVariant* variant in media.videoInfo.variants) {
            if (![variant.contentType isEqualToString:@"video/mp4"] &&
                ![variant.contentType isEqualToString:@"application/x-mpegURL"]) continue;
            NSURL* url = variant.url.length ? [NSURL URLWithString:variant.url] : nil;
            if (url.host.length && [url.scheme.lowercaseString isEqualToString:@"https"]) {
                [result addObject:media];
                break;
            }
        }
    }
}

static void NFBCollectStatusMedia(id status, NSMutableOrderedSet* result) {
    id extended = NFBMediaObject(status, @selector(extendedEntities));
    NFBCollectDownloadableMedia([extended isKindOfClass:NSArray.class]
        ? extended : NFBMediaObject(extended, @selector(media)), result);
    NFBCollectDownloadableMedia(NFBMediaObject(NFBMediaObject(status, @selector(entities)),
                                              @selector(media)), result);
}

static NSArray* NFBDownloadableStatusMedia(id status) {
    NSMutableOrderedSet* result = [NSMutableOrderedSet orderedSet];
    NFBCollectStatusMedia(status, result);
    if (!result.count) NFBCollectStatusMedia(NFBMediaObject(status, @selector(retweetedStatus)), result);
    if (!result.count) NFBCollectStatusMedia(NFBMediaObject(status, @selector(quotedStatus)), result);
    return result.array;
}

// Only append our own compatible action to lists rendered as TFNActionItems.
static NSArray* NFBAddVideoDownloadAction(NSArray* origItems, NSArray* mediaEntities) {
    if (![origItems isKindOfClass:NSArray.class] || !origItems.count || !mediaEntities.count) {
        return origItems;
    }
    Class baseClass = objc_getClass("TFNActionItem");
    Class itemClass = NFBVideoActionItemClass();
    if (!baseClass || !itemClass) return origItems;
    for (id item in origItems) {
        if (![item isKindOfClass:baseClass] || [item isKindOfClass:itemClass]) return origItems;
        if ([NFBMediaObject(item, @selector(actionIdentifier))
                isEqual:@"com.twitter.activity.DownloadVideo"]) return origItems;
    }
    TFNActionItem* downloadItem = [(id)itemClass
        actionItemWithTitle:[[BHTBundle sharedBundle] localizedStringForKey:@"DOWNLOAD_VIDEOS_TITLE"]
                  imageName:@"arrow_down_circle_stroke"
                     action:^{
                         DownloadInlineButton* downloader = [DownloadInlineButton new];
                         [downloader presentDownloadOptionsForMediaEntities:mediaEntities];
                     }];
    // Some versions implement the factory with a hard-coded base allocation.
    if (object_getClass(downloadItem) == baseClass &&
        class_getInstanceSize(baseClass) == class_getInstanceSize(itemClass)) {
        object_setClass(downloadItem, itemClass);
    }
    if (![downloadItem respondsToSelector:@selector(enabled)]) return origItems;
    NSMutableArray* newItems = [origItems mutableCopy];
    [newItems insertObject:downloadItem atIndex:newItems.count - 1];
    return newItems;
}

%hook UIViewController
- (NSArray*)_t1_actionItemsForStatus:(__unsafe_unretained id)status
                             account:(__unsafe_unretained id)account
                     shareableEntity:(__unsafe_unretained id)shareableEntity
                           entityURL:(__unsafe_unretained id)entityURL
                              source:(__unsafe_unretained id)source
                             options:(NSUInteger)options
                     scribeComponent:(__unsafe_unretained id)scribeComponent
                           doneBlock:(id __autoreleasing *)doneBlock {
    // On 11.98 this is a pointer to the completion block (N^@?), not an object.
    NSArray* origItems = %orig;
    if (![BHTSettings boolForKey:@"download_videos"]) return origItems;
    return NFBAddVideoDownloadAction(origItems, NFBDownloadableStatusMedia(status));
}

- (NSArray*)t1_mediaActivityViewActionItemsForStatus:(id)status
                                           account:(id)account
                                             image:(id)image
                                         mediaInfo:(id)mediaInfo
                                       shortTitles:(BOOL)shortTitles
                                        sourceView:(UIView*)sourceView {
    NSArray* origItems = %orig;
    if (![BHTSettings boolForKey:@"download_videos"]) return origItems;
    // A selected photo must not download a sibling video from the same post.
    id media = NFBMediaObject(mediaInfo, @selector(mediaEntity));
    if (!media) return origItems;
    NSMutableOrderedSet* result = [NSMutableOrderedSet orderedSet];
    NFBCollectDownloadableMedia(@[media], result);
    return NFBAddVideoDownloadAction(origItems, result.array);
}
%end

// The immersive video "..." is a separate Swift settings controller. Use its
// actual presenting player and current card, not the last URL played globally.
static NSArray* NFBImmersiveSettingsMedia(UIViewController* controller, NSUInteger depth) {
    if (!controller || depth == 0) return nil;
    if ([controller isKindOfClass:objc_getClass("T1ImmersiveViewController")] ||
        [controller isKindOfClass:objc_getClass("T1ImmersiveViewControllerV2")]) {
        id card = NFBMediaObject(controller, @selector(getCurrentCardView));
        return NFBDownloadableStatusMedia(NFBMediaObject(card, @selector(status)));
    }
    if ([controller isKindOfClass:UINavigationController.class]) {
        return NFBImmersiveSettingsMedia([(UINavigationController*)controller topViewController], depth - 1);
    }
    if ([controller isKindOfClass:UITabBarController.class]) {
        return NFBImmersiveSettingsMedia([(UITabBarController*)controller selectedViewController], depth - 1);
    }
    for (UIViewController* child in controller.childViewControllers.reverseObjectEnumerator) {
        if (!child.isViewLoaded || !child.view.window || child.view.hidden) continue;
        NSArray* media = NFBImmersiveSettingsMedia(child, depth - 1);
        if (media.count) return media;
    }
    return nil;
}

static NSArray* NFBMediaForImmersiveSheet(UIViewController* sheet) {
    if (![BHTSettings boolForKey:@"download_videos"]) return nil;
    NSArray* media = nil;
    for (UIViewController* owner = sheet; owner && !media.count; owner = owner.parentViewController) {
        media = NFBImmersiveSettingsMedia(owner.presentingViewController, 5);
    }
    return media;
}

@interface TFNItemsDataViewController (NFBImmersiveDownload)
- (void)useDataViewAdapter:(id)adapter forItemsOfClass:(Class)itemClass;
@end

@interface NFBImmersiveDownloadItem : NSObject
@property(nonatomic, copy) NSArray* media;
@end
@implementation NFBImmersiveDownloadItem
@end

// The 11.98 Swift settings model stores both native download branches with
// the same inline "incoming_stroke" icon; offline uses its own icons.
// Gate this read-only identification on the exact inspected Mach-O build.
static Ivar NFBPinnedSettingsIconIvar(Class modelClass) {
    static Ivar iconIvar;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method initializer = class_getInstanceMethod(modelClass, @selector(init));
        Dl_info info;
        if (!initializer || !dladdr((const void*)method_getImplementation(initializer), &info)) return;
        const struct mach_header_64* header = info.dli_fbase;
        if (!header || header->magic != MH_MAGIC_64) return;
        const uint8_t uuid[] = {0xaf, 0xf4, 0x36, 0x71, 0x0f, 0x9a, 0x32, 0x26,
                                0x94, 0x8f, 0xfc, 0x8f, 0xce, 0x66, 0xe1, 0x56};
        const uint8_t* command = (const uint8_t*)(header + 1);
        size_t remaining = header->sizeofcmds;
        for (uint32_t i = 0; i < header->ncmds && remaining >= sizeof(struct load_command); i++) {
            const struct load_command* load = (const void*)command;
            if (load->cmdsize < sizeof(*load) || load->cmdsize > remaining) return;
            if (load->cmd == LC_UUID && load->cmdsize == sizeof(struct uuid_command) &&
                !memcmp(((const struct uuid_command*)load)->uuid, uuid, sizeof(uuid))) {
                Ivar candidate = class_getInstanceVariable(modelClass, "imageName");
                ptrdiff_t offset = candidate ? ivar_getOffset(candidate) : -1;
                if (offset >= 0 && (size_t)offset + 16 <= class_getInstanceSize(modelClass)) {
                    iconIvar = candidate;
                }
                return;
            }
            remaining -= load->cmdsize;
            command += load->cmdsize;
        }
    });
    return iconIvar;
}

static NFBImmersiveMenuItemKind NFBClassifyImmersiveItem(id item) {
    if ([item isKindOfClass:NFBImmersiveDownloadItem.class]) return NFBImmersiveMenuFallbackDownload;
    Class modelClass = objc_getClass("_TtC14T1TwitterSwift21ImmersiveSettingsItem");
    if (!modelClass || object_getClass(item) != modelClass) return NFBImmersiveMenuOther;
    Ivar icon = NFBPinnedSettingsIconIvar(modelClass);
    if (!icon) return NFBImmersiveMenuUnknown;
    const uint8_t* bytes = (const uint8_t*)(__bridge const void*)item + ivar_getOffset(icon);
    if (bytes[15] == 0xef && !memcmp(bytes, "incoming_stroke", 15)) return NFBImmersiveMenuNativeDownload;
    if (bytes[15] == 0xed && !memcmp(bytes, "column_stroke", 13)) return NFBImmersiveMenuGoToPost;
    return NFBImmersiveMenuOther;
}

static NSString* NFBImmersiveDownloadTitle(void) {
    NSString* key = @"NFB_IMMERSIVE_DOWNLOAD_VIDEO";
    NSString* title = [[BHTBundle sharedBundle] localizedStringForKey:key];
    return title.length && ![title isEqualToString:key] ? title : @"Download video";
}

static UITableViewCell* NFBImmersiveDownloadCell(id self, SEL cmd, id controller, id item, id options, id path) {
    UITableViewCell* cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.backgroundColor = UIColor.clearColor;
    UILabel* label = [UILabel new];
    label.text = NFBImmersiveDownloadTitle();
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = UIColor.labelColor;
    UIImageView* icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.down.to.line"]];
    icon.tintColor = label.textColor;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    UIStackView* content = [[UIStackView alloc] initWithArrangedSubviews:@[icon, label]];
    content.alignment = UIStackViewAlignmentCenter;
    content.spacing = 12;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16],
        [content.trailingAnchor constraintLessThanOrEqualToAnchor:cell.contentView.trailingAnchor constant:-16],
        [content.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:24],
        [icon.heightAnchor constraintEqualToConstant:24]
    ]];
    cell.accessibilityLabel = label.text;
    cell.accessibilityTraits |= UIAccessibilityTraitButton;
    return cell;
}

static CGFloat NFBImmersiveDownloadHeight(id self, SEL cmd, id controller, id item, id options, id path) {
    return MAX(48.0, ceil([UIFont preferredFontForTextStyle:UIFontTextStyleBody].lineHeight) + 16.0);
}

static BOOL NFBImmersiveDownloadHighlight(id self, SEL cmd, id controller, id item, id options, id path) {
    return YES;
}

static void NFBImmersiveDownloadSelected(id self, SEL cmd, id controller, NFBImmersiveDownloadItem* item,
                                         id options, NSIndexPath* path) {
    if (![item isKindOfClass:NFBImmersiveDownloadItem.class] ||
        ![BHTSettings boolForKey:@"download_videos"] || !item.media.count) return;
    [(UITableView*)NFBMediaObject(controller, @selector(tableView)) deselectRowAtIndexPath:path animated:YES];
    DownloadInlineButton* downloader = [DownloadInlineButton new];
    [downloader presentDownloadOptionsForMediaEntities:item.media];
}

static BOOL NFBRegisterImmersiveDownloadAdapter(TFNItemsDataViewController* sheet) {
    static char key;
    if (objc_getAssociatedObject(sheet, &key)) return YES;
    if (![sheet respondsToSelector:@selector(useDataViewAdapter:forItemsOfClass:)]) return NO;
    static Class adapterClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class base = objc_getClass("TFNItemsDataViewAdapter");
        Class native = objc_getClass("_TtC14T1TwitterSwift28ImmersiveSettingsItemAdapter");
        if (!base || !native || ![native isSubclassOfClass:base]) return;
        Class candidate = objc_allocateClassPair(base, "NFBImmersiveDownloadAdapter", 0);
        if (!candidate) return;
        struct { SEL selector; IMP impl; const char* type; } methods[] = {
            {@selector(dataViewController:tableViewCellForItem:withOptions:atIndexPath:), (IMP)NFBImmersiveDownloadCell, "@48@0:8@16@24@32@40"},
            {@selector(dataViewController:tableViewHeightForItem:withOptions:atIndexPath:), (IMP)NFBImmersiveDownloadHeight, "d48@0:8@16@24@32@40"},
            {@selector(dataViewController:shouldHighlightItem:withOptions:atIndexPath:), (IMP)NFBImmersiveDownloadHighlight, "B48@0:8@16@24@32@40"},
            {@selector(dataViewController:didSelectItem:withOptions:atIndexPath:), (IMP)NFBImmersiveDownloadSelected, "v48@0:8@16@24@32@40"}
        };
        for (NSUInteger i = 0; i < sizeof(methods) / sizeof(methods[0]); i++) {
            Method method = class_getInstanceMethod(native, methods[i].selector);
            if (!method || strcmp(method_getTypeEncoding(method), methods[i].type) ||
                !class_addMethod(candidate, methods[i].selector, methods[i].impl, methods[i].type)) {
                objc_disposeClassPair(candidate);
                return;
            }
        }
        objc_registerClassPair(candidate);
        adapterClass = candidate;
    });
    id adapter = [[adapterClass alloc] init];
    if (!adapter) return NO;
    objc_setAssociatedObject(sheet, &key, adapter, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [sheet useDataViewAdapter:adapter forItemsOfClass:NFBImmersiveDownloadItem.class];
    return YES;
}

static NSArray* NFBSectionsForImmersiveSheet(TFNItemsDataViewController* sheet, NSArray* sections) {
    if (!NSThread.isMainThread) return sections;
    return NFBImmersiveDownloadSections(sections, ^NFBImmersiveMenuItemKind(id item) {
        return NFBClassifyImmersiveItem(item);
    }, ^id(id existing) {
        NSArray* media = NFBMediaForImmersiveSheet(sheet);
        if (!media.count || !NFBRegisterImmersiveDownloadAdapter(sheet)) return nil;
        NFBImmersiveDownloadItem* item = existing ?: [NFBImmersiveDownloadItem new];
        item.media = media;
        return item;
    });
}

%hook _TtC14T1TwitterSwift31ImmersiveSettingsViewController
- (void)setSections:(NSArray*)sections {
    %orig(NFBSectionsForImmersiveSheet((TFNItemsDataViewController*)self, sections));
}
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    // The presenter is not attached when the initial sections are assigned.
    TFNItemsDataViewController* sheet = (TFNItemsDataViewController*)self;
    NSArray* sections = sheet.sections;
    NSArray* updated = NFBSectionsForImmersiveSheet(sheet, sections);
    if (updated != sections) sheet.sections = updated;
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    TFNItemsDataViewController* sheet = (TFNItemsDataViewController*)self;
    NSArray* sections = sheet.sections;
    NSArray* updated = NFBSectionsForImmersiveSheet(sheet, sections);
    if (updated != sections) sheet.sections = updated;
}
%end

// Restore the inline video action lost when the archived tweak was replaced.
@interface NFBVideoDownloadActionButton : UIButton
@property(nonatomic, weak) TTAStatusInlineActionsView* delegate;
@property(nonatomic, strong) id viewModel;
@property(nonatomic, strong) id buttonAnimator;
@property(nonatomic, assign) NSUInteger inlineActionType;
@property(nonatomic, assign) NSUInteger displayType;
@property(nonatomic, assign) UIEdgeInsets touchInsets;
@end

@implementation NFBVideoDownloadActionButton
+ (CGSize)buttonImageSizeUsingViewModel:(id)model options:(NSUInteger)options overrideButtonSize:(CGSize)size account:(id)account { return CGSizeZero; }
+ (BOOL)enabled { return YES; }
- (BOOL)enabled { return [super isEnabled]; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.inlineActionType = 131;
        self.tintColor = [UIColor colorWithWhite:0.43 alpha:1.0];
        [self setImage:[UIImage systemImageNamed:@"arrow.down"] forState:UIControlStateNormal];
        [self addTarget:self action:@selector(nfb_downloadTapped) forControlEvents:UIControlEventTouchUpInside];
    }
    return self;
}
- (instancetype)initWithOptions:(NSUInteger)options overrideSize:(id)size account:(id)account { return [self initWithFrame:CGRectZero]; }
- (instancetype)initWithInlineActionType:(NSUInteger)type options:(NSUInteger)options overrideSize:(id)size account:(id)account { return [self initWithFrame:CGRectZero]; }
- (void)nfb_downloadTapped {
    id model = self.delegate.viewModel ?: self.viewModel;
    if (![model respondsToSelector:@selector(representedMediaEntities)]) return;
    NSArray* media = [model valueForKey:@"representedMediaEntities"];
    if (![media isKindOfClass:NSArray.class] || media.count == 0) return;
    DownloadInlineButton* handler = objc_getAssociatedObject(self, @selector(nfb_downloadTapped));
    if (!handler) {
        handler = [DownloadInlineButton new];
        objc_setAssociatedObject(self, @selector(nfb_downloadTapped), handler, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [handler presentDownloadOptionsForMediaEntities:media];
}
- (void)statusDidUpdate:(id)status options:(NSUInteger)options displayTextOptions:(NSUInteger)textOptions animated:(BOOL)animated {}
- (void)statusDidUpdate:(id)status options:(NSUInteger)options displayTextOptions:(NSUInteger)textOptions animated:(BOOL)animated featureSwitches:(id)switches {}
- (id)_t1_imageNamed:(id)name fitSize:(CGSize)size fillColor:(id)fill { return nil; }
+ (id)_t1_imageNamed:(id)name fitSize:(CGSize)size fillColor:(id)fill { return nil; }
- (void)setTouchInsets:(UIEdgeInsets)insets { _touchInsets = insets; self.imageEdgeInsets = insets; }
#define NFB_INLINE_METRIC(name, value) - (typeof(value))name { return value; } + (typeof(value))name { return value; }
NFB_INLINE_METRIC(extraWidth, 40.0)
NFB_INLINE_METRIC(extraWidthWithStyle, 40.0)
NFB_INLINE_METRIC(trailingEdgeInset, 6.0)
NFB_INLINE_METRIC(visibility, (NSUInteger)1)
NFB_INLINE_METRIC(alternateInlineActionType, (NSUInteger)6)
NFB_INLINE_METRIC(touchInsetPriority, (NSUInteger)2)
NFB_INLINE_METRIC(shouldShowCount, NO)
NFB_INLINE_METRIC(horizontalLayoutOffset, 0.0)
#undef NFB_INLINE_METRIC
- (NSString*)actionSheetTitle { return @"Download"; }
@end
