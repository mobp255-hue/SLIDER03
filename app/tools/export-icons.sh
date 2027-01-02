#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
src=assets/branding/slider_icon.png
export_icon() {
  magick "$src" -resize "${1}x${1}" -background black -gravity center -extent "${2}x${2}" -alpha off -strip -depth 8 "PNG24:$3"
}
res=android/app/src/main/res
for spec in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  dpi=${spec%:*}
  size=${spec#*:}
  export_icon "$((size*90/100))" "$size" "$res/mipmap-$dpi/ic_launcher.png"
  mkdir -p "$res/drawable-$dpi"
  export_icon "$((size*140/100))" "$((size*9/4))" "$res/drawable-$dpi/slide_foreground.png"
  magick "$src" -colorspace Gray -threshold 44% -transparent black -resize "$((size/2))x$((size/2))" -strip "$res/drawable-$dpi/ic_stat_slide.png"
done
for file in ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App*.png; do
  point=${file#*Icon-App-}; point=${point%%x*}
  scale=${file#*@}; scale=${scale%x.png}
  size=$(awk -v p="$point" -v s="$scale" 'BEGIN {print int(p*s)}')
  export_icon "$size" "$size" "$file"
done
for size in 192 512; do
  export_icon "$size" "$size" "web/icons/Icon-$size.png"
  export_icon "$((size*78/100))" "$size" "web/icons/Icon-maskable-$size.png"
done
export_icon 48 48 web/favicon.png
export_icon 128 128 ../admin-web/public/slide-icon.png
