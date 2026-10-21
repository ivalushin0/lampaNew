// Если вы хотите добавить эффекты или сделать им копии для демонстрации на разных настройках, нужно делать это в 5 местах:
// 1. в файле effects.ino - добавляется программный код самого эффекта.
// 2. в файле Constants.h - придумываются названия "EFF_......" и задаются порядковые номера эффектам. В конце указывается общее количество MODE_AMOUNT.
// 3. там же в файле Constants.h ниже - задаётся Реестр эффектов для передачи в приложение. 
//    Он живёт отдельно.  Если у вас приложение не поддерживает запрос списка эффектов у лампы, реестр можно не менять.
// 4. там же в файле Constants.h ещё ниже - задаётся Массив настроек эффектов по умолчанию.
//    Просто добавьте строчку для своего нового эффекта в нужное место. Это тоже не обязательно.
// 5. здесь в файле effectTicker.ino - подключается процедура вызова эффекта на соответствующий ей "EFF_......"
//    Можно подключать один и тот же эффект под разными номерами. Например: EFF_FIRE (24U), EFF_FIRE2 (25U), EFF_FIRE3 (26U). Будет три огня для разных цветов.
// Для удобства изменения всех этих списков и настроек в архиве с прошивкой есть файл "таблица_эффектов.xls". 
// В нём в одном месте что-то меняете - меняются блоки кода в остальных колонках. Потом останется просто скопировать сразу готовый код из соответствующей колонки в нужное место в прошивке.

uint32_t effTimer;

// Плавное включение и выключение: доля яркости 0-255 идёт к 255 (включена) или к 0 (выключена) за POWER_FADE_MS.
// Переход идёт по кадрам из loop(), а не задержкой в changePower(): эффект не замирает, лампа отвечает на команды.
#define POWER_FADE_MS         (500U)
static uint8_t powerLevel = 0U;
static uint32_t powerFadeAt = 0U;

static bool powerFading()
{
  return powerLevel != (ONflag ? 255U : 0U);
}

static void powerFadeTick()
{
  const uint32_t now = millis();
  const uint32_t passed = now - powerFadeAt;
  if (passed < 10U) return;                                 // не чаще 100 раз в секунду
  powerFadeAt = now;
  const uint32_t step = passed >= POWER_FADE_MS ? 255U : passed * 255U / POWER_FADE_MS;
  if (ONflag)
    powerLevel = (uint16_t)powerLevel + step >= 255U ? 255U : powerLevel + step;
  else
    powerLevel = powerLevel <= step ? 0U : powerLevel - step;
  const uint8_t target = modes[currentMode].Brightness;
  if (!ONflag && powerLevel == 0U)
  {
    FastLED.clear();
    FastLED.setBrightness(0U);
  }
  else if (powerLevel == 255U)
    FastLED.setBrightness(target);
  else
  {
    // На яркости 1-2 светодиоды не держат оттенок (каналы округляются по-разному) и ровный цвет мелькает другими
    // цветами, поэтому переход идёт с трети яркости (но не выше 6): из темноты это почти незаметный шаг.
    const uint8_t low = target / 3U < 6U ? target / 3U : 6U;
    const uint8_t b = low + (uint16_t)(target - low) * powerLevel / 255U;
    FastLED.setBrightness(b ? b : 1U);
  }
  FastLED.setDither(powerLevel == 255U || powerLevel == 0U ? BINARY_DITHER : DISABLE_DITHER); // подмешивание мерцает на малой яркости
  FastLED.show();
}

