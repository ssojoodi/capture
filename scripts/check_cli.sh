#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
capture=.build/DerivedData/Build/Products/Debug/Capture.app/Contents/MacOS/Capture
tmp=$(mktemp -d)
export LLVM_PROFILE_FILE="$tmp/cli.profraw"
trap 'rm -rf "$tmp"' EXIT
cp -R Format/examples/styles.capture "$tmp/source.capture"
doc="$tmp/source.capture"
reject() {
    if "$capture" "$@" 2>"$tmp/error"; then echo "Unexpected success: $*"; exit 1; fi
    test -s "$tmp/error"
}
"$capture" validate "$doc"
"$capture" render Format/examples/steps.capture -o "$tmp/steps.png"
"$capture" render "$doc" -o "$tmp/test.png"
reject render "$doc" -o "$tmp/test.png"
reject render "$doc" -o "$doc/source.png" --force
reject render "$doc" -o "$tmp/test.jpg"
reject render "$doc"
reject --unknown
"$capture" render "$doc" -o "$tmp/copy.png"
cmp "$tmp/test.png" "$tmp/copy.png"
"$capture" render "$doc" -o "$tmp/test.png" --force
if [[ -f artifacts/verification/native-styles.png ]]; then
    cmp "$tmp/test.png" artifacts/verification/native-styles.png
fi
cp Format/invalid/future.json "$doc/document.json"
reject validate "$doc"
grep -q 'Unsupported Capture version' "$tmp/error"
reject render "$doc" -o "$tmp/fail.png"
test ! -e "$tmp/fail.png"
echo 'PASS: headless validation, reproducible PNG, errors and overwrite protection'
