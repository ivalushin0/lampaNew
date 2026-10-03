// Подключение к Wi-Fi и режим настройки (вместо WiFiManager).
//
// espMode 1 (клиент Wi-Fi): лампа подключается к сохранённой сети. Если сеть не сохранена или подключиться
//   не удалось за ESP_CONN_TIMEOUT секунд, лампа поднимает точку доступа AP_NAME (пароль AP_PASS, адрес 192.168.4.1)
//   и ждёт настройки из приложения. Лампа при этом работает: эффекты, кнопка и команды приложения доступны.
//   Раз в WIFI_RETRY_INTERVAL лампа снова пробует сохранённую сеть (если к точке доступа никто не подключён),
//   чтобы после отключения света сама вернуться к роутеру.
// espMode 0 (точка доступа): лампа всегда работает своей сетью, без роутера.
//
// Команды (UDP, проходят проверку пароля AuthManager):
//   WIFI_SCAN                 -> "WIFI_SCAN <количество>"               поиск сетей (около 2 секунд)
//   WIFI_ITEM <n>             -> "WIFI_ITEM <n> <rssi> <0/1 пароль> <имя сети>"
//   WIFI_SET <имя>\t<пароль>  -> "WIFI_OK" | "WIFI_BAD"                  подключиться и запомнить сеть
//   WIFI_STATUS               -> "WIFI_STATUS <espMode> <настройка 0/1> <этап> <ip> <имя сети>"
//                                 этап: 0 - сеть не задана, 1 - подключение, 2 - подключено, 3 - неверный пароль, 4 - сеть не найдена / ошибка
//   FACTORY_RESET             -> "RESET_OK"                              полный сброс: Wi-Fi, пароль лампы, облако, будильники, настройки эффектов
//
// Запасной способ без приложения: в режиме настройки страница http://192.168.4.1 со списком сетей.

#define WIFI_RETRY_INTERVAL   (5UL * 60UL * 1000UL)          // как часто в режиме настройки пробовать сохранённую сеть
#define WIFI_RETRY_DURATION   (20UL * 1000UL)                // сколько ждать подключения при такой попытке

// wifiSetupMode (поднята точка доступа для настройки) объявлен в основном файле - он нужен и индикации в effectTicker.ino
static ESP8266WebServer *wifiWeb = nullptr;
static int8_t wifiScanCount = -1;
static bool wifiJoinRequested = false;                      // сеть задана из приложения или со страницы - ждём подключения
static uint32_t wifiRestartAt = 0;                          // перезагрузка в обычный режим после успешной настройки
static uint32_t wifiRetryAt = 0;
static uint32_t wifiResetAt = 0;

static void wifiStartAP()
{
  WiFi.softAPConfig(IPAddress(AP_STATIC_IP[0], AP_STATIC_IP[1], AP_STATIC_IP[2], AP_STATIC_IP[3]),
                    IPAddress(AP_STATIC_IP[0], AP_STATIC_IP[1], AP_STATIC_IP[2], AP_STATIC_IP[3]),
                    IPAddress(255, 255, 255, 0));
  WiFi.softAP(AP_NAME, AP_PASS);
  LOG.printf_P(PSTR("Точка доступа %s, адрес %s\n"), AP_NAME, WiFi.softAPIP().toString().c_str());
}

static bool wifiWaitConnected(uint32_t timeoutMs)
{
  uint32_t start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < timeoutMs)
  {
    delay(100);
    ESP.wdtFeed();
  }
  return WiFi.status() == WL_CONNECTED;
}

static void wifiWebSetup();

void wifiSetup()
{
  WiFi.persistent(true);                                    // имя сети и пароль хранятся во флеше модуля
  WiFi.setAutoReconnect(true);
  // лампа питается от сети: без экономии энергии. В режиме modem sleep модуль принимал пакеты с опозданием
  // или терял их - ответы облака не приходили (обрыв через 5 с), UDP-команды отвечали с задержкой до секунды
  WiFi.setSleepMode(WIFI_NONE_SLEEP);

  if (espMode == 0U)                                       // всегда точка доступа
  {
    WiFi.mode(WIFI_AP);
    wifiStartAP();
    return;
  }

  if (WiFi.SSID().length())
  {
    LOG.printf_P(PSTR("Подключение к Wi-Fi сети %s\n"), WiFi.SSID().c_str());
    #ifdef RUNUP_PAUSE
    for (uint8_t i = 0; i < RUNUP_PAUSE; i++) { delay(1000); ESP.wdtFeed(); }
    #endif
    WiFi.mode(WIFI_STA);
    if (sizeof(STA_STATIC_IP))
      WiFi.config(IPAddress(STA_STATIC_IP[0], STA_STATIC_IP[1], STA_STATIC_IP[2], STA_STATIC_IP[3]),
                  IPAddress(STA_STATIC_IP[0], STA_STATIC_IP[1], STA_STATIC_IP[2], 1),
                  IPAddress(255, 255, 255, 0));
    WiFi.begin();
    if (wifiWaitConnected(ESP_CONN_TIMEOUT * 1000UL))
    {
      LOG.printf_P(PSTR("Подключено, IP адрес: %s\n"), WiFi.localIP().toString().c_str());
      return;
    }
    LOG.println(F("Не удалось подключиться к сохранённой сети"));
  }

  // сеть не задана или недоступна - режим настройки
  wifiSetupMode = true;
  WiFi.disconnect(false);                                   // прекращаем попытки, но не забываем сеть
  WiFi.mode(WIFI_AP_STA);
  wifiStartAP();
  wifiWebSetup();
  wifiRetryAt = millis() + WIFI_RETRY_INTERVAL;
  showWarning(CRGB::Yellow, 1000U, 500U);                   // мигание жёлтым - лампа ждёт настройки Wi-Fi
}

