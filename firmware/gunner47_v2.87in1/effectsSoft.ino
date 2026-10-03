// Мягкие эффекты для круглого рассеивателя.
// Все считаются от центра матрицы (расстояние и угол), без чётких линий и мелких деталей:
// после рассеивателя остаются плавные пятна и градиенты.
// Скорость регулирует задержку между кадрами, как и у остальных эффектов после "Матрицы" (256 - Speed, мс).

#define SOFT_CX    ((WIDTH - 1U) * 0.5f)
#define SOFT_CY    ((HEIGHT - 1U) * 0.5f)
#define SOFT_RMAX  ((WIDTH < HEIGHT ? WIDTH : HEIGHT) * 0.5f)

// расстояние пикселя от центра: 0.0 в центре, 1.0 на краю круга
float softRadius(uint8_t x, uint8_t y)
{
  float dx = x - SOFT_CX, dy = y - SOFT_CY;
  return sqrtf(dx * dx + dy * dy) / SOFT_RMAX;
}


// ------------------------------ Дыхание ----------------------------
// вся лампа плавно нарастает и гаснет; Масштаб - цвет
void breathingRoutine()
{
  static float phase;
  if (loadingFlag)
  {
    loadingFlag = false;
    phase = -1.57f;                                         // начинаем с самого тёмного момента
  }

  phase += 0.02f;                                           // период около 10 секунд при задержке 30 мс
  if (phase > 4.71f) phase -= 6.283f;
  float v = (expf(sinf(phase)) - 0.36788f) * 0.4254f;       // "дыхательная" кривая 0..1: быстрее вдох, медленнее выдох
  uint8_t hue = modes[currentMode].Scale * 2.55f;

  for (uint8_t x = 0U; x < WIDTH; x++)
    for (uint8_t y = 0U; y < HEIGHT; y++)
    {
      float r = softRadius(x, y);
      float f = v * (1.0f - 0.45f * r);                     // к краю чуть темнее
      leds[XY(x, y)] = CHSV(hue + (uint8_t)(r * 10.0f), 240U, 6U + (uint8_t)(249.0f * f));
    }
}


// ------------------------------ Свеча ----------------------------
// тёплое мерцание одного очага света; Масштаб - сила мерцания
void candleRoutine()
{
  static uint16_t t;
  static float flick;
  if (loadingFlag)
  {
    loadingFlag = false;
    t = random16();
    flick = 0.7f;
  }

  float strength = modes[currentMode].Scale / 100.0f;
  t += 9U;
  float target = 0.7f + (inoise8(t, 0U) / 255.0f - 0.5f) * 0.9f * strength;
  flick += (target - flick) * 0.25f;                        // сглаживание, чтобы не дёргалось
  float sway = (inoise8(0U, t / 2U) / 255.0f - 0.5f) * 1.6f * strength;
  float cx = SOFT_CX + sway;
  float cy = SOFT_CY;
  float rr = SOFT_RMAX * SOFT_RMAX * 0.8f;

  for (uint8_t x = 0U; x < WIDTH; x++)
    for (uint8_t y = 0U; y < HEIGHT; y++)
    {
      float dx = x - cx, dy = y - cy;
      float k = 1.0f + 3.0f * (dx * dx + dy * dy * 0.7f) / rr;
      float core = 1.0f / (k * k);                          // мягкое падение яркости от центра
      float v = flick * core;
      if (v > 1.0f) v = 1.0f;
      leds[XY(x, y)] = CHSV(12U + (uint8_t)(16.0f * core), 255U - (uint8_t)(150.0f * core * core), (uint8_t)(255.0f * v));
    }
}


// ------------------------------ Закат ----------------------------
// небо медленно переходит от ночных цветов к закатным и обратно; Масштаб - длина цикла
DEFINE_GRADIENT_PALETTE(softSunsetGp) {
    0,   6,   0,  30,                                       // ночь
   70,  80,   0, 110,                                       // сумерки
  140, 200,  30,  70,                                       // закат
  200, 255, 110,  10,                                       // оранжевый горизонт
  255, 255, 200,  80                                        // солнце
};
static CRGBPalette16 softSunsetPalette = softSunsetGp;

void sunsetRoutine()
{
  static float phase;
  static uint16_t t;
  if (loadingFlag)
  {
    loadingFlag = false;
    phase = 0.0f;
  }

  phase += 0.0006f + 0.00004f * modes[currentMode].Scale;   // Scale 40 -> цикл около 4 минут при задержке 30 мс
  if (phase > 6.283f) phase -= 6.283f;
  t += 3U;
  float sun = (sinf(phase) + 1.0f) * 0.5f;                  // 0 - ночь, 1 - закат

  for (uint8_t x = 0U; x < WIDTH; x++)
    for (uint8_t y = 0U; y < HEIGHT; y++)
    {
      float yf = (float)y / (HEIGHT - 1U);
      int16_t idx = (int16_t)(yf * 95.0f + sun * 160.0f) + (inoise8(x * 18U, y * 18U, t) >> 4) - 8;
      CRGB c = ColorFromPalette(softSunsetPalette, constrain(idx, 0, 255));
      c.nscale8_video(255U - (uint8_t)(70.0f * softRadius(x, y)));   // мягкая виньетка к краю
      leds[XY(x, y)] = c;
    }
}


// ------------------------------ Мягкий салют ----------------------------
// размытые кольца расходятся от случайной точки и гаснут; Масштаб - как часто запускаются вспышки
#define SOFT_BURSTS 3U
static SoftBurst softBursts[SOFT_BURSTS];

