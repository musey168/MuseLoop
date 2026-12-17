#!/bin/bash
set -euo pipefail
cd /tmp/bk
T=${1:-0.27}
magick mascot-original.png -alpha off -fx "(b-r)>$T ? 1 : 0" /tmp/bk-core.png
magick /tmp/bk-core.png -fill red -fuzz 0% -draw "color 0,0 floodfill" /tmp/bk-flooded.png
magick /tmp/bk-flooded.png -channel R -separate +channel /tmp/bk-mr.png
magick /tmp/bk-flooded.png -channel G -separate -negate +channel /tmp/bk-mg.png
magick /tmp/bk-mr.png /tmp/bk-mg.png -compose Multiply -composite /tmp/bk-bgmask.png
magick /tmp/bk-bgmask.png -negate /tmp/bk-sil.png
magick mascot-original.png /tmp/bk-sil.png -compose CopyOpacity -composite -trim +repage /tmp/bk-out.png
magick identify -format "sil=%wx%h\n" /tmp/bk-sil.png
