// Имитация FastLED.h для сборки эффектов на компьютере: настоящая математика и цвет из FastLED 3.3.2,
// вместо вывода на ленту - пустые show()/delay().
#pragma once
#define __INC_FASTSPI_LED2_H
#define FASTLED_VERSION 3003002
#include <stdint.h>
#include <string.h>
#include "Arduino.h"
#define __INC_LED_SYSDEFS_H
#define FASTLED_NAMESPACE_BEGIN
#define FASTLED_NAMESPACE_END
#define FASTLED_USING_NAMESPACE
#define FASTLED_USE_PROGMEM 0
#define FASTLED_HAS_MILLIS
#include "cpp_compat.h"
#include "fastled_config.h"
#include "fastled_progmem.h"
#include "lib8tion.h"
#include "pixeltypes.h"
#include "hsv2rgb.h"
#include "colorutils.h"
#include "pixelset.h"
#include "colorpalettes.h"
#include "noise.h"
#include "power_mgt.h"

enum ESPIChipsets { WS2812B };
struct FakeController { FakeController &setCorrection(uint32_t) { return *this; } };
class CFastLED {
  public:
    uint8_t brightness = 255;
    void show() {}
    void show(uint8_t) {}
    void clear(bool = false);
    void delay(unsigned long) {}
    void setBrightness(uint8_t b) { brightness = b; }
    uint8_t getBrightness() { return brightness; }
    void setMaxPowerInVoltsAndMilliamps(uint8_t, uint32_t) {}
    template <ESPIChipsets C, uint8_t P, EOrder O> FakeController &addLeds(CRGB *, int) { static FakeController c; return c; }
};
extern CFastLED FastLED;
