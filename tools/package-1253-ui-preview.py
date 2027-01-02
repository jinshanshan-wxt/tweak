#!/usr/bin/env python3
"""Replace the 12.53 UI tweak and localization without altering native chat frameworks."""
import hashlib
import json
import plistlib
import shutil
import sys
from copy import copy
from pathlib import Path
from zipfile import ZipFile


APP = "Payload/Twitter.app/"
TWEAK = APP + "Frameworks/BHTwitter.dylib"
BASE_SHA256 = "b42f7a585ea590832fa28b77b30c05646177eac1528db24f75938b282a8cd3b7"


def digest(file):
    return hashlib.file_digest(file, "sha256").hexdigest()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def package(base, tweak, resources, output, commit):
    with base.open("rb") as file:
        require(digest(file) == BASE_SHA256, "Expected the original NeoFreeBird 7.5.0 / X 12.53 IPA.")

    binary = tweak.read_bytes()
    for marker in (commit[:7].encode(), b"BHTChineseLocalizationForLanguage",
                   b"appliedCollapse", b"NFBSetChatConversationVisible"):
        require(marker in binary, f"Missing 12.53 tweak marker: {marker!r}")

    replacements = {TWEAK: binary}
    for language in ("en", "zh_CN", "zh-Hant"):
        relative = f"{language}.lproj/Localizable.strings"
        replacements[APP + "BHTwitter.bundle/" + relative] = (resources / relative).read_bytes()

    with ZipFile(base) as source:
        names = source.namelist()
        require(len(names) == len(set(names)), "Duplicate paths in the original IPA.")
        require(set(replacements).issubset(names), "Original IPA is missing replacement entries.")
        info = plistlib.loads(source.read(APP + "Info.plist"))
        require((info["CFBundleShortVersionString"], info["CFBundleVersion"]) == ("12.53", "29"),
                "Unexpected version in the original IPA.")
        with ZipFile(output, "x") as target:
            for entry in source.infolist():
                if entry.filename in replacements:
                    target.writestr(copy(entry), replacements[entry.filename])
                else:
                    with source.open(entry) as original, target.open(copy(entry), "w") as dest:
                        shutil.copyfileobj(original, dest, 1024 * 1024)

    changed = []
    with ZipFile(base) as source, ZipFile(output) as target:
        require(source.namelist() == target.namelist(), "Archive entry list changed.")
        for name in source.namelist():
            with source.open(name) as before, target.open(name) as after:
                if digest(before) != digest(after):
                    changed.append(name)
        require(set(changed) == set(replacements), f"Unexpected changes: {changed!r}")
    with output.open("rb") as file:
        return {
            "asset": output.name,
            "sha256": digest(file),
            "base_sha256": BASE_SHA256,
            "base_tweak_commit": "24b0767",
            "source_commit": commit,
            "version": "12.53",
            "build": "29",
            "changed_entries": changed,
            "unchanged_entries": len(names) - len(changed),
            "requires_resigning": True,
            "device_tested": False,
        }


if __name__ == "__main__":
    if len(sys.argv) != 6:
        raise SystemExit("usage: package-1253-ui-preview.py BASE DYLIB RESOURCE_BUNDLE OUTPUT COMMIT")
    print(json.dumps(package(*map(Path, sys.argv[1:5]), sys.argv[5]), indent=2))
