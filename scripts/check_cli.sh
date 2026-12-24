#!/bin/bash
# Run this separately inside the agent sandbox, without GUI access or elevation.
# App-hosted tests alone cannot detect accidental Launch Services registration.
set -euo pipefail
cd "$(dirname "$0")/.."
capture=.build/DerivedData/Build/Products/Debug/Capture.app/Contents/MacOS/Capture
tmp=$(mktemp -d)
export LLVM_PROFILE_FILE="$tmp/cli.profraw"
trap 'rm -rf "$tmp"' EXIT
cp -R Format/examples/styles.capture "$tmp/source.capture"
doc="$tmp/source.capture"
reject() {
    local status=0
    "$capture" "$@" 2>"$tmp/error" || status=$?
    if [[ $status != 1 && $status != 2 ]]; then
        echo "Expected an ordinary CLI error, got $status for $*" >&2
        exit 1
    fi
    test -s "$tmp/error"
}
"$capture" validate "$doc"
pair="$tmp/review.capture"
"$capture" compare "$doc" Format/examples/steps.capture -o "$pair"
"$capture" validate "$pair"
"$capture" render "$pair" -o "$tmp/review.png"
if [[ -f artifacts/verification/native-comparison.png ]]; then
    cmp "$tmp/review.png" artifacts/verification/native-comparison.png
fi
reject compare "$doc" "$doc" -o "$pair"
reject compare "$doc" "$tmp/missing.png" -o "$tmp/other.capture"
reject compare "$doc" "$doc" -o "$tmp/bad.png"
# Run each fixture in a fresh process, including the cold text layout path.
for name in styles arrow steps; do
    "$capture" render "Format/examples/$name.capture" -o "$tmp/$name.png"
    test -s "$tmp/$name.png"
done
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
# Native checks save a styled document after applying local overrides.
# Render it in another repository with conflicting defaults.
for sample in artifacts/verification/repository-styles/*; do
    [[ -d "$sample/portable.capture" ]] || continue
    mkdir "$tmp/moved"
    cp -R "$sample/portable.capture" "$tmp/moved/"
    echo '{"version":1,"step":{"color":"#000000","diameter":80}}' > "$tmp/moved/.capture-style.json"
    "$capture" render "$tmp/moved/portable.capture" -o "$tmp/moved/result.png"
    cmp "$tmp/moved/result.png" "$sample/native.png"
    rm -rf "$tmp/moved"
done
cp Format/invalid/future.json "$doc/document.json"
reject validate "$doc"
grep -q 'Unsupported Capture version' "$tmp/error"
reject render "$doc" -o "$tmp/fail.png"
test ! -e "$tmp/fail.png"
echo 'PASS: headless validation, reproducible PNG, errors and overwrite protection'
