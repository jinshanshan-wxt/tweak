#!/usr/bin/env python3
"""Regression checks for the v7 port and the pinned 11.98 carousel metrics."""
import hashlib
import plistlib
import re
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path
from hook_abi import manifest, render as render_abi
from carousel_layout_1198 import CAROUSEL_FRAMEWORK, compact_carousel_layout
from sidebar_order_1198 import SIDEBAR_FRAMEWORK, SLOT_INSTRUCTIONS, order_sidebar_bookmarks

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / 'branding'))
import ipa_branding
from launch_asset import build_launch_asset
assert (root / 'src/Core/HookABI.h').read_text() == render_abi(), 'Hook ABI manifest is stale'
assert hashlib.sha256((root / 'keychainfix/Tweak.x').read_bytes()).hexdigest() == '83c4864bbfd1243135d5bae25a023d381c83bbaaef0a3fd13ec95e313c792bb1'
assert hashlib.sha256((root / 'IOS26Compatibility.x').read_bytes()).hexdigest() == '1516732042a974aee12227d045c678cef4c4b715f95ada2ee2c3f1fbb813f971'
makefile = (root / 'Makefile').read_text()
sources = next(line for line in makefile.splitlines() if line.startswith('BHTwitter_FILES'))
assert 'find src' in sources and 'IOS26Compatibility.x' in sources
assert all(f not in sources for f in ('ClassicLogin.x', 'ModernSettingsViewController.m', 'BHDownloadInlineButton.m', ' Tweak.x'))