void wifiTick()
{
  if (wifiWeb) wifiWeb->handleClient();

  if (wifiResetAt && (int32_t)(millis() - wifiResetAt) >= 0)
  {
    ESP.restart();
  }

  if (wifiRestartAt && (int32_t)(millis() - wifiRestartAt) >= 0)
  {
    LOG.println(F("Wi-Fi настроен, перезагрузка в режим клиента"));
    ESP.restart();
  }

  if (!wifiSetupMode) return;

  // после настройки (или фоновой попытки) лампа подключилась к роутеру
  if (WiFi.status() == WL_CONNECTED && !wifiRestartAt)
  {
    if (espMode != 1U)
    {
      espMode = 1U;
      EepromManager::SaveEspMode(&espMode);
    }
    wifiRestartAt = millis() + 15000UL;                     // даём приложению 15 секунд узнать новый IP адрес лампы
    return;
  }

  // фоновая попытка вернуться к сохранённой сети (например, после отключения света роутер загрузился позже лампы)
  if (!wifiJoinRequested && WiFi.SSID().length() && WiFi.softAPgetStationNum() == 0 && (int32_t)(millis() - wifiRetryAt) >= 0)
  {
    wifiRetryAt = millis() + WIFI_RETRY_INTERVAL;
    WiFi.begin();
    if (!wifiWaitConnected(WIFI_RETRY_DURATION)) WiFi.disconnect(false);
  }
}

static void wifiJoin(const char *ssid, const char *pass)
{
  WiFi.persistent(true);
  WiFi.mode(WIFI_AP_STA);                                   // точка доступа остаётся, чтобы приложение увидело результат
  if (!wifiSetupMode)
  {
    wifiSetupMode = true;
    wifiStartAP();
  }
  WiFi.begin(ssid, pass);
  wifiJoinRequested = true;
}

static uint8_t wifiStage()
{
  if (WiFi.status() == WL_CONNECTED) return 2U;
  switch (wifi_station_get_connect_status())              // статус SDK различает неверный пароль, WiFi.status() в ядре 2.7.4 - нет
  {
    case STATION_WRONG_PASSWORD: return 3U;
    case STATION_NO_AP_FOUND:
    case STATION_CONNECT_FAIL:   return 4U;
    default:                     return (wifiJoinRequested || WiFi.SSID().length()) ? 1U : 0U;
  }
}

void factoryReset()
{
  LOG.println(F("Полный сброс лампы"));
  EEPROM.write(EEPROM_FIRST_RUN_ADDRESS, 0U);               // при следующем старте все настройки будут записаны заново (пароль и облако тоже)
  EEPROM.commit();
  WiFi.disconnect(true);                                    // забыть сеть Wi-Fi
  ESP.eraseConfig();
}

// разбирает WIFI_* и FACTORY_RESET, ответ записывает в тот же буфер
void wifiCommand(char *buf)
{
  if (!strncmp_P(buf, PSTR("WIFI_SCAN"), 9))
  {
    WiFi.scanDelete();
    wifiScanCount = WiFi.scanNetworks(false, false);
    if (wifiScanCount < 0) wifiScanCount = 0;
    snprintf_P(buf, MAX_UDP_BUFFER_SIZE, PSTR("WIFI_SCAN %d"), wifiScanCount);
  }
  else if (!strncmp_P(buf, PSTR("WIFI_ITEM "), 10))
  {
    int n = atoi(buf + 10);
    if (n < 0 || n >= wifiScanCount)
    {
      strcpy_P(buf, PSTR("WIFI_ITEM -1"));
      return;
    }
    String ssid = WiFi.SSID(n);
    snprintf_P(buf, MAX_UDP_BUFFER_SIZE, PSTR("WIFI_ITEM %d %d %u %s"), n, WiFi.RSSI(n), WiFi.encryptionType(n) == ENC_TYPE_NONE ? 0U : 1U, ssid.c_str());
  }
  else if (!strncmp_P(buf, PSTR("WIFI_SET "), 9))
  {
    char *ssid = buf + 9;
    char *tab = strchr(ssid, '\t');
    char *pass = (char *)"";
    if (tab)
    {
      *tab = '\0';
      pass = tab + 1;
    }
    size_t sl = strlen(ssid), pl = strlen(pass);
    if (sl == 0 || sl > 32 || pl > 64 || (pl > 0 && pl < 8))
    {
      strcpy_P(buf, PSTR("WIFI_BAD"));
      return;
    }
    char s[33], p[65];
    strcpy(s, ssid);
    strcpy(p, pass);
    wifiJoin(s, p);
    strcpy_P(buf, PSTR("WIFI_OK"));
  }
  else if (!strncmp_P(buf, PSTR("WIFI_STATUS"), 11))
  {
    IPAddress ip = WiFi.status() == WL_CONNECTED ? WiFi.localIP() : WiFi.softAPIP();
    snprintf_P(buf, MAX_UDP_BUFFER_SIZE, PSTR("WIFI_STATUS %u %u %u %s %s"), espMode, wifiSetupMode ? 1U : 0U, wifiStage(),
               ip.toString().c_str(), WiFi.SSID().c_str());
  }
  else if (!strncmp_P(buf, PSTR("FACTORY_RESET"), 13))
  {
    factoryReset();
    wifiResetAt = millis() + 1000UL;                        // перезагрузка после отправки ответа
    strcpy_P(buf, PSTR("RESET_OK"));
  }
  else
  {
    buf[0] = '\0';
  }
}

