#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if [[ "$(uname -s)" != Darwin ]] || ! command -v xcrun >/dev/null 2>&1; then
    echo "Error: these tests require macOS and Apple command-line tools (xcrun)." >&2
    exit 1
fi

strings_failed=0
while IFS= read -r -d '' strings_file; do
    if ! plutil -lint -s -- "$strings_file"; then
        strings_failed=1
    fi
done < <(find layout -type f -name '*.strings' -print0)

if [[ "$strings_failed" -ne 0 ]]; then
    echo "Error: localization syntax checks failed." >&2
    exit 1
fi
echo "All localization syntax checks passed."

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nfb-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT

xcrun --sdk macosx clang -fobjc-arc -fblocks -Isrc \
    -framework Foundation \
    tests/TerminologyTests.m src/Core/BHTTerminology.m \
    -o "$TEST_DIR/TerminologyTests"

"$TEST_DIR/TerminologyTests"

xcrun --sdk macosx clang -Isrc -framework CoreGraphics \
    tests/TimelineLayoutTests.c -o "$TEST_DIR/TimelineLayoutTests"
"$TEST_DIR/TimelineLayoutTests"

xcrun --sdk macosx clang -fobjc-arc -fblocks -Isrc -framework Foundation \
    tests/ConversationOrderTests.m src/Hooks/ReplySorting/ConversationOrder.m \
    -o "$TEST_DIR/ConversationOrderTests"
"$TEST_DIR/ConversationOrderTests"

xcrun --sdk macosx clang -fobjc-arc -Isrc -framework Foundation \
    tests/ProfileMediaGroupsTests.m src/Hooks/Profile/ProfileMediaGroups.m \
    -o "$TEST_DIR/ProfileMediaGroupsTests"
"$TEST_DIR/ProfileMediaGroupsTests"

xcrun --sdk macosx clang -Isrc tests/GlassChromePolicyTests.c -o "$TEST_DIR/GlassChromePolicyTests"
"$TEST_DIR/GlassChromePolicyTests"

xcrun --sdk macosx clang -fobjc-arc -Isrc -framework Foundation \
    tests/ChineseLocaleTests.m src/Core/BHTLocale.m -o "$TEST_DIR/ChineseLocaleTests"
"$TEST_DIR/ChineseLocaleTests"

python3 - <<'PY'
from check_localization import BUNDLE, parse
master = parse(BUNDLE / "en.lproj/Localizable.strings")
for locale in ("zh_CN", "zh-Hant"):
    translated = parse(BUNDLE / f"{locale}.lproj/Localizable.strings")
    missing = [key for key in master if not translated.get(key, "").strip()]
    if missing:
        raise SystemExit(f"{locale}: missing translations: {', '.join(missing)}")
PY