void effectsTick()
{
  if (!dawnFlag)
  {
    const bool fading = powerFading();
    // ------------------------------------- у эффектов до EFF_MATRIX (все перед Матрицей) бегунок Скорость не регулирует задержку между кадрами
    if ((ONflag || fading) && (millis() - effTimer >= EFFECT_INTERVAL(currentMode))) // при выключении эффект идёт, пока гаснет
    {
      effTimer = millis();
      if (EFF_FIXED_SPEED(currentMode))                     // скорость старой настройки или из случайных настроек не применяется
        modes[currentMode].Speed = pgm_read_byte(&defaultSettings[currentMode][1]);
      switch (currentMode)
      {
        case EFF_WHITE_COLOR:         whiteColorStripeRoutine();          break;  // ( 0U) Бeлый cвeт
        case EFF_COLOR:               colorRoutine();                     break;  // ( 1U) Цвeт
        case EFF_COLORS:              colorsRoutine2();                   break;  // ( 2U) Cмeнa цвeтa
        case EFF_MADNESS:             madnessNoiseRoutine();              break;  // ( 3U) Бeзyмиe
        case EFF_CLOUDS:              cloudsNoiseRoutine();               break;  // ( 4U) Oблaкa
        case EFF_LAVA:                lavaNoiseRoutine();                 break;  // ( 5U) Лaвa
        case EFF_PLASMA:              plasmaNoiseRoutine();               break;  // ( 6U) Плaзмa
        case EFF_RAINBOW:             rainbowNoiseRoutine();              break;  // ( 7U) Paдyгa 3D
        case EFF_RAINBOW_STRIPE:      rainbowStripeNoiseRoutine();        break;  // ( 8U) Пaвлин
        case EFF_ZEBRA:               zebraNoiseRoutine();                break;  // ( 9U) 3eбpa
        case EFF_FOREST:              forestNoiseRoutine();               break;  // (10U) Лec
        case EFF_OCEAN:               oceanNoiseRoutine();                break;  // (11U) Oкeaн
        case EFF_BBALLS:              BBallsRoutine();                    break;  // (12U) Mячики
        case EFF_BALLS_BOUNCE:        bounceRoutine();                    break;  // (13U) Mячики бeз гpaниц
        case EFF_POPCORN:             popcornRoutine();                   break;  // (14U) Пoпкopн
        case EFF_SPIRO:               spiroRoutine();                     break;  // (15U) Cпиpaли
        case EFF_PRISMATA:            PrismataRoutine();                  break;  // (16U) Пpизмaтa
        case EFF_SMOKEBALLS:          smokeballsRoutine();                break;  // (17U) Дымoвыe шaшки
        case EFF_FIRE_2021:           Fire2021Routine();                  break;  // (18U) Oгoнь 2021
        case EFF_PACIFIC:             pacificRoutine();                   break;  // (19U) Tиxий oкeaн
        case EFF_SHADOWS:             shadowsRoutine();                   break;  // (20U) Teни
        case EFF_DNA:                 DNARoutine();                       break;  // (21U) ДHK
        case EFF_FLOCK:               flockRoutine(false);                break;  // (22U) Cтaя
        case EFF_FLOCK_N_PR:          flockRoutine(true);                 break;  // (23U) Cтaя и xищник
        case EFF_BUTTERFLYS:          butterflysRoutine(true);            break;  // (24U) Moтыльки
        case EFF_BUTTERFLYS_LAMP:     butterflysRoutine(false);           break;  // (25U) Лaмпa c мoтылькaми
        case EFF_SNAKES:              snakesRoutine();                    break;  // (26U) 3мeйки
        case EFF_NEXUS:               nexusRoutine();                     break;  // (27U) Nexus
        case EFF_SPHERES:             spheresRoutine();                   break;  // (28U) Шapы
        case EFF_SINUSOID3:           Sinusoid3Routine();                 break;  // (29U) Cинycoид
        case EFF_METABALLS:           MetaBallsRoutine();                 break;  // (30U) Meтaбoлз
        case EFF_AURORA:              polarRoutine();                     break;  // (31U) Ceвepнoe cияниe
        case EFF_SPIDER:              spiderRoutine();                    break;  // (32U) Плaзмeннaя лaмпa


        case EFF_LAVALAMP:            LavaLampRoutine();                  break;  // (33U) Лaвoвaя лaмпa
        case EFF_LIQUIDLAMP:          LiquidLampRoutine(true);            break;  // (34U) Жидкaя лaмпa
        case EFF_LIQUIDLAMP_AUTO:     LiquidLampRoutine(false);           break;  // (35U) Жидкaя лaмпa (auto)
        case EFF_DROPS:               newMatrixRoutine();                 break;  // (36U) Kaпли нa cтeклe
        case EFF_MATRIX:              matrixRoutine();                    break;  // (37U) Maтpицa
        case EFF_FIRE_2020:           fire2020Routine2();                 break;  // (38U) Oгoнь 2020
        case EFF_WHIRL:               whirlRoutine(true);                 break;  // (39U) Bиxpи плaмeни
        case EFF_WHIRL_MULTI:         whirlRoutine(false);                break;  // (40U) Paзнoцвeтныe виxpи
        case EFF_MAGMA:               magmaRoutine();                     break;  // (41U) Maгмa
        case EFF_LLAND:               LLandRoutine();                     break;  // (42U) Kипeниe
        case EFF_WATERFALL:           fire2012WithPalette();              break;  // (43U) Boдoпaд
        case EFF_WATERFALL_4IN1:      fire2012WithPalette4in1();          break;  // (44U) Boдoпaд 4 в 1
        case EFF_POOL:                poolRoutine();                      break;  // (45U) Бacceйн
        case EFF_PULSE:               pulseRoutine(2U);                   break;  // (46U) Пyльc
        case EFF_PULSE_RAINBOW:       pulseRoutine(4U);                   break;  // (47U) Paдyжный пyльc
        case EFF_PULSE_WHITE:         pulseRoutine(8U);                   break;  // (48U) Бeлый пyльc
        case EFF_OSCILLATING:         oscillatingRoutine();               break;  // (49U) Ocциллятop
        case EFF_FOUNTAIN:            starfield2Routine();                break;  // (50U) Иcтoчник
        case EFF_FAIRY:               fairyRoutine();                     break;  // (51U) Фeя
        case EFF_COMET:               RainbowCometRoutine();              break;  // (52U) Koмeтa
        case EFF_COMET_COLOR:         ColorCometRoutine();                break;  // (53U) Oднoцвeтнaя кoмeтa
        case EFF_COMET_TWO:           MultipleStream();                   break;  // (54U) Двe кoмeты
        case EFF_COMET_THREE:         MultipleStream2();                  break;  // (55U) Тpи кoмeты
        case EFF_ATTRACT:             attractRoutine();                   break;  // (56U) Пpитяжeниe
        case EFF_FIREFLY:             fireFloatingRoutine();              break;  // (57U) Пapящий oгoнь


        case EFF_FIREFLY_TOP:         fireCrownRoutine();                 break;  // (58U) Bepxoвoй oгoнь
        case EFF_SNAKE:               MultipleStream8();                  break;  // (59U) Paдyжный змeй
        case EFF_SPARKLES:            sparklesRoutine();                  break;  // (60U) Koнфeтти
        case EFF_TWINKLES:            twinklesRoutine();                  break;  // (61U) Mepцaниe
        case EFF_SMOKE:               MultipleStreamSmoke(false);         break;  // (62U) Дым
        case EFF_SMOKE_COLOR:         MultipleStreamSmoke(true);          break;  // (63U) Paзнoцвeтный дым
        case EFF_PICASSO:             picassoSelector();                  break;  // (64U) Пикacco
        case EFF_WAVES:               WaveRoutine();                      break;  // (65U) Boлны
        case EFF_SAND:                sandRoutine();                      break;  // (66U) Цвeтныe дpaжe
        case EFF_RINGS:               ringsRoutine();                     break;  // (67U) Koдoвый зaмoк
        case EFF_CUBE2D:              cube2dRoutine();                    break;  // (68U) Kyбик Pyбикa
        case EFF_SIMPLE_RAIN:         simpleRain();                       break;  // (69U) Tyчкa в бaнкe
        case EFF_STORMY_RAIN:         stormyRain();                       break;  // (70U) Гроза в банке
        case EFF_COLOR_RAIN:          coloredRain();                      break;  // (71U) Ocaдки
        case EFF_RAIN:                RainRoutine();                      break;  // (72U) Paзнoцвeтный дoждь
        case EFF_SNOW:                snowRoutine();                      break;  // (73U) Cнeгoпaд
        case EFF_STARFALL:            stormRoutine2();                    break;  // (74U) 3вeздoпaд / Meтeль
        case EFF_LEAPERS:             LeapersRoutine();                   break;  // (75U) Пpыгyны
        case EFF_LIGHTERS:            lightersRoutine();                  break;  // (76U) Cвeтлячки
        case EFF_LIGHTER_TRACES:      ballsRoutine();                     break;  // (77U) Cвeтлячки co шлeйфoм
        case EFF_LUMENJER:            lumenjerRoutine();                  break;  // (78U) Люмeньep
        case EFF_PAINTBALL:           lightBallsRoutine();                break;  // (79U) Пeйнтбoл
        case EFF_RAINBOW_VER:         rainbowRoutine();                   break;  // (80U) Paдyгa
        case EFF_SOFT_BREATH:       breathingRoutine();            break;  // (81U) Дыхание
        case EFF_SOFT_CANDLE:       candleRoutine();               break;  // (82U) Свеча
        case EFF_SOFT_SUNSET:       sunsetRoutine();               break;  // (83U) Закат
        case EFF_SOFT_FIREWORKS:    softFireworksRoutine();        break;  // (84U) Мягкий салют
        case EFF_SOFT_GALAXY:       galaxyRoutine();               break;  // (85U) Галактика
        case EFF_SOFT_JELLY:        jellyfishRoutine();            break;  // (86U) Медузы
        case EFF_CLOCK:               clockRoutine();                     break;  // (87U) Чacы
        case EFF_TEXT:                text_running();                     break;  // (88U) Бeгyщaя cтpoкa

      }
      #ifdef WARNING_IF_NO_TIME_ON_EFFECTS_TOO
        if (!timeSynched)
          noTimeWarning();
      #endif
      if (!fading) FastLED.show();                          // во время перехода кадр показывает powerFadeTick() со своей яркостью
    }
    if (fading)
      powerFadeTick();
    #ifdef WARNING_IF_NO_TIME
    else if (!timeSynched && !ONflag && !((uint8_t)millis())){
      noTimeWarningShow();
    }
    #endif
  }
}

