#!/usr/bin/env python3
"""Add missing Chinese settings strings to the pinned 12.51 IPA, without replacing code."""
import argparse
import hashlib
import json
import plistlib
import re
import shutil
from copy import copy
from pathlib import Path
from zipfile import ZipFile

APP = "Payload/Twitter.app/"
BASE_SHA256 = "62e11e45f36f99d37315cfe9a15e8f9d239997d87ed5935e36d606e41932a612"
ENTRY = re.compile(r'^"([A-Z0-9_]+)"\s*=\s*"((?:[^"\\]|\\.)*)";\s*$')
SETTINGS = (
    "SHOW_SCROLL_INDICATOR_DETAIL",
    "HIDE_SPACES_DETAIL",
    "RESTORE_REFRESH_SOUNDS_DETAIL",
    "HIDE_GROK_ANALYZE_DETAIL",
    "HIDE_GROK_SIDEBAR_DETAIL",
    "DISABLE_VIDEO_CAPTIONS_DETAIL",
    "FORCE_TWEET_FULL_FRAME_DETAIL",
    "DISABLE_IMMERSIVE_SCROLL_DETAIL",
    "DISABLE_SENSITIVE_TWEET_WARNINGS_DETAIL",
    "CUSTOM_REFRESH_PULL_SOUND_TITLE",
    "CUSTOM_REFRESH_POP_SOUND_TITLE",
    "CUSTOM_REFRESH_SOUND_FAILED_TITLE",
    "CUSTOM_REFRESH_SOUND_TOO_LONG",
)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def sha(file):
    with file.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def entries(text):
    pairs = [m.groups() for line in text.splitlines() if (m := ENTRY.fullmatch(line))]
    require(len(pairs) == len(dict(pairs)), "Duplicate localization keys.")
    return dict(pairs)


def augment(original, translations, check_gbk=False):
    existing = entries(original.decode("utf-8-sig"))
    translated = entries(translations)
    missing = [key for key in SETTINGS if key not in existing]
    require(all(translated.get(key, "").strip() for key in missing), "A settings translation is missing.")
    addition = "".join(f'"{key}" = "{translated[key]}";\n' for key in missing)
    if check_gbk:
        addition.encode("gbk", errors="strict")
    separator = b"" if original.endswith(b"\n") else b"\n"
    updated = original + separator + addition.encode("utf-8") if missing else original
    require(entries(updated.decode("utf-8-sig")) ==
            existing | {key: translated[key] for key in missing}, "Unexpected localization changes.")
    return updated, missing


def build(base, resources, output):
    require(sha(base) == BASE_SHA256, "Use the original NeoFreeBird 7.4.1 / X 12.51 IPA.")
    updated, additions = {}, {}
    with ZipFile(base) as source:
        names = source.namelist()
        require(len(names) == len(set(names)), "Duplicate paths in the original IPA.")
        info = plistlib.loads(source.read(APP + "Info.plist"))
        require((info["CFBundleShortVersionString"], info["CFBundleVersion"]) == ("12.51", "29"),
                "Unexpected IPA version.")
        for language in ("zh_CN", "zh-Hant"):
            relative = f"{language}.lproj/Localizable.strings"
            path = APP + "BHTwitter.bundle/" + relative
            before = source.read(path)
            after, additions[language] = augment(before, (resources / relative).read_text("utf-8-sig"),
                                                 check_gbk=language == "zh_CN")
            if before != after:
                updated[path] = after
        require(len(updated) == 2, "Expected two Chinese localization files to update.")
        with ZipFile(output, "x") as target:
            for info in source.infolist():
                if info.filename in updated:
                    target.writestr(copy(info), updated[info.filename])
                else:
                    with source.open(info) as before, target.open(copy(info), "w") as after:
                        shutil.copyfileobj(before, after, 1024 * 1024)
    changed = []
    with ZipFile(base) as source, ZipFile(output) as target:
        require(target.namelist() == names, "IPA paths changed.")
        for name in names:
            with source.open(name) as before, target.open(name) as after:
                if hashlib.file_digest(before, "sha256").digest() != hashlib.file_digest(after, "sha256").digest():
                    changed.append(name)
        require(set(changed) == set(updated), f"Unexpected archive changes: {changed!r}")
        for name in changed:
            require(target.read(name) == updated[name], f"Unexpected localization contents: {name}")
    return {"asset": output.name, "sha256": sha(output), "version": "12.51", "build": "29",
            "localization_keys_added": additions, "changed_entries": changed,
            "unchanged_entries": len(names) - len(changed), "device_tested": False,
            "requires_resigning": True}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument("resources", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    print(json.dumps(build(args.base, args.resources, args.output), indent=2))
