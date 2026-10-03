// Запускает настоящие эффекты прошивки на компьютере и записывает кадры для превью в приложении.
// Сборка и запуск: run.sh <папка> [fps] [секунд]. На выходе index.json и N.rgb для каждого эффекта (app/assets/effects).
#include "Arduino.h"
#include "FastLED.h"
#include "Constants.h"
#include "Types.h"

uint32_t fakeMillis = 0;
CFastLED FastLED;
uint32_t rngState = 1;
long random(long howbig) { if (howbig <= 0) return 0; rngState = rngState * 1103515245UL + 12345UL; return (long)((rngState >> 8) % (uint32_t)howbig); }
long random(long a, long b) { return a >= b ? a : a + random(b - a); }

CRGB leds[NUM_LEDS];
void CFastLED::clear(bool) { memset(leds, 0, sizeof(leds)); }
static const uint8_t maxDim = max(WIDTH, HEIGHT);
ModeType modes[MODE_AMOUNT];
uint8_t currentMode = 0;
bool loadingFlag = true;
bool ONflag = true;
unsigned char matrixValue[8][16];
uint8_t selectedSettings = 0U;
uint8_t random_on = 0;
bool dawnFlag = false;
bool timeSynched = false;
char TextTicker[MAX_UDP_BUFFER_SIZE] = "";
int Painting = 0; CRGB DriwingColor = CRGB(255, 255, 255);

uint16_t XY(uint8_t x, uint8_t y);
void drawPixelXY(int8_t x, int8_t y, CRGB color);
uint32_t getPixColor(uint16_t thisPixel);
uint32_t getPixColorXY(uint8_t x, uint8_t y);
void fillAll(CRGB color);
#include "protos.h"
#include "effects.ino"
#include "noiseEffects.ino"
#include "effectsSoft.ino"
#include "utility.ino"

static void runFrame()
{
  switch (currentMode)
  {
#include "cases.h"
    default: break;
  }
}

int main(int argc, char **argv)
{
  const int fps = argc > 1 ? atoi(argv[1]) : 15;
  const int seconds = argc > 2 ? atoi(argv[2]) : 6;
  const char *outDir = argc > 3 ? argv[3] : "out";
  for (uint8_t m = 0; m < EFF_CLOCK; m++)
  {
    modes[m].Brightness = pgm_read_byte(&defaultSettings[m][0]);
    modes[m].Speed = pgm_read_byte(&defaultSettings[m][1]);
    modes[m].Scale = pgm_read_byte(&defaultSettings[m][2]);
  }
  // index.json: параметры записи и заводские настройки, на которых записан каждый эффект
  char indexPath[256];
  snprintf(indexPath, sizeof(indexPath), "%s/index.json", outDir);
  FILE *idx = fopen(indexPath, "w");
  if (!idx) { perror(indexPath); return 1; }
  fprintf(idx, "{\"fps\":%d,\"frames\":%d,\"size\":%u,\"defaults\":[", fps, seconds * fps, WIDTH);
  for (uint8_t m = 0; m < EFF_CLOCK; m++)
    fprintf(idx, "%s[%u,%u,%u]", m ? "," : "", modes[m].Brightness, modes[m].Speed, modes[m].Scale);
  fprintf(idx, "]}\n");
  fclose(idx);

  for (uint8_t m = 0; m < EFF_CLOCK; m++)
  {
    currentMode = m;
    loadingFlag = true;
    rngState = 12345U + m;
    srand(12345U + m);
    random16_set_seed(1234U + m);
    memset(leds, 0, sizeof(leds));
    fakeMillis = 100000UL;
    FastLED.setBrightness(255);
    // тот же интервал, что в effectsTick()
    const uint32_t interval = (m >= EFF_MATRIX) ? 256U - modes[m].Speed : (m <= EFF_OCEAN) ? 50 : 15;
    const uint32_t frameMs = 1000U / fps;
    const uint32_t total = (uint32_t)seconds * fps;
    char path[256];
    snprintf(path, sizeof(path), "%s/%u.rgb", outDir, m);
    FILE *f = fopen(path, "wb");
    if (!f) { perror(path); return 1; }
    uint32_t effTimer = 0, recordAt = fakeMillis + 1500U; // 1.5 с на разгон эффекта, потом пишем кадры
    uint32_t written = 0;
    while (written < total)
    {
      if (fakeMillis - effTimer >= interval) { effTimer = fakeMillis; runFrame(); }
      if (fakeMillis >= recordAt)
      {
        // кадр: строки сверху вниз, в строке x слева направо, по 3 байта RGB (как на ленте до яркости FastLED).
        // Младшие 2 бита отброшены: так файлы сжимаются в APK почти вдвое, а через рассеиватель разницы не видно.
        for (int y = HEIGHT - 1; y >= 0; y--)
          for (uint8_t x = 0; x < WIDTH; x++)
          {
            const CRGB c = leds[XY(x, y)];
            fputc(c.r & 0xFC, f); fputc(c.g & 0xFC, f); fputc(c.b & 0xFC, f);
          }
        written++;
        recordAt += frameMs;
      }
      fakeMillis++;
    }
    fclose(f);
  }
  return 0;
}