// ------------------------------------------------------------------ запасная страница настройки в браузере

static String wifiHtmlEscape(const String &s)
{
  String r;
  for (size_t i = 0; i < s.length(); i++)
  {
    char c = s[i];
    if (c == '<') r += F("&lt;");
    else if (c == '>') r += F("&gt;");
    else if (c == '&') r += F("&amp;");
    else if (c == '"') r += F("&quot;");
    else r += c;
  }
  return r;
}

static void wifiWebSetup()
{
  if (wifiWeb) return;
  wifiWeb = new ESP8266WebServer(ESP_HTTP_PORT);
  wifiWeb->on("/", HTTP_GET, []() {
    if (wifiScanCount < 0) wifiScanCount = WiFi.scanNetworks(false, false);
    String page = F("<!doctype html><html lang=ru><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'>"
                    "<title>Лампа</title><style>body{font:16px system-ui;background:#15110f;color:#f6ece6;margin:0;padding:20px}"
                    "form{max-width:420px;margin:auto;display:grid;gap:12px}select,input,button{font:inherit;padding:12px;border-radius:12px;border:1px solid #3a2f2a;background:#221b18;color:inherit}"
                    "button{background:#ff9a5c;color:#2b1306;border:0;font-weight:700}</style>"
                    "<form method=post action=/save><h2>Подключить лампу к Wi-Fi</h2><label for=s>Сеть</label><select id=s name=s>");
    for (int8_t i = 0; i < wifiScanCount; i++)
    {
      String ssid = wifiHtmlEscape(WiFi.SSID(i));
      page += F("<option value=\"");
      page += ssid;
      page += F("\">");
      page += ssid;
      page += F(" (");
      page += WiFi.RSSI(i);
      page += F(" дБм)</option>");
    }
    page += F("</select><label for=m>или имя сети вручную</label><input id=m name=m>"
              "<label for=p>Пароль</label><input id=p name=p type=password>"
              "<button type=submit>Подключить</button><a href=/ style=color:#ff9a5c>Обновить список</a></form></html>");
    wifiScanCount = -1;                                     // при следующем открытии - новый поиск
    wifiWeb->send(200, F("text/html; charset=utf-8"), page);
  });
  wifiWeb->on("/save", HTTP_POST, []() {
    String ssid = wifiWeb->arg("m").length() ? wifiWeb->arg("m") : wifiWeb->arg("s");
    String pass = wifiWeb->arg("p");
    if (ssid.length() == 0 || ssid.length() > 32 || pass.length() > 64 || (pass.length() > 0 && pass.length() < 8))
    {
      wifiWeb->send(400, F("text/html; charset=utf-8"), F("<meta charset=utf-8>Проверьте имя сети и пароль (пароль от 8 символов). <a href=/>Назад</a>"));
      return;
    }
    wifiWeb->send(200, F("text/html; charset=utf-8"),
                  F("<meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'>"
                    "<body style='font:16px system-ui;background:#15110f;color:#f6ece6;padding:20px'>"
                    "<h2>Подключаюсь...</h2><p>Если пароль верный, через несколько секунд лампа перезагрузится и подключится к вашей сети. "
                    "Верните телефон в домашний Wi-Fi и найдите лампу в приложении.</p>"
                    "<p>Если лампа мигнёт жёлтым и сеть LedLamp снова появится - пароль не подошёл, откройте эту страницу ещё раз.</p>"));
    wifiJoin(ssid.c_str(), pass.c_str());
  });
  wifiWeb->onNotFound([]() {                                // телефоны проверяют интернет по своим адресам - отправляем на страницу настройки
    wifiWeb->sendHeader(F("Location"), String(F("http://")) + WiFi.softAPIP().toString() + F("/"), true);
    wifiWeb->send(302, F("text/plain"), "");
  });
  wifiWeb->begin();
}
