#!/usr/bin/env python3
"""Package the 12.53 UI tweak and keep the native conversation input footer."""
import hashlib
import json
import plistlib
import shutil
import struct
import sys
from copy import copy
from pathlib import Path
from zipfile import ZipFile


APP = "Payload/Twitter.app/"
TWEAK = APP + "Frameworks/BHTwitter.dylib"
BASE_SHA256 = "b42f7a585ea590832fa28b77b30c05646177eac1528db24f75938b282a8cd3b7"
FRAMEWORKS = APP + "Frameworks/"
# Each record verifies the preceding dispatch and the first instruction at the
# native fallback. Only the conditional branch itself is changed.
FOOTER_BRANCHES = {
    FRAMEWORKS + "XAppLibraries.framework/XAppLibraries": (
        # DMConversation: do not migrate the existing footer to QuickComposer.
        (0x69679C, (0x95FBAA2A, 0x36000980), 0x6968CC, 0xA9437BFD),
        # DMConversation: select the existing no-accessory configuration.
        (0x69B5D0, (0x95FB969D, 0x36000AE0), 0x69B72C, 0x4F00E400),
    ),
    FRAMEWORKS + "XChatLibraries.framework/XChatLibraries": (
        # GrokBotConversation.loadView: skip the QuickComposer host setup and
        # mount the same native footer controllers used by the classic branch.
        (0x23C6A18, (0xAA1303F4, 0x34000500), 0x23C6AB8, 0x9400079A),
    ),
}


def digest(file):
    return hashlib.file_digest(file, "sha256").hexdigest()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def use_native_footer(binary, branches):
    patched = bytearray(binary)
    for branch, signature, destination, first_word in branches:
        require(branch % 4 == destination % 4 == 0 and 4 <= branch <= len(binary) - 4 and
                0 <= destination <= len(binary) - 4, "Invalid or truncated conversation footer code.")
        require(struct.unpack_from("<2I", binary, branch - 4) == signature and
                struct.unpack_from("<I", binary, destination)[0] == first_word,
                f"Unexpected conversation footer instructions at {branch:#x}.")
        opcode = signature[-1]
        if opcode & 0xFFF8001F == 0x36000000:  # tbz w0, #0
            width = 14
        elif opcode & 0xFF00001F == 0x34000000:  # cbz w0
            width = 19
        else:
            raise SystemExit(f"Unexpected conversation footer branch at {branch:#x}.")
        delta = (opcode >> 5) & ((1 << width) - 1)
        if delta & (1 << (width - 1)):
            delta -= 1 << width
        require(branch + 4 * delta == destination,
                f"Unexpected conversation footer destination at {branch:#x}.")
        struct.pack_into("<I", patched, branch, 0x14000000 | (delta & 0x03FFFFFF))
    return patched


def package(base, tweak, resources, output, commit):
    with base.open("rb") as file:
        require(digest(file) == BASE_SHA256, "Expected the original NeoFreeBird 7.5.0 / X 12.53 IPA.")

    binary = tweak.read_bytes()
    for marker in (commit[:7].encode(), b"BHTChineseLocalizationForLanguage",
                   b"appliedCollapse", b"NFBSetChatConversationVisible",
                   b"setLiquidGlassRedesignGateyySbFZ"):
        require(marker in binary, f"Missing 12.53 tweak marker: {marker!r}")

    replacements = {TWEAK: binary}
    for language in ("en", "zh_CN", "zh-Hant"):
        relative = f"{language}.lproj/Localizable.strings"
        replacements[APP + "BHTwitter.bundle/" + relative] = (resources / relative).read_bytes()

    with ZipFile(base) as source:
        names = source.namelist()
        require(len(names) == len(set(names)), "Duplicate paths in the original IPA.")
        require(set(FOOTER_BRANCHES).issubset(names), "Missing a native conversation framework.")
        for name, branches in FOOTER_BRANCHES.items():
            replacements[name] = use_native_footer(source.read(name), branches)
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
            "conversation_footer_branch_offsets": {
                name: [hex(branch[0]) for branch in branches]
                for name, branches in FOOTER_BRANCHES.items()
            },
            "unchanged_entries": len(names) - len(changed),
            "requires_resigning": True,
            "device_tested": False,
        }


if __name__ == "__main__":
    if len(sys.argv) != 6:
        raise SystemExit("usage: package-1253-ui-preview.py BASE DYLIB RESOURCE_BUNDLE OUTPUT COMMIT")
    print(json.dumps(package(*map(Path, sys.argv[1:5]), sys.argv[5]), indent=2))
