#!/bin/bash
# What the stage looks like and what the song and some sounds of an agent sound like, without the app around it.
# pictures.sh <helium-lab> <folder>
set -e
lab="$1" out="$2"
mkdir -p "$out/looks" "$out/stage"

"$lab" sound "$out/session.wav"
"$lab" sounds "$(dirname "$0")/../../Packages/HeliumKit/Tests/HeliumSoundTests/Files/Examples.heliumpack" "$out/sounds"
"$lab" idle "$out/stage" 1280 800 4
for look in ring orb aurora bloom cell pixel dream; do
  mkdir -p "$RUNNER_TEMP/$look"
  "$lab" --look $look frames "$RUNNER_TEMP/$look" 1280 800 24 124
  for picture in "$RUNNER_TEMP/$look"/*.png; do mv "$picture" "$out/looks/$look $(basename "$picture")"; done
done
for scene in poses timeline wall sing; do
  mkdir -p "$out/stage/$scene"
  "$lab" $scene "$out/stage/$scene" 960 600
done
"$lab" speed 1280 800 | tee "$out/stage/speed.txt"

# They are only to look at, so they needn't be large.
find "$out/looks" "$out/stage" -name "*.png" | while read -r picture; do
  sips -s format jpeg -s formatOptions 85 "$picture" --out "${picture%.png}.jpg" > /dev/null && rm "$picture"
done
