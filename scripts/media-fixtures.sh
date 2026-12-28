#!/usr/bin/env bash
set -euo pipefail
scripts=$(realpath "$(dirname "$0")")
sdk=${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK}
platform=$sdk/platforms/android-33/android.jar
d8=$sdk/build-tools/34.0.0/d8
mkdir -p media-check/classes
javac --release 8 -classpath "$platform" -d media-check/classes "$scripts/BlissMediaCheck.java"
"$d8" --lib "$platform" --min-api 33 --output media-check/check.jar media-check/classes/BlissMediaCheck.class
ffmpeg -nostdin -hide_banner -loglevel error \
    -f lavfi -i 'testsrc2=size=160x120:rate=12' \
    -f lavfi -i 'sine=frequency=440:sample_rate=48000' \
    -t 1 -c:v libx264 -pix_fmt yuv420p -c:a aac media-check/sample.mp4
/usr/bin/python3 - <<'PY'
from PIL import Image
first = Image.new("RGB", (16, 16), "red")
second = Image.new("RGB", (16, 16), "blue")
first.save("media-check/sample.gif", save_all=True, append_images=[second], duration=500, loop=0)
PY