void changePower()
{
  powerFadeAt = millis();                                   // разгорается или гаснет плавно в effectsTick()
  if (!powerFading())                                       // перехода нет (например, после рассвета будильника): сразу как раньше
  {
    if (ONflag)
      FastLED.setBrightness(modes[currentMode].Brightness);
    else
      FastLED.clear();
    FastLED.show();
  }

  #if defined(MOSFET_PIN) && defined(MOSFET_LEVEL)          // установка сигнала в пин, управляющий MOSFET транзистором, соответственно состоянию вкл/выкл матрицы
  digitalWrite(MOSFET_PIN, ONflag ? MOSFET_LEVEL : !MOSFET_LEVEL);
  #endif

  TimerManager::TimerRunning = false;
  TimerManager::TimerHasFired = false;
  TimerManager::TimeToFire = 0ULL;
  #ifdef AUTOMATIC_OFF_TIME      
    if (ONflag){
      TimerManager::TimerRunning = true;
      TimerManager::TimeToFire = millis() + AUTOMATIC_OFF_TIME;
    }
  #endif    
  
  if (FavoritesManager::UseSavedFavoritesRunning == 0U)     // если выбрана опция Сохранять состояние (вкл/выкл) "избранного", то ни выключение модуля, ни выключение матрицы не сбрасывают текущее состояние (вкл/выкл) "избранного"
  {
      FavoritesManager::TurnFavoritesOff();
  }

  #if (USE_MQTT)
  if (espMode == 1U)
  {
    MqttManager::needToPublish = true;
  }
  #endif
}