with zipfile.ZipFile(root / 'packages/base-11.98-stable.ipa') as archive:
    info = plistlib.loads(archive.read('Payload/Twitter.app/Info.plist'))
    assert info['CFBundleShortVersionString'] == '11.98'
    assert info.get('UIDesignRequiresCompatibility') is True
    binary = archive.read(f'Payload/Twitter.app/{SIDEBAR_FRAMEWORK}')
    for selector in (b'toggleZoomAtPoint:animated:', b'_zoomAtPointInImageView:scale:', b'initialZoomScale'):
        assert selector + b'\0' in binary, f'Missing zoom selector: {selector!r}'
    assert struct.unpack_from('<I', binary, 0x407350) == (0x943dc8ec,), 'Native photo double-tap route'
    assert struct.unpack_from('<I', binary, 0x4e3524) == (0x1437e727,), 'Native animated focal zoom'
    for selector in (b'_t1_layoutTabBar', b'_t1_updateBackground', b'tabBarBackgroundView',
                     b'tabBarDivider', b'blurHandler'):
        assert selector + b'\0' in binary, f'Missing classic tab bar selector: {selector!r}'
    # The divider is a child of the tabs, whereas the old blur and tabs are
    # siblings in the background container.
    assert struct.unpack_from('<3I', binary, 0x265598) == (0xf8766a60, 0xf8776a62, 0x9441eb28)
    assert struct.unpack_from('<3I', binary, 0x265ea0) == (0xf8756a60, 0xf8776a62, 0x9441e8e6)
    ordered_sidebar = order_sidebar_bookmarks(binary)
    for offset, stock, replacement in SLOT_INSTRUCTIONS:
        assert struct.unpack_from('<I', ordered_sidebar, offset) == (replacement,)
        struct.pack_into('<I', ordered_sidebar, offset, stock)
    assert ordered_sidebar == binary, 'Patch must only change the known sidebar row slots'
    del ordered_sidebar
    assert struct.unpack_from('<I', binary, 0x8a4988) == (0x942b7c26,), 'Drawer snapshot call'
    assert struct.unpack_from('<I', binary, 0x8a6d5c) == (0x9429c211,), 'Drawer Bookmarks gate call'
    assert struct.unpack_from('<I', binary, 0x8a6d84) == (0x94000eff,), 'Native Bookmarks row'
    assert struct.unpack_from('<I', binary, 0x8a6c7c) == (0x94002e2e,), 'Native History row'
    assert struct.unpack_from('<3I', binary, 0x2d0b84) == (0x52800023, 0xaa1303e4, 0x94425705), 'Bookmarks taps route to History tab 1'
    media_binary = archive.read(f'Payload/Twitter.app/{CAROUSEL_FRAMEWORK}')
    # Verify exact byte ranges, not just the presence of the new constants.
    compact_media = compact_carousel_layout(media_binary)
    assert compact_media[:0x1636da5] == media_binary[:0x1636da5]
    assert compact_media[0x1636da5] == 0x02 and media_binary[0x1636da5] == 0x05
    assert compact_media[0x1636da6:0x1636db5] == media_binary[0x1636da6:0x1636db5]
    assert compact_media[0x1636db5] == 0x03 and media_binary[0x1636db5] == 0x05
    assert compact_media[0x1636db6:] == media_binary[0x1636db6:]
    try:
        compact_carousel_layout(compact_media)
    except ValueError:
        pass
    else:
        raise AssertionError('Carousel geometry patch accepted a different input framework')
    del compact_media
    # The carousel reads the two warning gates through independent native paths.
    assert b'sensitive_tweet_warnings_enabled\0' in binary
    assert b'tweet_with_visibility_results_prefer_gql_media_interstitial_enabled\0' in media_binary
    assert b'configureSensitiveOverlaysFor:account:store:delegate:tapTarget:tapAction:\0' in binary
    assert b'clearSensitiveOverlays\0' in media_binary
    for selector in (b'ios_ui_multi_media_carousel_enabled', b'TTACoreAnatomyFeatures',
                     b'_TtC21TweetMediaAttachments22MultiMediaCarouselView', b'maxNumberOfPhotos',
                     b'canAddImageAttachment', b'_canAddAttachmentIdentifier:byRemovingAttachmentAtIndex:',
                     b'initWithSelectionLimit:allowLivePhotos:loadAssetsImmediately:delegate:'):
        assert selector + b'\0' in media_binary, f'Missing native media selector: {selector!r}'
    assert struct.unpack_from('<II', media_binary, 0x6d1bdc) == (0x52800080, 0xd65f03c0), 'Stock photo cap changed'
    assert struct.unpack_from('<II', media_binary, 0x5c6378) == (0x52800020, 0xd65f03c0), 'Still photo attachment type changed'
    assert struct.unpack_from('<II', media_binary, 0x5c0e10) == (0x52800040, 0xd65f03c0), 'Animated attachment type changed'
    # Pinned base's +[T1PanelIdentity stringForPanelID:] indexes this CFString
    # table. Catch accidental use of the newer upstream's different panel IDs.
    for panel_id, panel_name in {14: '__PANEL_BIRDWATCH', 15: '__PANEL_GROK',
                                 16: '__PANEL_Media', 17: '__PANEL_PREMIUMHUB',
                                 18: '__PANEL_JOBS', 19: '__PANEL_PAYMENTS',
                                 22: '__PANEL_NEWS'}.items():
        cfstring = struct.unpack_from('<Q', binary, 0x18ac3b0 + (panel_id - 1) * 8)[0] & 0xffffffff
        string_addr = struct.unpack_from('<Q', binary, cfstring + 16)[0] & 0xffffffff
        assert binary[string_addr:binary.index(b'\0', string_addr)].decode() == panel_name
    for selector in ('initWithUsername:userID:', 'updateUserInfoAndCredentialsWithToken:secret:username:',
                     'private_startLoginFlowWithSender:', 'makeOnboardingViewControllerWithOCFFallback:completion:',
                     'viewAccount:animated:', 'addAccount:', 'saveSharedTwitter', 'animateRevealWithCompletion:'):
        assert selector.encode() + b'\0' in binary, f'Missing 11.98 selector: {selector}'

