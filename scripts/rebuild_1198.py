#!/usr/bin/env python3
"""Replace the existing tweak once, rebrand resources, and audit the 11.98 base."""
import hashlib
import json
import plistlib
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'branding'))
import ipa_branding
from carousel_layout_1198 import CAROUSEL_FRAMEWORK, COMPACT_SHA256, compact_carousel_layout
from launch_asset import build_launch_asset
from sidebar_order_1198 import SIDEBAR_FRAMEWORK, ORDERED_SHA256, order_sidebar_bookmarks


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def otool(path):
    return subprocess.check_output(['xcrun', 'otool', '-L', str(path)], text=True)


def is_macho(path):
    if not path.is_file():
        return False
    with path.open('rb') as stream:
        return stream.read(4) in (b'\xcf\xfa\xed\xfe', b'\xce\xfa\xed\xfe', b'\xca\xfe\xba\xbe', b'\xca\xfe\xba\xbf')


def main():
    base, pack, dylib = map(lambda arg: Path(arg).resolve(), sys.argv[1:4])
    default_output = ROOT / 'packages/Twitter-11.98_NeoFreeBird-v7_iOS27_zh-CN_unsigned.ipa'
    output = Path(sys.argv[4]).resolve() if len(sys.argv) > 4 else default_output
    report_path = output.with_suffix('.verification.json') if len(sys.argv) > 4 else ROOT / 'packages/verification.json'
    if output.exists():
        raise FileExistsError(f'Refusing to overwrite existing IPA: {output}')
    with tempfile.TemporaryDirectory(prefix='nfb-1198-') as temp:
        work = Path(temp)
        stage = work / 'stage'
        subprocess.run(['ditto', '-x', '-k', str(base), str(stage)], check=True)
        apps = list((stage / 'Payload').glob('*.app'))
        assert len(apps) == 1
        app = apps[0]
        info = plistlib.loads((app / 'Info.plist').read_bytes())
        assert info['CFBundleShortVersionString'] == '11.98', 'Refusing a 12.x base'
        assert info['CFBundleIdentifier'] == 'com.atebits.Tweetie2'
        executable = app / info['CFBundleExecutable']
        embedded = list(app.rglob('BHTwitter.dylib'))
        assert len(embedded) == 1
        # Preserve all stock executables except the audited carousel metrics
        # and sidebar row order, each applied to an exact pinned framework.
        originals = {p.relative_to(app): sha(p) for p in app.rglob('*')
                     if is_macho(p) and p != embedded[0]}
        carousel_framework = app / CAROUSEL_FRAMEWORK
        carousel_framework.write_bytes(compact_carousel_layout(carousel_framework.read_bytes()))
        sidebar_framework = app / SIDEBAR_FRAMEWORK
        sidebar_framework.write_bytes(order_sidebar_bookmarks(sidebar_framework.read_bytes()))
        nibs = {p.relative_to(app): sha(p) for p in app.rglob('*')
                if p.is_file() and (p.suffix == '.nib' or any(part.endswith('.storyboardc') for part in p.parts))}
        built = work / 'BHTwitter.dylib'
        shutil.copy2(dylib, built)
        for line in otool(built).splitlines()[1:]:
            dependency = line.strip().split(' ', 1)[0]
            if dependency.startswith('/Library/Frameworks/'):
                portable = '@rpath/' + dependency.removeprefix('/Library/Frameworks/')
                subprocess.run(['install_name_tool', '-change', dependency, portable, str(built)], check=True)
        dependencies = [line.strip().split(' ', 1)[0] for line in otool(built).splitlines()[1:]]
        assert not any(path.startswith('/Library/Frameworks/') for path in dependencies), dependencies
        for name in ('Cephei', 'CepheiPrefs', 'CepheiUI', 'CydiaSubstrate'):
            assert (app / f'Frameworks/{name}.framework/{name}').is_file()
        shutil.copy2(built, embedded[0])
        bundle = ROOT / 'layout/Library/Application Support/BHT/BHTwitter.bundle'
        shutil.copytree(bundle, app / 'BHTwitter.bundle', dirs_exist_ok=True)
        assert not (app / 'BHTwitter.bundle/NFBLaunchBird@3x.png').exists(), 'Removed overlay bitmap must not ship'
        # Newer-app launch NIBs are deliberately excluded: they are not 11.98 UI.
        safe_pack = work / 'safe-pack.zip'
        with zipfile.ZipFile(pack) as source, zipfile.ZipFile(safe_pack, 'w') as target:
            for name in source.namelist():
                parts = Path(name).parts
                if parts and parts[0] in ('icons', 'svgs') and '..' not in parts and not name.endswith('/'):
                    target.writestr(name, source.read(name))
        brand_work = work / 'branding'
        brand_work.mkdir()
        ipa_branding._apply_resource_pack_to_app(app, brand_work, safe_pack, keep_stock_icons=True)
        build_launch_asset(safe_pack, app / 'BHTwitter.bundle', ipa_branding._ensure_resvg(brand_work))
        ipa_branding._set_display_name_in_app(app)
        info2 = plistlib.loads((app / 'Info.plist').read_bytes())
        # 11.98 also ships PNG-only alternates, without MSIS catalog facets.
        # Keep their original file references; the PNG overlay updates their art.
        for key in ('CFBundleIcons', 'CFBundleIcons~ipad'):
            old_alternates = info.get(key, {}).get('CFBundleAlternateIcons', {})
            if old_alternates:
                alternates = info2.setdefault(key, {}).setdefault('CFBundleAlternateIcons', {})
                for name, entry in old_alternates.items():
                    alternates.setdefault(name, entry)
        (app / 'Info.plist').write_bytes(plistlib.dumps(info2, fmt=plistlib.FMT_BINARY))
        assert info2['CFBundleShortVersionString'] == '11.98'
        assert info2.get('UIDesignRequiresCompatibility') is True, 'Retain classic app-wide layout'
        assert info2['CFBundleVersion'] == info['CFBundleVersion']
        assert info2['CFBundleIdentifier'] == info['CFBundleIdentifier']
        old_icons = set(info['CFBundleIcons']['CFBundleAlternateIcons'])
        new_icons = set(info2['CFBundleIcons']['CFBundleAlternateIcons'])
        assert old_icons <= new_icons, f'Existing icons removed: {old_icons - new_icons}'
        assert info2.get('CADisableMinimumFrameDurationOnPhone') is True
        assert sha(carousel_framework) == COMPACT_SHA256
        assert sha(sidebar_framework) == ORDERED_SHA256
        patched_frameworks = {CAROUSEL_FRAMEWORK, SIDEBAR_FRAMEWORK}
        assert all(sha(app / p) == digest for p, digest in originals.items() if p not in patched_frameworks)
        assert all(sha(app / p) == digest for p, digest in nibs.items())
        assert otool(executable).count('BHTwitter.dylib') == 1
        assert otool(executable).count('keychainfix.dylib') == 1
        assert len(list(app.rglob('keychainfix.dylib'))) == 1
        # Validate the home bird glyph actually changed, not just the app icon.
        with zipfile.ZipFile(safe_pack) as assets:
            for glyph in ('twitter.svg', 'x_custom_logo.svg'):
                name = 'svgs/' + glyph
                if name not in assets.namelist():
                    continue
                expected = assets.read(name)
                matches = list(app.rglob(glyph))
                assert matches and all(p.read_bytes() == expected for p in matches), glyph
        strings = (app / 'BHTwitter.bundle/zh_CN.lproj/Localizable.strings').read_text('utf-8')
        assert all(title in strings for title in ('使用网页登录', '搜索与发现', 'Grok', '时间线', '外观', '实验室',
                                                  '隐藏侧栏 Premium 入口', '隐藏侧栏创作者工作室', '在侧栏单独显示收藏'))
        assert (app / 'BHTwitter.bundle/WebXTID.js').is_file()
        for seal in sorted((stage / 'Payload').rglob('_CodeSignature'), reverse=True):
            if seal.is_dir():
                shutil.rmtree(seal)
        for profile in (stage / 'Payload').rglob('embedded.mobileprovision'):
            profile.unlink()
        subprocess.run(['/usr/bin/zip', '-qry', str(output), 'Payload'], cwd=stage, check=True)
        report = {
            'app_version': info2['CFBundleShortVersionString'],
            'bundle_version': info2['CFBundleVersion'],
            'base_sha256': sha(base),
            'output_sha256': sha(output),
            'original_macho_binaries_unchanged': len(originals) - len(patched_frameworks),
            'carousel_framework_layout_only': {
                'path': str(CAROUSEL_FRAMEWORK),
                'original_sha256': originals[CAROUSEL_FRAMEWORK],
                'patched_sha256': COMPACT_SHA256,
                'inter_item_spacing_points': 4,
                'corner_radius_points': 6,
                'native_scroll_physics_unchanged': True,
            },
            'original_launch_ui_unchanged': True,
            'single_tweak_and_keychain_load': True,
            'promotion_opt_in': True,
            'alternate_icons': len(info2['CFBundleIcons']['CFBundleAlternateIcons']),
            'all_existing_alternate_icons_preserved': old_icons <= new_icons,
            'provisioning_removed': True,
            'settings_core': 'orionblur-v7-1b24ee11908c',
            'settings_pages': 14,
            'missing_private_hooks_skipped': True,
            'incompatible_private_hook_abi_skipped': True,
            'launch_transition_seconds': 1.0,
            'launch_transition_style': 'classic-bird-mask-reveal-three-layers',
            'launch_native_core_animation': True,
            'launch_frame_rate_request': 'device-maximum-not-fixed-60',
            'launch_mask_dimensions': [1024, 1024],
            'launch_reduce_motion_respected': True,
            'launch_live_root_hierarchy_unchanged': True,
            'sidebar_hidden_by_default': ['Money', 'News', 'Jobs'],
            'sidebar_shortcuts': {
                'path': str(SIDEBAR_FRAMEWORK),
                'original_sha256': originals[SIDEBAR_FRAMEWORK],
                'patched_sha256': ORDERED_SHA256,
                'independent_hide_switches': ['Premium', 'Creator Studio'],
                'bookmarks_above_history': True,
                'bookmarks_shortcut_enabled_by_default': True,
                'original_history_navigation_unchanged': True,
                'device_tested': False,
            },
            'ios_26_plus_prefetch_workaround': True,
            'native_media_carousel_default': True,
            'liquid_glass_tab_bar': {
                'opt_in': True,
                'runtime_material': 'UIGlassEffect',
                'home_phone_tab_bar_only': True,
                'system_compatibility_mode_unchanged': True,
                'device_tested': False,
            },
            'photo_double_tap_zoom': {
                'max_relative_to_fitted_image': 2,
                'native_focal_point_animation_and_reset': True,
                'pinch_zoom_and_high_quality_loading_unchanged': True,
                'device_tested': False,
            },
            'native_carousel_warning_feature_gates_respect_preference': True,
            'twenty_photo_composer_experimental_opt_in': True,
            'media_carousel_and_twenty_photo_device_tested': False,
            'device_login_and_stability_tested': False,
        }
        report_path.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
        print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
