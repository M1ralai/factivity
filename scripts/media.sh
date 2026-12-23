#!/bin/bash
# docs/ içindeki görselleri demo modundan yeniden üretir. ffmpeg ister.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
bin=build/Akvaryum.app/Contents/MacOS/Akvaryum
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
shot() { "$bin" --demo -language en --record "$tmp/$1" "${@:2}"; }
shot gif -size 1 --from 3.5 --to 16 --fps 15 --catch "Google Chrome@6" --press "Whole@11" >"$tmp/rate" &
shot catch -size 1 --from 9.5 --catch "Google Chrome@4" &
shot force -size 1 --from 15.5 --catch "node@4" --press "Close@8" &
shot swap -size 1 --from 54 &
shot small -size 0 --from 9 &
shot large -size 2 --from 9 &
wait
for n in catch force; do ffmpeg -v error -y -i "$tmp/$n/0000.png" -frames:v 1 "docs/$n.png"; done
# Onay kutusu olmayanlarda üstteki boşluğu at.
for n in swap small large; do ffmpeg -v error -y -i "$tmp/$n/0000.png" -vf "crop=iw:ih-160:0:160" -frames:v 1 "docs/$n.png"; done
ffmpeg -v error -y -framerate "$(cat "$tmp/rate")" -i "$tmp/gif/%04d.png" -filter_complex \
  "scale=720:-2:flags=lanczos,split[a][b];[a]palettegen=max_colors=160:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" docs/demo.gif
ls -lh docs