session = (root / 'src/Hooks/WebCreateTweet.x').read_text()
assert 'postingUserID = userIDFromTwid(WebTwid)' not in session
assert '[hosts containsObject:url.host.lowercaseString]' in session
assert 'isCreateTweet && nativeCreateTweetInterceptEnabled() && cookieReplication' in session
assert 'kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly' in session
assert '[authorization containsString:marker]' in session
login = (root / 'src/Hooks/LoginCompatibility.x').read_text()
assert 'makeOnboardingViewControllerWithOCFFallback:' in login
assert 'makeOnboardingViewControllerWithCompletion:' not in login

# Every subclass receives the common switch handler; this specifically prevents
# the previous TweetsSettingsViewController unrecognized-selector regression.
page = (root / 'src/Settings/ModernSettingsPageViewController.m').read_text()
assert re.search(r'-\s*\(void\)\s*switchChanged:\s*\(UISwitch\s*\*\)', page)
tweets_header = (root / 'src/Settings/Pages/TweetsSettingsViewController.h').read_text()
assert ': ModernSettingsPageViewController' in tweets_header
cells = (root / 'src/Settings/ModernSettingsCells.m').read_text()
assert 'removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents' in cells
assert '[target respondsToSelector:action]' in cells
settings_sources = list((root / 'src/Settings').rglob('*.m'))
available_actions = set()
for source in settings_sources:
    text = source.read_text()
    for signature in re.findall(r'^[-+]\s*\([^)]*\)\s*([^;{]+)\{', text, re.M):
        parts = re.findall(r'(\w+)\s*:', signature)
        available_actions.add(''.join(p + ':' for p in parts) if parts else signature.strip().split()[0])
registry = (root / 'src/Core/BHTSettings.m').read_text()
navigation = (root / 'src/Settings/ModernSettingsViewController.m').read_text()
for action in re.findall(r'@"action":\s*@"([^"]+)"', registry + navigation):
    assert action in available_actions, f'Settings action has no implementation: {action}'
for key in ('general', 'appearance', 'grok', 'timelines', 'media_downloads', 'profiles', 'tweets', 'chat',
            'search', 'web', 'branding', 'presets', 'experimental', 'debug'):
    assert '@"' + key + '": @{' in registry, f'Missing v7 page: {key}'
for key in ('hide_grok_analyze', 'hide_grok_sidebar', 'hide_grok_create', 'disable_auto_translate'):
    assert key in registry and any(key in p.read_text() for p in (root / 'src/Hooks').glob('*.x'))
assert 'TAEStandardFontGroup' in (root / 'src/Core/BHTManager.m').read_text()
assert 'NFBHookExistingMessage' in (root / 'src/Hooks/HookHelpers.h').read_text() + (root / 'src/Core/RuntimeCompatibility.h').read_text()
assert '@interface DownloadInlineButton : NSObject' in (root / 'src/Download/DownloadInlineButton.h').read_text()
media_downloads = (root / 'src/Hooks/MediaDownloads.x').read_text()
assert 'objc_allocateClassPair(baseClass, "NFBVideoDownloadActionItem", 0)' in media_downloads
assert 'class_addMethod(itemClass, @selector(enabled)' in media_downloads
assert 'return !((BOOL (*)(id, SEL))implementation)(item, isDisabled)' in media_downloads
assert '![item isKindOfClass:baseClass] || [item isKindOfClass:itemClass]' in media_downloads
assert 'com.twitter.activity.DownloadVideo' in media_downloads
legacy_selector = '_t1_actionItemsForStatus:account:shareableEntity:entityURL:source:options:scribeComponent:doneBlock:'
media_selector = 't1_mediaActivityViewActionItemsForStatus:account:image:mediaInfo:shortTitles:sourceView:'
assert manifest()['UIViewController', '-', legacy_selector][1][-1] == '^@'
# Read the method encodings from the checked base's relative method records,
# not just the presence of similarly named selector strings.
for record, expected_selector, expected_encoding in (
    (0x140defc, legacy_selector, b'@80@0:8@16@24@32@40@48Q56@64N^@?72'),
    (0x140e04c, media_selector, b'@60@0:8@16@24@32@40B48@52'),
    (0x13990d8, 'dataViewController:tableViewHeightForItem:withOptions:atIndexPath:', b'd48@0:8@16@24@32@40'),
    (0x13990e4, 'dataViewController:tableViewCellForItem:withOptions:atIndexPath:', b'@48@0:8@16@24@32@40'),
    (0x13990f0, 'dataViewController:shouldHighlightItem:withOptions:atIndexPath:', b'B48@0:8@16@24@32@40'),
    (0x13990fc, 'dataViewController:didSelectItem:withOptions:atIndexPath:', b'v48@0:8@16@24@32@40'),
):
    selector_delta, encoding_delta = struct.unpack_from('<ii', binary, record)
    selector_address = struct.unpack_from('<I', binary, record + selector_delta)[0]
    encoding_address = record + 4 + encoding_delta
    assert binary[selector_address:binary.index(b'\0', selector_address)] == expected_selector.encode()
    assert binary[encoding_address:binary.index(b'\0', encoding_address)] == expected_encoding
