#!/usr/bin/env python3
"""Verify the 12.55 preview against the user's unmodified IPA."""
import hashlib
import json
import plistlib
import subprocess
import sys
import tempfile
from pathlib import Path
from zipfile import ZipFile


ROOT = "Payload/Twitter.app/"
TWEAKS = (
    "BHTwitter.dylib",
    "libbhFLEX.dylib",
    "CallessKit.dylib",
)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def file_digest(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def require(ok, message):
    if not ok:
        raise SystemExit(f"Verification failed: {message}")


def verify(base_path, preview_path, commit):
    with ZipFile(base_path) as base, ZipFile(preview_path) as preview:
        require(preview.testzip() is None, "corrupt archive")
        entries = preview.namelist()
        require(len(entries) == len(set(entries)), "duplicate archive entries")
        require(all(name == "Payload/" or name.startswith(ROOT) for name in entries),
                "unexpected top-level archive contents")
        require(not any(part in {".", ".."} for name in entries for part in name.split("/")),
                "unsafe archive paths")
        require(not any(Path(n).name in {"embedded.mobileprovision", "cyan.entitlements"}
                        for n in entries), "unexpected signing sidecar")

        source_info = plistlib.loads(base.read(ROOT + "Info.plist"))
        info = plistlib.loads(preview.read(ROOT + "Info.plist"))
        for key in ("CFBundleShortVersionString", "CFBundleVersion", "CFBundleIdentifier",
                    "DTSDKName", "UIDesignRequiresCompatibility", "MinimumOSVersion"):
            require(source_info.get(key) == info.get(key), f"changed host metadata: {key}")
        require(info["CFBundleShortVersionString"] == "12.55", "not X 12.55")

        unchanged = {}
        for relative in (
            "Frameworks/T1Twitter.framework/T1Twitter",
            "Frameworks/XChatSDK.framework/XChatSDK",
            "Frameworks/XChatLibraries.framework/XChatLibraries",
        ):
            original = digest(base.read(ROOT + relative))
            require(original == digest(preview.read(ROOT + relative)), f"changed {relative}")
            unchanged[relative] = original
        splash = {n for n in base.namelist()
                  if n.startswith(ROOT + "LaunchScreen") and not n.endswith("/")}
        for name in splash:
            require(base.read(name) == preview.read(name), f"changed native launch resource: {name}")
        for lang in ("en", "zh_CN", "zh-Hant"):
            strings = preview.read(ROOT + f"BHTwitter.bundle/{lang}.lproj/Localizable.strings")
            require(b"SPLIT_PROFILE_MEDIA_TABS_TITLE" in strings, f"missing translation {lang}")
        require(ROOT + "PlugIns/OpenTwitterSafariExtension.appex/Info.plist" in entries,
                "missing upstream Safari extension")
        require(ROOT + "Frameworks/CydiaSubstrate.framework/CydiaSubstrate" in entries,
                "missing runtime hook dependency")
        require(not any(n.endswith("/zxPluginsInject.dylib") for n in entries),
                "unexpected keychain rewrite library")

        with tempfile.TemporaryDirectory() as temp:
            host = Path(temp, "Twitter")
            host.write_bytes(preview.read(ROOT + "Twitter"))
            layout = subprocess.check_output(["xcrun", "otool", "-l", host], text=True)
            require("cryptid 0" in layout and "cryptid 1" not in layout, "unexpected host build")
            for name in TWEAKS:
                relative = f"Frameworks/{name}"
                require(layout.count(f"@rpath/{name} ") == 1, f"wrong load count: {name}")
                dylib = Path(temp, name)
                binary = preview.read(ROOT + relative)
                dylib.write_bytes(binary)
                architectures = subprocess.check_output(["xcrun", "lipo", "-archs", dylib], text=True)
                require(architectures.strip() == "arm64", f"wrong architecture: {name}")
                dependencies = subprocess.check_output(["xcrun", "otool", "-L", dylib], text=True)
                require("\t/Library/Frameworks/CydiaSubstrate.framework" not in dependencies,
                        f"invalid Substrate path: {name}")
                if name == "BHTwitter.dylib":
                    for marker in (b"split_profile_media_tabs", b"ImmersiveViewerExploreMixerTimeline",
                                   b"liquid_glass", commit[:7].encode("ascii")):
                        require(marker in binary, f"missing tweak build marker: {marker!r}")

        return {
            "asset": Path(preview_path).name,
            "sha256": file_digest(preview_path),
            "base_sha256": file_digest(base_path),
            "tweak_source_commit": commit,
            "version": info["CFBundleShortVersionString"],
            "build": info["CFBundleVersion"],
            "bundle_id": info["CFBundleIdentifier"],
            "display_name": info.get("CFBundleDisplayName"),
            "host_sdk": info["DTSDKName"],
            "unsigned_for_user_sideloading": True,
            "unchanged_native_frameworks_sha256": unchanged,
            "unchanged_native_launch_files": sorted(splash),
            "verified_dylibs": list(TWEAKS),
            "device_tested": False,
        }


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit("usage: verify-1255-preview.py BASE_IPA PREVIEW_IPA TWEAK_SOURCE_COMMIT")
    print(json.dumps(verify(*sys.argv[1:]), indent=2))
