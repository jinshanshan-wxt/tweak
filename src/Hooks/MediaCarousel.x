// Native media carousel and experimental still-photo composer capacity for 11.98.
#import "HookHelpers.h"
#import "Core/NFBPhotoCapacity.h"

@interface TFNTwitterComposition (NFBPhotoCapacity)
@property (nonatomic, readonly) NSArray *attachments;
- (BOOL)hasAnimatedImageAttachments;
- (BOOL)hasVideoAttachments;
- (BOOL)hasPoll;
@end

@interface TFNTwitterCompositionAttachments : NSObject
- (NSArray *)attachments;
@end

@interface T1TweetComposeViewController (NFBPhotoCapacity)
- (TFNTwitterComposition *)activeComposition;
@end

@interface TUINativePhotoPicker : UIViewController
@property (nonatomic) NSInteger filter;
@end

// Pinned 11.98 implementation: type 1 is TTMAssetImage, type 2 is animated.
// Never infer a type from a filename or let an unknown model bypass validation.
@protocol NFBPhotoAttachment <NSObject>
- (NSUInteger)attachmentType;
- (id)objectIdentifier;
@end

static BOOL ExperimentalPhotos(void) {
    return [BHTSettings boolForKey:@"experimental_twenty_photos"];
}

static BOOL StillPhotoList(NSArray *attachments) {
    if (![attachments isKindOfClass:NSArray.class]) return NO;
    for (id<NFBPhotoAttachment> item in attachments) {
        if (![item respondsToSelector:@selector(attachmentType)] || item.attachmentType != 1) return NO;
    }
    return YES;
}

static BOOL CompositionAllowsPhotos(TFNTwitterComposition *composition) {
    if (![composition isKindOfClass:objc_getClass("TFNTwitterComposition")] ||
        ![composition respondsToSelector:@selector(attachments)] ||
        ![composition respondsToSelector:@selector(hasAnimatedImageAttachments)] ||
        ![composition respondsToSelector:@selector(hasVideoAttachments)] ||
        ![composition respondsToSelector:@selector(hasPoll)]) return NO;
    return ![composition hasAnimatedImageAttachments] && ![composition hasVideoAttachments] &&
           ![composition hasPoll] && StillPhotoList(composition.attachments);
}

%hook TFNTwitterComposition

- (NSUInteger)maxNumberOfPhotos {
    NSUInteger original = %orig;
    return ExperimentalPhotos() && CompositionAllowsPhotos(self) ? NFBPhotoLimit(original) : original;
}

- (BOOL)canAddImageAttachment {
    BOOL allowed = %orig;
    if (allowed || !ExperimentalPhotos() || !CompositionAllowsPhotos(self)) return allowed;
    NSUInteger count = self.attachments.count;
    return NFBPhotoCanExtend(count, NO);
}

%end

%hook TFNTwitterCompositionAttachments

// The original validator uses a literal four, even when maxNumberOfPhotos is
// overridden. Preserve it for every in-range request and for non-photo media.
- (BOOL)_canAddAttachmentIdentifier:(id<NFBPhotoAttachment>)candidate byRemovingAttachmentAtIndex:(NSUInteger)removedIndex {
    BOOL original = %orig;
    if (original || !ExperimentalPhotos() ||
        ![candidate respondsToSelector:@selector(attachmentType)] || candidate.attachmentType != 1 ||
        ![candidate respondsToSelector:@selector(objectIdentifier)] ||
        ![self respondsToSelector:@selector(attachments)]) return original;

    NSArray *existing = [self attachments];
    if (![existing isKindOfClass:NSArray.class]) return NO;
    if (removedIndex != NSNotFound && removedIndex >= existing.count) return NO;
    BOOL replaces = removedIndex != NSNotFound;
    if (!NFBPhotoCanExtend(existing.count, replaces)) return NO;

    id identifier = candidate.objectIdentifier;
    for (NSUInteger i = 0; i < existing.count; i++) {
        if (replaces && i == removedIndex) continue;
        id<NFBPhotoAttachment> item = existing[i];
        if (![item respondsToSelector:@selector(attachmentType)] || item.attachmentType != 1 ||
            ![item respondsToSelector:@selector(objectIdentifier)]) return NO;
        if (item == candidate || (identifier && [item.objectIdentifier isEqual:identifier])) return NO;
    }
    return YES;
}

%end

%hook TUINativePhotoPicker

// Only the full Tweet composer passes itself as this delegate in 11.98.
// DM, profile, poll, and single-asset pickers retain their original limits.
- (id)initWithSelectionLimit:(NSInteger)limit allowLivePhotos:(BOOL)allowLivePhotos loadAssetsImmediately:(BOOL)loadAssetsImmediately delegate:(id)delegate {
    Class composerClass = objc_getClass("T1TweetComposeViewController");
    BOOL expanded = ExperimentalPhotos() && limit == 4 && composerClass &&
        [delegate isKindOfClass:composerClass] &&
        [delegate respondsToSelector:@selector(activeComposition)] &&
        CompositionAllowsPhotos([(T1TweetComposeViewController *)delegate activeComposition]) &&
        [self respondsToSelector:@selector(setFilter:)];
    if (expanded) {
        limit = (NSInteger)NFBPhotoLimit((NSUInteger)limit);
        allowLivePhotos = NO;
    }
    id result = %orig(limit, allowLivePhotos, loadAssetsImmediately, delegate);
    // Native picker filter 0 corresponds to PHPickerFilter.images in 11.98.
    // The regular mixed-media picker remains available with the experiment off.
    if (expanded) [result setFilter:0];
    return result;
}

%end