assert b'_TtC14T1TwitterSwift31ImmersiveSettingsViewController\0' in binary
assert b'getCurrentCardView\0' in binary
assert 'NFBMediaObject(mediaInfo, @selector(mediaEntity))' in media_downloads
assert 'NFBMediaObject(controller, @selector(getCurrentCardView))' in media_downloads
assert 'NFBMediaObject(card, @selector(status))' in media_downloads
assert binary[0x144b540:0x144b550] == b'incoming_stroke\xef'
assert binary[0x144b530:0x144b540] == b'column_stroke\0\0\xed'
assert 'NFBImmersiveDownloadSections(sections,' in media_downloads
assert 'useDataViewAdapter:adapter forItemsOfClass:NFBImmersiveDownloadItem.class' in media_downloads
assert 'additionalSafeAreaInsets' not in media_downloads
assert 'preferredHeightForModalSheetViewController:' not in media_downloads
assert '+ (BOOL)enabled { return YES; }' in media_downloads
assert '- (BOOL)enabled { return [super isEnabled]; }' in media_downloads
launch = (root / 'src/Hooks/Launch.x').read_text()
assert launch.count('%hook') == 1 and launch.count('- (void)') == 3
assert '((UIView *)self).hidden = YES' in launch
assert 'if (completion) ((void (^)(void))completion)()' in launch
assert '%orig' not in launch.split('- (void)animateRevealWithCompletion:', 1)[1]
assert 'NFBLaunchMask.png' in launch and 'UIAccessibilityIsReduceMotionEnabled()' in launch
assert '![BHTSettings boolForKey:@"padlock"]' in launch, 'Do not snapshot private content behind the app lock'
composition = (root / 'src/Launch/NFBLaunchComposition.m').read_text()
assert 'masked.mask = _maskLayer' in composition
assert 'masked.backgroundColor = white' in composition and 'root.backgroundColor = blue' in composition
assert 'CAKeyframeAnimation' in composition and 'NFBLaunchProgress(t)' in composition
assert 'CAFrameRateRangeMake' in composition
assert all(token not in composition for token in ('CADisplayLink', 'NSTimer', 'animateWithDuration'))
session = (root / 'src/Launch/NFBClassicLaunchSession.m').read_text()
assert 'maximumFramesPerSecond' in session
assert session.count('snapshotViewAfterScreenUpdates:YES') == 1
assert '[_window addSubview:_cover]' in session
assert 'root.layer.mask =' not in session and 'root.transform =' not in session
assert 'UIApplicationWillResignActiveNotification' in session
assert 'UIAccessibilityReduceMotionStatusDidChangeNotification' in session
assert '_finishing = YES' in session and '[weakSelf finish]' in session
assert session.index('[_cover removeFromSuperview]') < session.index('[_completion finish]')
assert re.search(r'@"key": @"classic_launch_animation",\s*@"default": @YES', registry)
assert 'blue_launch_screen' not in registry and 'disable_launch_transition' not in registry
switches = (root / 'src/Hooks/FeatureSwitches.x').read_text()
assert re.search(r'if \(\[key isEqualToString:@"sensitive_tweet_warnings_enabled"\] \|\|\s*\[key isEqualToString:@"tweet_with_visibility_results_prefer_gql_media_interstitial_enabled"\]\) \{\s*return \[BHTSettings boolForKey:@"disable_sensitive_tweet_warnings"\] \? @NO : nil;', switches), 'Both carousel warning gates must follow the existing preference'
assert re.search(r'if \(\[key isEqualToString:@"ios_ui_multi_media_carousel_enabled"\]\) \{\s*return @\(!\[BHTSettings boolForKey:@"disable_media_carousel"\]\);', switches)
assert re.search(r'@"key": @"experimental_twenty_photos",\s*@"default": @NO', registry)
assert re.search(r'if \(\[key isEqualToString:@"app_launch_animated_launch_screen_enabled"\]\) \{\s*return @\(\[BHTSettings boolForKey:@"classic_launch_animation"\]\);', switches)
packager = (root / 'scripts/rebuild_1198.py').read_text()
assert 'build_launch_asset' in packager and 'classic-bird-mask-reveal-three-layers' in packager
assert switches.index('NFBSidebarPreferenceForFeature(key)') < switches.index('@"ai_trends_ios_enable_news_tab"')
assert 'return ![BHTSettings boolForKey:@"hide_money_sidebar"]' in switches
assert 'return NFBSidebarClaimPanels(panelIDs, hidden)' in switches
assert 'DashPanelIDQuery = saved' in switches and '@finally' in switches
assert re.search(r'isDashHistoryFeedBookmarksEnabled \{.*?@"show_bookmarks_sidebar".*?0x8a6d60, 0x9429c211\)\) return NO;\s*return %orig;', switches, re.S)
assert re.search(r'if \(!\[BHTSettings boolForKey:@"show_bookmarks_sidebar"\]\) \{\s*claim\(@6\);', switches)
ads = (root / 'src/Hooks/Ads.x').read_text()
assert '%hook T1ImmersiveViewControllerV2' in ads
assert 'class_getInstanceVariable([viewController class], "timelineCoordinator")' in ads
assert 'class_getInstanceVariable(coordinatorClass, "isSSPAdEnabled")' in ads
assert 'class_getInstanceVariable(coordinatorClass, "items")' in ads
assert 'isUniquelyReferenced(buffer)' in ads and 'ImmersiveCardIsPromoted' in ads
for pinned_name in (b'ImmersiveTimelineCoordinator', b'ImmersiveGoogleNativeAdCardViewModel',
                    b'timelineCoordinator', b'statusItemViewModel', b'isSSPAdEnabled'):
    assert pinned_name in binary, f'Missing 11.98 immersive layout marker: {pinned_name!r}'
