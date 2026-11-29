#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
output="${1:-$root/macos/build}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"

stage="$(mktemp -d "$output/.blue-star.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Blue Star Pet.app"
contents="$app/Contents"
resources="$contents/Resources"
mkdir -p "$contents/MacOS" "$resources" "$stage/BlueStar.iconset"

xcrun --sdk macosx clang -arch x86_64 -mmacosx-version-min=10.15.7 \
    -fobjc-arc -O2 -Wall -Wextra -Wunguarded-availability \
    -framework AppKit -framework Foundation -framework CoreGraphics -framework QuartzCore -framework ImageIO \
    -framework ApplicationServices -framework AVKit -framework AVFoundation \
    macos/*.m \
    -o "$contents/MacOS/BlueStar"

cp macos/Info.plist "$contents/"
plutil -lint "$contents/Info.plist"
cp NOTICE.txt macos/art/legs.png assets/galaxy-disc.png "$resources/"
cp assets/{absorb,ambient,appear,attract,blink,charge,chime,constellation,disappear,grandcall,grandchoir,grandstrike,resonance,roam,roamecho,roamundertow,roamveil}.wav "$resources/"
cp macos/README.md "$resources/"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" assets/blue-star.png --out "$stage/BlueStar.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" assets/blue-star.png --out "$stage/BlueStar.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil --convert icns --output "$resources/BlueStar.icns" "$stage/BlueStar.iconset"

xcrun lipo "$contents/MacOS/BlueStar" -verify_arch x86_64
codesign --force --sign - "$app"
codesign --verify --strict "$app"
archive="Blue-Star-Pet-macOS-Catalina-Intel.zip"
ditto -c -k --keepParent "$app" "$stage/$archive"
mv -f "$stage/$archive" "$output/$archive"
printf '%s\n' "$output/$archive"