#ifdef WARNING_IF_NO_TIME
void noTimeWarning(){
  for (uint8_t i = 0; i < WIDTH; i++) leds[XY(i, 0U)] = CRGB::Black;
  uint8_t z = millis() / 1000U;
  #ifdef USE_NTP
    leds[XY(z % WIDTH , 0U)] = wifiSetupMode ? CRGB::Yellow : (espMode ? CRGB::Red : CRGB::Blue); // если при включенном NTP время не получено, будем красным цветом мигать
    leds[XY((z + WIDTH / 2U) % WIDTH , 0U)] = wifiSetupMode ? CRGB::Yellow : (espMode ? CRGB::Red : CRGB::Blue);
  #else  
    leds[XY(z % WIDTH , 0U)] = wifiSetupMode ? CRGB::Yellow : (espMode ? CRGB::Yellow : CRGB::Blue); // иначе скромно жёлтым - нормальная ситуация при отсутствии NTP
    leds[XY((z + WIDTH / 2U) % WIDTH , 0U)] = wifiSetupMode ? CRGB::Yellow : (espMode ? CRGB::Yellow : CRGB::Blue);
  #endif //USE_NTP
}
void noTimeWarningShow(){
  noTimeWarning();
  FastLED.setBrightness(WARNING_IF_NO_TIME);
  FastLED.show();
}
void noTimeClear(){
  if (!timeSynched){ 
    for (uint8_t i = 0; i < WIDTH; i++) 
       leds[XY(i, 0U)] = CRGB::Black; 
    FastLED.show();
  }
}
#endif //WARNING_IF_NO_TIME
