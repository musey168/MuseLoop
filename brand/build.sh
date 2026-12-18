#!/bin/bash
# Rebuild the MuseLoop brand kit from mascot-original.png.
# Run from the kit root: ./build.sh
set -euo pipefail

cd "$(dirname "$0")"

BLUE="#3659DD"
INK="#202338"
MUTED="#74798D"

# 1. Transparent cutout (flood fill the baked-in backdrop away).
#    4% is the ceiling: at 6% the fill leaks into the white card the mascot
#    holds and eats its paper.
magick mascot-original.png -alpha set -fuzz 4% -fill none \
	-draw "alpha 0,0 floodfill" -trim +repage /tmp/bk-cut-a.png

# 1b. The floor the photo was shot on survives the flood fill as a pale patch
#     plus a soft shadow under the feet. Below the card the floor is bright
#     and barely blue while the mascot stays a saturated blue, so the
#     blue-minus-red distance tells the two apart. Only the floor that
#     reaches the bottom edge of the band counts, which keeps the pale
#     highlight on the toes.
CW=$(magick identify -format "%w" /tmp/bk-cut-a.png)
CH=$(magick identify -format "%h" /tmp/bk-cut-a.png)
Y0=$((CH * 78 / 100))
BH=$((CH - Y0))
magick /tmp/bk-cut-a.png -crop "${CW}x${BH}+0+${Y0}" +repage -alpha off \
	-fx "(b-r)<0.27 ? 1 : 0" /tmp/bk-band-low.png
magick /tmp/bk-band-low.png -fill red -fuzz 0% \
	-draw "color $((CW - 1)),$((BH - 1)) floodfill" /tmp/bk-band-flooded.png
magick /tmp/bk-band-flooded.png -channel R -separate +channel /tmp/bk-band-r.png
magick /tmp/bk-band-flooded.png -channel G -separate -negate +channel /tmp/bk-band-g.png
magick /tmp/bk-band-r.png /tmp/bk-band-g.png -compose Multiply -composite -negate \
	/tmp/bk-band-mask.png
magick /tmp/bk-cut-a.png -alpha extract -alpha off /tmp/bk-alpha.png
magick /tmp/bk-alpha.png -crop "${CW}x${BH}+0+${Y0}" +repage /tmp/bk-band-alpha.png
magick /tmp/bk-band-alpha.png /tmp/bk-band-mask.png -compose Multiply -composite -alpha off \
	/tmp/bk-band-new.png
magick /tmp/bk-alpha.png /tmp/bk-band-new.png -geometry "+0+${Y0}" -compose Over -composite \
	-alpha off /tmp/bk-alpha-2.png
magick /tmp/bk-cut-a.png /tmp/bk-alpha-2.png -compose CopyOpacity -composite \
	-trim +repage mascot-cutout.png

# 2. The embedded image: the same cutout, quantised so the base64 stays small.
magick mascot-cutout.png -colors 256 -dither FloydSteinberg PNG8:/tmp/bk-embed-cutout.png
base64 -i /tmp/bk-embed-cutout.png > /tmp/bk-embed-cutout.b64
CUTOUT=$(tr -d '\n' < /tmp/bk-embed-cutout.b64)
CW=$(magick identify -format "%w" mascot-cutout.png)
CH=$(magick identify -format "%h" mascot-cutout.png)

# The mascot, scaled to a height and centred in a box (x, y, w, h).
place() { # place <box-x> <box-y> <box-w> <box-h> <height>
	local height=$5 width
	width=$((height * CW / CH))
	echo "$(( $1 + ($3 - width) / 2 )) $(( $2 + ($4 - height) / 2 )) $width $height"
}

mkdir -p assets/icons assets/logos assets/social

# The app icon and the favicon come from the user-supplied photo, not from the
# dinosaur master: the mascot keeps serving the avatar, the logos and the
# social card.
base64 -i app-icon-source.jpg > /tmp/bk-photo.b64
PHOTO=$(tr -d '\n' < /tmp/bk-photo.b64)
PHOTO_W=$(magick identify -format "%w" app-icon-source.jpg)
PHOTO_H=$(magick identify -format "%h" app-icon-source.jpg)

