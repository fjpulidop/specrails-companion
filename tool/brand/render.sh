#!/usr/bin/env bash
# Renders the Specrails brand mark into the raster sources used by the app.
# Masters live in this folder (icon-tile.svg, icon-small.svg, mark.svg); the other
# SVGs are platform derivations of them. Requires rsvg-convert (librsvg), python3 with Pillow and sips (macOS).
#
#   tool/brand/render.sh     (renders, then runs flutter_launcher_icons)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
out="$root/assets/icon"
mkdir -p "$out"
r() { rsvg-convert "$@"; }

# Launcher icon sources (consumed by flutter_launcher_icons, see pubspec.yaml).
r -w 1024 -h 1024 "$here/icon-full.svg"            -o "$out/app_icon_full.png"        # iOS + web (full bleed, OS masks it)
r -w 1024 -h 1024 "$here/icon-macos.svg"           -o "$out/app_icon_macos.png"       # macOS (rounded tile on the 1024 grid)
r -w 1024 -h 1024 "$here/icon-tile.svg"            -o "$out/app_icon_rounded.png"     # Android legacy (pre-API 26), README
r -w 1024 -h 1024 "$here/adaptive-foreground.svg"  -o "$out/adaptive_foreground.png"
r -w 1024 -h 1024 "$here/adaptive-monochrome.svg"  -o "$out/adaptive_monochrome.png"

(cd "$root" && dart run flutter_launcher_icons)
# flutter_launcher_icons rewrites these two files with formatting-only changes; keep them stable.
git -C "$root" checkout -- macos/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json web/manifest.json 2>/dev/null || true

# Sizes of 32 px and below use the simplified mark (thicker pill, wider cut, no effects).
ios_set="$root/ios/Runner/Assets.xcassets/AppIcon.appiconset"
r -w 20 -h 20 "$here/icon-small-full.svg" -o "$ios_set/Icon-App-20x20@1x.png"
r -w 29 -h 29 "$here/icon-small-full.svg" -o "$ios_set/Icon-App-29x29@1x.png"
mac_set="$root/macos/Runner/Assets.xcassets/AppIcon.appiconset"
r -w 16 -h 16 "$here/icon-macos-small.svg" -o "$mac_set/app_icon_16.png"
r -w 32 -h 32 "$here/icon-macos-small.svg" -o "$mac_set/app_icon_32.png"
python3 - "$ios_set"/Icon-App-20x20@1x.png "$ios_set"/Icon-App-29x29@1x.png <<'PY'
import sys
from PIL import Image  # iOS icons must not carry an alpha channel
for p in sys.argv[1:]:
    Image.open(p).convert("RGB").save(p)
PY

# Web extras flutter_launcher_icons does not cover (its favicon is a 16 px downscale of the full icon).
r -w 64  -h 64  "$here/icon-small.svg" -o "$root/web/favicon.png"
r -w 180 -h 180 "$here/icon-full.svg"  -o "$root/web/apple-touch-icon.png"
cp "$root/web/apple-touch-icon.png" "$root/web/apple-touch-icon-precomposed.png"

# Launch screen mark: 193x84 pt (pill 140 pt wide) on iOS, the same in dp on Android.
ios="$root/ios/Runner/Assets.xcassets/LaunchImage.imageset"
r -w 193 -h 84  "$here/launch-mark.svg" -o "$ios/LaunchImage.png"
r -w 386 -h 168 "$here/launch-mark.svg" -o "$ios/LaunchImage@2x.png"
r -w 579 -h 252 "$here/launch-mark.svg" -o "$ios/LaunchImage@3x.png"
res="$root/android/app/src/main/res"
for d in mdpi:1 hdpi:1.5 xhdpi:2 xxhdpi:3 xxxhdpi:4; do
  name=${d%%:*}; f=${d##*:}
  w=$(python3 -c "print(round(193*$f))"); h=$(python3 -c "print(round(84*$f))")
  mkdir -p "$res/drawable-$name"
  r -w "$w" -h "$h" "$here/launch-mark.svg" -o "$res/drawable-$name/launch_mark.png"
done

# Play Store listing: 512 px full-bleed icon (Play applies its own mask) and the feature graphic.
r -w 512 -h 512 "$here/icon-full.svg" -o "$root/docs/play-store/app-icon-512.png"
# The feature graphic embeds the rounded tile as a 400 px PNG data URI; refresh it from icon-tile.svg.
r -w 400 -h 400 "$here/icon-tile.svg" | python3 -c '
import base64, re, sys
p = sys.argv[1]
uri = "data:image/png;base64," + base64.b64encode(sys.stdin.buffer.read()).decode()
s = open(p).read()
s, n = re.subn(r"href=\"data:image/png;base64,[^\"]*\"", lambda _: "href=\"" + uri + "\"", s)
assert n == 1, n
open(p, "w").write(s)
' "$root/docs/play-store/feature-graphic.svg"
r "$root/docs/play-store/feature-graphic.svg" -o "$root/docs/play-store/feature-graphic.png"
sips -s format jpeg -s formatOptions 90 "$root/docs/play-store/feature-graphic.png" --out "$root/docs/play-store/feature-graphic.jpg" >/dev/null
