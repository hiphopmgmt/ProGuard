#!/usr/bin/env bash
# Pack the neutral lighting pass and two scalar paint contributions into one WebP.
set -eu
cd "$(dirname "$0")/../.."
dest=apps/web/public/garage-dayboat
mkdir -p "$dest"
for view in map side three; do
  src="${OUT:-/tmp/dayboat}/$view"
  convert "$src-dark.png" \
    \( "$src-upper.png" "$src-dark.png" -alpha off -compose MinusSrc -composite -colorspace Gray -black-threshold 4% -colorspace sRGB \) \
    \( "$src-lower.png" "$src-dark.png" -alpha off -compose MinusSrc -composite -colorspace Gray -black-threshold 4% -colorspace sRGB \) \
    -compose Over -append -strip -quality 87 -define webp:method=6 "$dest/$view.webp"
done