# The photo is inset in the canvas so the icon keeps a margin on macOS and Windows.
cat > assets/icons/museloop-app-icon.svg <<EOF
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" role="img" aria-label="MuseLoop 应用图标"><defs><clipPath id="tile"><rect x="40" y="40" width="432" height="432" rx="100"/></clipPath></defs><image href="data:image/jpeg;base64,${PHOTO}" x="40" y="40" width="432" height="432" preserveAspectRatio="xMidYMid slice" clip-path="url(#tile)"/></svg>
EOF

read -r VX VY VW VH <<<"$(place 0 0 512 512 300)"
cat > assets/icons/museloop-avatar.svg <<EOF
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" role="img" aria-labelledby="title"><title id="title">MuseLoop 小恐龙头像</title><circle cx="256" cy="256" r="256" fill="${BLUE}"/><image href="data:image/png;base64,${CUTOUT}" x="$VX" y="$VY" width="$VW" height="$VH" preserveAspectRatio="xMidYMid meet"/></svg>
EOF

# The favicon crops to the bear's head: the full photo is unreadable at 16 px.
FAV_CROP_X=$((PHOTO_W * 6 / 100))
FAV_CROP_Y=$((PHOTO_H * 19 / 100))
FAV_CROP_SIZE=$((PHOTO_W * 74 / 100))
FAV_SCALE=$(awk "BEGIN{printf \"%.6f\", 64/$FAV_CROP_SIZE}")
FAV_OX=$(awk "BEGIN{printf \"%.4f\", -$FAV_CROP_X*$FAV_SCALE}")
FAV_OY=$(awk "BEGIN{printf \"%.4f\", -$FAV_CROP_Y*$FAV_SCALE}")
cat > assets/icons/museloop-favicon.svg <<EOF
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" role="img" aria-label="MuseLoop"><defs><clipPath id="fav"><rect width="64" height="64" rx="18"/></clipPath></defs><g clip-path="url(#fav)"><g transform="translate(${FAV_OX},${FAV_OY}) scale(${FAV_SCALE})"><image href="data:image/jpeg;base64,${PHOTO}" width="$PHOTO_W" height="$PHOTO_H" preserveAspectRatio="none"/></g></g></svg>
EOF

read -r LX LY LW LH <<<"$(place 20 20 180 180 176)"
cat > assets/logos/museloop-mascot-logo.svg <<EOF
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 760 220" role="img" aria-labelledby="title"><title id="title">MuseLoop 小恐龙标志</title><image href="data:image/png;base64,${CUTOUT}" x="$LX" y="$LY" width="$LW" height="$LH" preserveAspectRatio="xMidYMid meet"/><text x="210" y="111" fill="${INK}" font-family="Inter,Arial,Helvetica,sans-serif" font-size="84" font-weight="700" letter-spacing="-5">MuseLoop</text><text x="216" y="157" fill="${MUTED}" font-family="Arial,Helvetica,sans-serif" font-size="25" font-weight="500">Agent</text></svg>
EOF

cat > assets/logos/museloop-mascot-logo-reverse.svg <<EOF
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 760 220" role="img" aria-labelledby="title"><title id="title">MuseLoop 小恐龙反白标志</title><rect width="760" height="220" rx="24" fill="${BLUE}"/><image href="data:image/png;base64,${CUTOUT}" x="$LX" y="$LY" width="$LW" height="$LH" preserveAspectRatio="xMidYMid meet"/><text x="210" y="111" fill="#FFFFFF" font-family="Inter,Arial,Helvetica,sans-serif" font-size="84" font-weight="700" letter-spacing="-5">MuseLoop</text><text x="216" y="157" fill="#FFFFFF" opacity=".82" font-family="Arial,Helvetica,sans-serif" font-size="25" font-weight="500">Agent</text></svg>
EOF

read -r SX SY SW SH <<<"$(place 720 120 410 430 430)"
cat > assets/social/museloop-social-card.svg <<EOF
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1200 630" role="img" aria-labelledby="title"><title id="title">MuseLoop — 你的 Agent 资产库</title><rect width="1200" height="630" fill="#F7F8FC"/><text x="78" y="148" fill="${INK}" font-family="Inter,Arial,Helvetica,sans-serif" font-size="64" font-weight="700" letter-spacing="-4">MuseLoop</text><text x="82" y="195" fill="${MUTED}" font-family="Arial,Helvetica,sans-serif" font-size="28">Agent</text><text x="78" y="324" fill="${BLUE}" font-family="Arial,Helvetica,sans-serif" font-size="48" font-weight="700">MuseLoop Agent</text><text x="80" y="388" fill="${INK}" font-family="Noto Sans SC,PingFang SC,Hiragino Sans GB,Arial,sans-serif" font-size="30">你的 Agent 资产库</text><image href="data:image/png;base64,${CUTOUT}" x="$SX" y="$SY" width="$SW" height="$SH" preserveAspectRatio="xMidYMid meet"/></svg>
EOF

# 3. Export the PNGs.
rsvg-convert -w 1024 -h 1024 assets/icons/museloop-app-icon.svg -o assets/icons/museloop-app-icon-1024.png
for size in 512 256 192 180 128 96 64 48 32 16; do
	rsvg-convert -w "$size" -h "$size" assets/icons/museloop-app-icon.svg -o "assets/icons/museloop-app-icon-${size}.png"
done
for size in 512 256 128 64; do
	rsvg-convert -w "$size" -h "$size" assets/icons/museloop-avatar.svg -o "assets/icons/museloop-avatar-${size}.png"
done
for size in 64 32 16; do
	rsvg-convert -w "$size" -h "$size" assets/icons/museloop-favicon.svg -o "assets/icons/museloop-favicon-${size}.png"
done
for size in 16 32 48 64 128 256; do
	rsvg-convert -w "$size" -h "$size" assets/icons/museloop-favicon.svg -o "/tmp/bk-fav-${size}.png"
done
magick /tmp/bk-fav-16.png /tmp/bk-fav-32.png /tmp/bk-fav-48.png /tmp/bk-fav-64.png \
	/tmp/bk-fav-128.png /tmp/bk-fav-256.png assets/icons/museloop-favicon.ico
rsvg-convert -w 1600 -h 463 assets/logos/museloop-mascot-logo.svg -o assets/logos/museloop-lockup.png
rsvg-convert -w 1600 -h 463 assets/logos/museloop-mascot-logo-reverse.svg -o assets/logos/museloop-lockup-reverse.png
rsvg-convert -w 1200 -h 630 assets/social/museloop-social-card.svg -o assets/social/museloop-social-card-1200x630.png

echo "built"
