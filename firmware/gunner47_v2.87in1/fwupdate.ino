// Обновление прошивки из приложения по домашней сети (вместо старого ArduinoOTA, которому нужен компьютер).
//
// 1. Приложение отправляет по UDP "FWUPD_BEGIN <md5 прошивки>" (команда проходит проверку пароля AuthManager).
//    Лампа отвечает "FWUPD_READY <порт> <одноразовый ключ>" и на FWUPD_WINDOW_MS открывает HTTP-приём.
// 2. Приложение отправляет файл: POST http://<лампа>:<порт>/update?key=<ключ>&size=<байт> (multipart, поле "firmware").
// 3. Лампа пишет прошивку во флеш, сверяет MD5 и перезагружается. Ответ: "OK" или "ERROR <причина>".
// Пока идёт приём, лампа светится тусклым синим и заполняет полосу прогресса.

#define FWUPD_PORT       (8080U)
#define FWUPD_WINDOW_MS  (120000UL)                          // сколько ждать загрузки после FWUPD_BEGIN

static ESP8266WebServer *fwWeb = nullptr;
static uint32_t fwDeadline = 0;
static uint32_t fwRestartAt = 0;
static char fwKey[17] = "";
static char fwMd5[33] = "";
static bool fwKeyOk = false;
static uint32_t fwTotal = 0;                                // размер файла (приложение передаёт ?size=) - для полосы прогресса
static String fwError;

static void fwProgress(size_t written, size_t total)
{
  if (total == 0) return;
  uint16_t lit = (uint32_t)written * NUM_LEDS / total;
  for (uint16_t i = 0; i < NUM_LEDS; i++) leds[i] = i < lit ? CRGB(0, 40, 120) : CRGB(0, 0, 8);
  FastLED.setBrightness(40);
  FastLED.show();
}

static void fwStop()
{
  if (fwWeb)
  {
    fwWeb->stop();
    delete fwWeb;
    fwWeb = nullptr;
  }
  fwKey[0] = '\0';
}

static void fwStart()
{
  if (fwWeb) return;
  fwWeb = new ESP8266WebServer(FWUPD_PORT);
  fwWeb->on("/update", HTTP_POST,
    []() {                                                  // загрузка закончена
      bool ok = fwKeyOk && fwError.length() == 0 && !Update.hasError();
      fwWeb->send(ok ? 200 : 400, F("text/plain"), ok ? String(F("OK")) : String(F("ERROR ")) + (fwError.length() ? fwError : String(Update.getError())));
      if (ok)
      {
        LOG.println(F("Прошивка обновлена, перезагрузка"));
        fwRestartAt = millis() + 1000UL;
      }
      else
      {
        loadingFlag = true;                                 // вернуть эффект после полосы прогресса
      }
    },
    []() {                                                  // очередной кусок файла
      HTTPUpload &up = fwWeb->upload();
      if (up.status == UPLOAD_FILE_START)
      {
        fwError = "";
        fwKeyOk = fwKey[0] && fwWeb->arg(F("key")) == fwKey;
        if (!fwKeyOk) { fwError = F("bad key"); return; }
        uint32_t maxSpace = (ESP.getFreeSketchSpace() - 0x1000) & 0xFFFFF000;
        if (!Update.begin(maxSpace)) { fwError = F("no space"); return; }
        Update.setMD5(fwMd5);
        fwTotal = fwWeb->arg(F("size")).toInt();
        fwProgress(0, 1);
      }
      else if (up.status == UPLOAD_FILE_WRITE)
      {
        if (!fwKeyOk || fwError.length()) return;
        if (Update.write(up.buf, up.currentSize) != up.currentSize) fwError = F("write failed");
        else fwProgress(up.totalSize, fwTotal > up.totalSize ? fwTotal : up.totalSize + 1);
        ESP.wdtFeed();
      }
      else if (up.status == UPLOAD_FILE_END)
      {
        if (!fwKeyOk || fwError.length()) return;
        if (!Update.end(true)) fwError = F("verify failed (md5)");
      }
      else if (up.status == UPLOAD_FILE_ABORTED)
      {
        Update.end();
        fwError = F("aborted");
      }
    });
  fwWeb->begin();
}

// "FWUPD_BEGIN <md5>" -> "FWUPD_READY <порт> <ключ>" | "FWUPD_BAD"
void fwCommand(char *buf)
{
  char *md5 = buf + 11;
  while (*md5 == ' ') md5++;
  if (strlen(md5) < 32 || (WiFi.status() != WL_CONNECTED && !wifiSetupMode))
  {
    strcpy_P(buf, PSTR("FWUPD_BAD"));
    return;
  }
  memcpy(fwMd5, md5, 32);
  fwMd5[32] = '\0';
  for (uint8_t i = 0; i < 16; i++) fwKey[i] = "0123456789abcdef"[RANDOM_REG32 & 0x0F];
  fwKey[16] = '\0';
  fwKeyOk = false;
  fwStart();
  fwDeadline = millis() + FWUPD_WINDOW_MS;
  snprintf_P(buf, MAX_UDP_BUFFER_SIZE, PSTR("FWUPD_READY %u %s"), FWUPD_PORT, fwKey);
}

void fwTick()
{
  if (fwRestartAt && (int32_t)(millis() - fwRestartAt) >= 0) ESP.restart();
  if (!fwWeb) return;
  fwWeb->handleClient();
  if (!Update.isRunning() && (int32_t)(millis() - fwDeadline) >= 0 && !fwRestartAt) fwStop();
}
