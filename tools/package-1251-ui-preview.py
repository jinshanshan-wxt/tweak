#!/usr/bin/env python3
"""Replace the UI tweak in the pinned upstream IPA and verify unchanged entries."""
import hashlib
import json
import plistlib
import shutil
import sys
from copy import copy
from pathlib import Path
from zipfile import ZipFile


APP = "Payload/Twitter.app/"
DYLIB = APP + "Frameworks/BHTwitter.dylib"
BASE_SHA256 = "62e11e45f36f99d37315cfe9a15e8f9d239997d87ed5935e36d606e41932a612"
LOCATIONS = ("en", "zh_CN", "zh-Hant")


def file_hash(file):
    with open(file, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def zip_hash(archive, path):
    with archive.open(path) as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def build(base, tweak, bundle, output, commit):
    require(file_hash(base) == BASE_SHA256, "Input is not the pinned upstream 12.51 package.")
    require(not output.exists(), "Output already exists; use a new filename.")
    binary = tweak.read_bytes()
    for marker in (b"no_tab_bar_hiding", b"appliedCollapse", b"split_profile_media_tabs", commit[:7].encode()):
        require(marker in binary, f"Unexpected UI tweak: missing {marker!r}")

    files = {DYLIB: binary}
    for lang in LOCATIONS:
        relative = f"{lang}.lproj/Localizable.strings"
        localized = (bundle / relative).read_bytes()
        for marker in (b"NO_TAB_BAR_HIDING_TITLE", b"SPLIT_PROFILE_MEDIA_TABS_TITLE"):
            require(marker in localized, f"Missing {lang} localization: {marker!r}")
        files[APP + "BHTwitter.bundle/" + relative] = localized

    with ZipFile(base) as source, ZipFile(output, "x") as target:
        names = source.namelist()
        require(len(names) == len(set(names)), "Duplicate paths in the base IPA.")
        require(set(files).issubset(names), "Base IPA is missing a replacement target.")
        for entry in source.infolist():
            if entry.filename in files:
                target.writestr(copy(entry), files[entry.filename])
            else:
                with source.open(entry) as original, target.open(copy(entry), "w") as dest:
                    shutil.copyfileobj(original, dest, 1024 * 1024)

    changed = []
    protected = {}
    protected_paths = {
        APP + "Info.plist",
        APP + "Twitter",
        APP + "Frameworks/zxPluginsInject.dylib",
        APP + "Frameworks/XChatSDK.framework/XChatSDK",
        APP + "Frameworks/XChatLibraries.framework/XChatLibraries",
        APP + "Frameworks/XServiceLibraries.framework/XServiceLibraries",
    }
    with ZipFile(base) as source, ZipFile(output) as target:
        require(source.namelist() == target.namelist(), "Archive entry list changed.")
        require(protected_paths.issubset(target.namelist()), "Missing a base component.")
        for name in source.namelist():
            a, b = zip_hash(source, name), zip_hash(target, name)
            if a != b:
                changed.append(name)
            if name in protected_paths:
                protected[name] = b
        require(set(changed) == set(files), f"Unexpected changes: {changed!r}")
        info = plistlib.loads(target.read(APP + "Info.plist"))
        require((info["CFBundleShortVersionString"], info["CFBundleVersion"]) == ("12.51", "29"),
                "Unexpected app version.")
        return {
            "asset": output.name,
            "sha256": file_hash(output),
            "base_sha256": BASE_SHA256,
            "source_commit": commit,
            "version": info["CFBundleShortVersionString"],
            "build": info["CFBundleVersion"],
            "bundle_id": info["CFBundleIdentifier"],
            "changed_entries": changed,
            "unchanged_entries": len(source.namelist()) - len(changed),
            "unchanged_base_components_sha256": protected,
            "requires_resigning": True,
            "device_tested": False,
        }


if __name__ == "__main__":
    if len(sys.argv) != 6:
        raise SystemExit("usage: package-1251-ui-preview.py BASE DYLIB RESOURCE_BUNDLE OUTPUT COMMIT")
    print(json.dumps(build(*map(Path, sys.argv[1:5]), sys.argv[5]), indent=2))
