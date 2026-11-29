#!/bin/bash
set -euo pipefail

archive="${1:?Pass the path of the packaged Intel ZIP}"
scratch="$(mktemp -d)"
process=""
finish() {
    if [[ -n "$process" ]] && kill -0 "$process" 2>/dev/null; then
        kill "$process" 2>/dev/null || true
        wait "$process" 2>/dev/null || true
    fi
    rm -rf "$scratch"
}
trap finish EXIT

ditto -x -k "$archive" "$scratch"
app="$scratch/Blue Star Pet.app"
binary="$app/Contents/MacOS/BlueStar"
test -x "$binary"
xcrun lipo -verify_arch x86_64 "$binary"
codesign --verify --deep --strict --verbose=2 "$app"
test "$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$app/Contents/Info.plist")" = 10.15.7
sw_vers
uname -m
otool -L "$binary"
"$binary" >"$scratch/launch.log" 2>&1 &
process=$!
sleep 5
if ! kill -0 "$process" 2>/dev/null; then cat "$scratch/launch.log"; exit 1; fi
echo "Packaged desktop process is running (PID $process)."
kill "$process"
wait "$process" || true
process=""

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
checks="$scratch/DesktopChecks.app"
ditto "$app" "$checks"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.luminousquill.bluestarpet.checks.$$" "$checks/Contents/Info.plist"
sources=()
for file in macos/*.m; do
    if [[ "$file" != macos/main.m ]]; then sources+=("$file"); fi
done
xcrun clang -arch x86_64 -mmacosx-version-min=10.15 -fobjc-arc -Imacos \
    -framework AppKit -framework Foundation -framework ApplicationServices -framework CoreGraphics \
    -framework QuartzCore -framework ImageIO -framework AVKit -framework AVFoundation \
    "${sources[@]}" macos/tests/*.m -o "$checks/Contents/MacOS/BlueStar"
codesign --force --sign - "$checks"
mkdir -p "$scratch/fixtures"
"$checks/Contents/MacOS/BlueStar" "$scratch/fixtures"
if [[ -n "${RUNNER_TEMP:-}" ]]; then
    mkdir -p "$RUNNER_TEMP/pet-verification"
    cp "$scratch/fixtures"/layout-*.png "$RUNNER_TEMP/pet-verification/"
fi