void softFireworksRoutine()
{
  if (loadingFlag)
  {
    loadingFlag = false;
    for (uint8_t i = 0U; i < SOFT_BURSTS; i++) softBursts[i].active = false;
    fill_solid(leds, NUM_LEDS, CRGB::Black);
  }

  dimAll(170U);                                             // остаётся мягкий шлейф от прошлых кадров

  if (random8() < 4U + modes[currentMode].Scale / 5U)       // запуск новой вспышки
  {
    for (uint8_t i = 0U; i < SOFT_BURSTS; i++)
      if (!softBursts[i].active)
      {
        softBursts[i].active = true;
        softBursts[i].x = SOFT_CX + (random8() / 255.0f - 0.5f) * WIDTH * 0.6f;
        softBursts[i].y = SOFT_CY + (random8() / 255.0f - 0.5f) * HEIGHT * 0.6f;
        softBursts[i].r = 0.0f;
        softBursts[i].life = 1.0f;
        softBursts[i].hue = random8();
        break;
      }
  }

  for (uint8_t i = 0U; i < SOFT_BURSTS; i++)
  {
    SoftBurst &b = softBursts[i];
    if (!b.active) continue;
    b.r += 0.28f;
    b.life -= 0.022f;
    if (b.life <= 0.0f) { b.active = false; continue; }

    for (uint8_t x = 0U; x < WIDTH; x++)
      for (uint8_t y = 0U; y < HEIGHT; y++)
      {
        float dx = x - b.x, dy = y - b.y;
        float d = sqrtf(dx * dx + dy * dy);
        float ring = (d - b.r) / 1.4f;
        float v = 1.0f / ((1.0f + ring * ring) * (1.0f + ring * ring));   // мягкое кольцо
        v += 0.6f * b.life * b.life / (1.0f + d * d);                    // слабое свечение в центре вспышки
        v *= b.life;
        if (v < 0.02f) continue;
        if (v > 1.0f) v = 1.0f;
        leds[XY(x, y)] += CHSV(b.hue + (uint8_t)(d * 4.0f), 230U, (uint8_t)(255.0f * v));
      }
  }
}


// ------------------------------ Галактика ----------------------------
// медленно вращающиеся спиральные рукава вокруг светлого ядра; Масштаб - цвет
void galaxyRoutine()
{
  static uint8_t rot;
  static uint8_t frame;
  if (loadingFlag)
  {
    loadingFlag = false;
    rot = 0U;
  }

  if (++frame & 1U) rot++;                                  // вращение вдвое медленнее кадров
  uint8_t baseHue = modes[currentMode].Scale * 2.55f;

  for (uint8_t x = 0U; x < WIDTH; x++)
    for (uint8_t y = 0U; y < HEIGHT; y++)
    {
      float dx = x - SOFT_CX, dy = y - SOFT_CY;
      float r = sqrtf(dx * dx + dy * dy) / SOFT_RMAX;
      uint8_t th = (uint8_t)((atan2f(dy, dx) + 3.1416f) * 40.74f);   // угол 0..255
      float arm = sin8((uint8_t)(th * 2U) + (uint8_t)(r * 70.0f) - rot) / 255.0f;  // два рукава
      arm = arm * arm;
      float core = 1.0f / (1.0f + r * r * 18.0f);
      float v = core + arm * (1.0f - 0.7f * r) * 0.8f;
      if (v > 1.0f) v = 1.0f;
      leds[XY(x, y)] = CHSV(baseHue + (uint8_t)(r * 40.0f), 255U - (uint8_t)(200.0f * core), (uint8_t)(255.0f * v));
    }
}


// ------------------------------ Медузы ----------------------------
// мягкие светящиеся купола пульсируют и медленно всплывают; Масштаб - базовый цвет
#define SOFT_JELLIES 4U
static SoftJelly softJellies[SOFT_JELLIES];

static void jellyRespawn(SoftJelly &j, bool anywhere)
{
  j.x = random8() / 255.0f * (WIDTH - 1U);
  j.y = anywhere ? random8() / 255.0f * (HEIGHT - 1U) : -2.0f;
  j.phase = random8() / 255.0f * 6.283f;
  j.hueShift = random8(40U);
}

void jellyfishRoutine()
{
  if (loadingFlag)
  {
    loadingFlag = false;
    for (uint8_t i = 0U; i < SOFT_JELLIES; i++) jellyRespawn(softJellies[i], true);
  }

  fill_solid(leds, NUM_LEDS, CRGB::Black);
  uint8_t baseHue = modes[currentMode].Scale * 2.55f;

  for (uint8_t i = 0U; i < SOFT_JELLIES; i++)
  {
    SoftJelly &j = softJellies[i];
    j.phase += 0.12f;
    float pulse = (sinf(j.phase) + 1.0f) * 0.5f;            // 0 - купол сжат, 1 - раскрыт
    float size = SOFT_RMAX * 0.45f * (0.75f + 0.35f * pulse);
    j.y += 0.03f + 0.05f * (1.0f - pulse);                  // всплывает рывками, когда купол сжимается
    j.x += sinf(j.phase * 0.3f + i) * 0.02f;
    if (j.y > HEIGHT + size * 2.0f) jellyRespawn(j, false);

    float size2 = size * size;
    for (uint8_t x = 0U; x < WIDTH; x++)
      for (uint8_t y = 0U; y < HEIGHT; y++)
      {
        float dx = x - j.x, dy = y - j.y;
        dy = dy < 0.0f ? dy * 0.45f : dy * 1.2f;            // длинный мягкий шлейф в одну сторону
        float k = 1.0f + (dx * dx + dy * dy) / size2;
        float v = 1.0f / (k * k) * (0.6f + 0.4f * pulse);
        if (v < 0.02f) continue;
        leds[XY(x, y)] += CHSV(baseHue + j.hueShift, 200U, (uint8_t)(255.0f * v));
      }
  }
}
