#!/bin/bash
# Build the macOS tray template icons from the mascot cutout.
# The coffee cup comes from assets/tray/coffee-cup.png (Lucide Coffee, ISC).
set -euo pipefail

cd "$(dirname "$0")"
OUT=${1:-/tmp/bkimg/tray}
mkdir -p "$OUT"

CUTOUT=mascot-cutout.png
CUP=assets/tray/coffee-cup.png

# Black silhouette: the cutout's alpha, closed up and thresholded, filled black.
magick "$CUTOUT" -alpha extract -morphology Close Disk:4 -morphology Open Disk:2 \
	-threshold 70% -blur 0x0.8 /tmp/bk-sil.bin
magick -size "$(magick identify -format '%wx%h' "$CUTOUT")" xc:black /tmp/bk-sil.bin \
	-alpha off -compose CopyOpacity -composite /tmp/bk-sil.png

put() { # put <source> <dest> <canvasW> <canvasH> <height> <x> <y>
	magick "$1" -trim +repage -resize "x$5" -background none \
		-gravity northwest -geometry "+$6+$7" -extent "$3x$4" "$2"
}

# Idle: the mascot alone.
put /tmp/bk-sil.png "$OUT/trayIconTemplate.png" 20 20 17 3 2
put /tmp/bk-sil.png "$OUT/trayIconTemplate@2x.png" 40 40 34 4 3

# Awake: the mascot plus the coffee cup from the previous icon.
cp "$CUP" /tmp/bk-cup.png
magick /tmp/bk-cup.png -resize x12 /tmp/bk-cup12.png
put /tmp/bk-sil.png "$OUT/_awake_base.png" 36 20 17 1 2
magick "$OUT/_awake_base.png" /tmp/bk-cup12.png -background none \
	-gravity southeast -geometry "+1+4" -composite "$OUT/trayAwakeIconTemplate.png"
put /tmp/bk-sil.png "$OUT/_awake_2x.png" 72 40 34 3 3
magick "$OUT/_awake_2x.png" /tmp/bk-cup.png -background none \
	-gravity southeast -geometry "+2+8" -composite "$OUT/trayAwakeIconTemplate@2x.png"
rm -f "$OUT/_awake_base.png" "$OUT/_awake_2x.png"

for f in "$OUT"/*.png; do
	magick "$f" -alpha extract -format "%f alpha=%[fx:mean]\n" info:
done
