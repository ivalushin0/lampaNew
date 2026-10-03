#!/bin/sh
# Собирает эффекты прошивки с настоящей математикой FastLED и пишет кадры: run.sh <выходная папка> [fps] [секунд]
set -e
OUT=$(realpath -m "${1:-$(dirname "$0")/build/frames}"); FPS=${2:-15}; SEC=${3:-6}
cd "$(dirname "$0")"
F=../../gunner47_v2.87in1
L=../../libraries/FastLED
mkdir -p build "$OUT"
python3 protos.py $F/effects.ino $F/noiseEffects.ino $F/effectsSoft.ino $F/utility.ino > build/protos.h
tr -d '\r' < $F/effectTicker.ino | grep -E '^\s*case EFF_' | grep -v 'EFF_CLOCK\|EFF_TEXT' > build/cases.h
FLAGS="-O1 -w -fpermissive -std=gnu++14 -Ibuild -Istubs -I$F -I$L -include stubs/Arduino.h -include stubs/FastLED.h"
g++ $FLAGS fxhost.cpp $L/lib8tion.cpp $L/hsv2rgb.cpp $L/colorutils.cpp $L/noise.cpp stubs/palettes_host.cpp -o build/fxhost
./build/fxhost "$FPS" "$SEC" "$OUT"