for key in ('hide_money_sidebar', 'hide_news_sidebar', 'hide_jobs_sidebar'):
    assert re.search(r'@"key": @"' + key + r'", @"default": @YES', registry)
for key in ('hide_premium_sidebar', 'hide_creator_studio_sidebar'):
    assert re.search(r'@"key": @"' + key + r'", @"default": @NO', registry)
assert re.search(r'@"key": @"show_bookmarks_sidebar", @"default": @YES', registry)
assert 'animateRevealWithCompletion' not in (root / 'src/Hooks/AppLifecycle.x').read_text()
assert '[BHTManager cleanCache]' not in (root / 'src/Hooks/AppLifecycle.x').read_text()
assert 'tfn_vectorImageNamed' not in (root / 'src/Hooks/Theme.x').read_text()

# .strings are UTF-8 by platform requirement. Verify the Simplified Chinese
# text remains GBK-representable, and validate every locale as an Apple plist.
bundle = root / 'layout/Library/Application Support/BHT/BHTwitter.bundle'
for source in bundle.rglob('*.strings'):
    subprocess.run(['plutil', '-lint', str(source)], check=True, stdout=subprocess.DEVNULL)
zh = (bundle / 'zh_CN.lproj/Localizable.strings').read_text('utf-8')
localized_keys = set(re.findall(r'^"([^"]+)"\s*=', zh, re.M))
for setting in re.findall(r'@\{([^{}]+)\}', registry, re.S):
    pref = re.search(r'@"key":\s*@"([^"]+)"', setting)
    if not pref:
        continue
    explicit = re.search(r'@"titleKey":\s*@"([^"]+)"', setting)
    title_key = explicit[1] if explicit else pref[1].upper() + '_TITLE'
    assert title_key in localized_keys, f'Untranslated setting: {title_key}'
