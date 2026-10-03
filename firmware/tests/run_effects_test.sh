#!/bin/sh
# Собирает effectsSoft.ino на компьютере с имитацией FastLED, гоняет все 6 эффектов и сохраняет кадры в build/frames.ppm
set -e
cd "$(dirname "$0")"
mkdir -p build
printf 'struct SoftBurst { float x, y, r, life; uint8_t hue; bool active; };\nstruct SoftJelly { float x, y, phase; uint8_t hueShift; };\n' > build/types_soft.h
sed 's/= softSunsetGp;/= makePal(softSunsetGp);/' ../gunner47_v2.87in1/effectsSoft.ino > build/effects_soft_copy.cpp
g++ -std=c++11 -Wall -Wno-unused-function -I. -Ibuild -Istubs effects_test.cpp -o build/effects_test
./build/effects_test
