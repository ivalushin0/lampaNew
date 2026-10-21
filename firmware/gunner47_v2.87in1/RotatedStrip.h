#pragma once
// Поворот картинки вокруг цилиндра: лампу ставят проводом назад, и середина эффекта оказывается сбоку.
// Эффекты рисуют как обычно, а лента получает кадр, сдвинутый на lampRotation столбцов по кругу.
// Сдвиг делается при выводе на ленту, поэтому одинаково работает у всех эффектов, будильника и бегущей строки.

#include <FastLED.h>
#include "Constants.h"

uint16_t XY(uint8_t x, uint8_t y);                          // utility.ino

#define EEPROM_ROTATION_ADDRESS (29U)                       // свободный байт между настройками и будильниками; 0..WIDTH-1, иное - 0

static uint8_t lampRotation = 0U;                           // на сколько столбцов повернуть картинку (0..WIDTH-1)

class RotatedStrip : public WS2812B<LED_PIN, COLOR_ORDER>
{
  protected:
    virtual void show(const struct CRGB *data, int nLeds, CRGB scale)
    {
      if (lampRotation == 0U || lampRotation >= WIDTH)
      {
        WS2812B<LED_PIN, COLOR_ORDER>::show(data, nLeds, scale);
        return;
      }
      static CRGB rotated[NUM_LEDS];
      for (uint8_t y = 0U; y < HEIGHT; y++)
        for (uint8_t x = 0U; x < WIDTH; x++)
          rotated[XY((x + lampRotation) % WIDTH, y)] = data[XY(x, y)];
      WS2812B<LED_PIN, COLOR_ORDER>::show(rotated, nLeds, scale);
    }
};

static RotatedStrip ledStrip;