''.join(c for c in zh if '\u3400' <= c <= '\u9fff' or '\u3000' <= c <= '\u303f').encode('gbk', errors='strict')
for title in ('使用网页登录', '搜索与发现', '时间线', '外观', '实验室', 'Grok'):
    assert title in zh
for source in (root / 'src/WebLogin').glob('*.m'):
    source.read_text('utf-8').encode('gbk', errors='strict')

# Execute the actual hook-installation guard against the macOS ObjC runtime.
with tempfile.TemporaryDirectory(prefix='nfb-runtime-test-') as temp:
    executable = str(Path(temp) / 'guard-test')
    subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-framework', 'Foundation',
                    '-I' + str(root / 'tests/stubs'), '-I' + str(root / 'src'),
                    str(root / 'src/Core/RuntimeCompatibility.m'),
                    str(root / 'tests/runtime_compatibility.m'), '-o', executable], check=True)
    subprocess.run([executable], check=True)
    sidebar_executable = str(Path(temp) / 'sidebar-test')
    subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-framework', 'Foundation',
                    '-I' + str(root / 'src'), str(root / 'src/Core/NFBSidebarPolicy.m'),
                    str(root / 'tests/sidebar_policy.m'), '-o', sidebar_executable], check=True)
    subprocess.run([sidebar_executable], check=True)
    menu_executable = str(Path(temp) / 'immersive-menu-test')
    subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-framework', 'Foundation',
                    '-I' + str(root / 'src'), str(root / 'src/Download/NFBImmersiveDownloadMenu.m'),
                    str(root / 'tests/immersive_download_menu.m'), '-o', menu_executable], check=True)
    subprocess.run([menu_executable], check=True)
    capacity_executable = str(Path(temp) / 'photo-capacity-test')
    subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-framework', 'Foundation',
                    '-I' + str(root / 'src'), str(root / 'src/Core/NFBPhotoCapacity.m'),
                    str(root / 'tests/photo_capacity.m'), '-o', capacity_executable], check=True)
    subprocess.run([capacity_executable], check=True)
    zoom_executable = str(Path(temp) / 'photo-zoom-test')
    subprocess.run(['xcrun', 'clang', '-Wall', '-Wextra', '-Werror',
                    '-I' + str(root / 'src'), str(root / 'tests/photo_zoom.c'),
                    '-o', zoom_executable], check=True)
    subprocess.run([zoom_executable], check=True)
    glass_executable = str(Path(temp) / 'glass-tab-test')
    subprocess.run(['xcrun', 'clang', '-Wall', '-Wextra', '-Werror', '-framework', 'CoreGraphics',
                    '-I' + str(root / 'src'), str(root / 'tests/glass_tab_bar.c'),
                    '-o', glass_executable], check=True)
    subprocess.run([glass_executable], check=True)
    mask = build_launch_asset(root / 'packages/classic-resource-pack.zip', Path(temp),
                              ipa_branding._ensure_resvg(Path(temp)))
    launch_executable = str(Path(temp) / 'launch-test')
    subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-framework', 'Foundation',
                    '-framework', 'QuartzCore', '-framework', 'CoreGraphics', '-framework', 'ImageIO',
                    '-I' + str(root / 'src'), str(root / 'src/Launch/NFBLaunchComposition.m'),
                    str(root / 'tests/launch_composition.m'),
                    '-o', launch_executable], check=True)
    subprocess.run([launch_executable, str(mask)], check=True)
print('PASS: 11.98 base, inherited switch actions, all v7 pages, launch and scoped login regression checks')
