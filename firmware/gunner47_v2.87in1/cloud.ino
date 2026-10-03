// Google Home через облачный посредник (cloud/ в репозитории).
// Адрес Worker и токен лампы задаются из приложения командой CLOUD_SET и хранятся в EEPROM (EEPROM_CLOUD_ADDRESS).
// Лампа раз в CLOUD_POLL_INTERVAL отправляет строку состояния "CURR ..." и выполняет команды из ответа, по одной на строку.
//
// Команды (по UDP, проходят проверку пароля AuthManager):
//   CLOUD_SET <https://адрес> <токен>  -> "CLOUD_OK" | "CLOUD_BAD"
//   CLOUD_OFF                          -> "CLOUD_OK"
//   CLOUD_GET                          -> "CLOUD <настроено 0/1> <код последнего ответа облака> <адрес>"
#ifdef USE_CLOUD

#include <ESP8266HTTPClient.h>
#include <WiFiClientSecureBearSSL.h>

#define CLOUD_MAGIC      (0xC1)
#define CLOUD_URL_MAX    (100U)
#define CLOUD_TOKEN_MAX  (65U)
// Путь до Cloudflare у провайдера ненадёжный: в одном соединении 4-й запрос уходит и ответа не получает никогда
// (с ESP8266 по HTTPS и с компьютера по HTTP; в домашней сети тот же код работает без сбоев). Поэтому соединение
// заменяется новым после 3 запросов. Новое рукопожатие держит лампу ~0,8 с (возобновить сессию нельзя:
// Cloudflare в TLS 1.2 возобновляет только по билетам, а BearSSL их не поддерживает).
#define CLOUD_REQUESTS_PER_CONN (3U)
#define CLOUD_TIMEOUT_FIRST     (5000U)                     // первый запрос в соединении: может ждать запуска хранилища Cloudflare
#define CLOUD_TIMEOUT_NEXT      (1500U)                     // остальные: обычный ответ приходит за 0,1-0,3 с; пока ждём, лампа не отвечает

static char cloudUrl[CLOUD_URL_MAX] = "";
static char cloudToken[CLOUD_TOKEN_MAX] = "";
static BearSSL::WiFiClientSecure *cloudClient = nullptr;
static HTTPClient cloudHttp;
static uint32_t cloudLastPoll = 0;
static uint8_t cloudFails = 0;
static uint8_t cloudConnRequests = 0;                       // сколько запросов уже прошло по текущему соединению
static int16_t cloudLastCode = 0;

void cloudInit()
{
  if (EEPROM.read(EEPROM_CLOUD_ADDRESS) != CLOUD_MAGIC) return;
  for (uint8_t i = 0; i < CLOUD_URL_MAX; i++) cloudUrl[i] = EEPROM.read(EEPROM_CLOUD_ADDRESS + 1U + i);
  for (uint8_t i = 0; i < CLOUD_TOKEN_MAX; i++) cloudToken[i] = EEPROM.read(EEPROM_CLOUD_ADDRESS + 1U + CLOUD_URL_MAX + i);
  cloudUrl[CLOUD_URL_MAX - 1U] = '\0';
  cloudToken[CLOUD_TOKEN_MAX - 1U] = '\0';
  if (strncmp_P(cloudUrl, PSTR("https://"), 8) != 0) cloudUrl[0] = '\0';
}

// закрывает соединение и освобождает буферы TLS (~9 КБ)
static void cloudDrop()
{
  cloudHttp.end();
  delete cloudClient;
  cloudClient = nullptr;
  cloudConnRequests = 0;
}

static void cloudSave(bool enabled)
{
  EEPROM.write(EEPROM_CLOUD_ADDRESS, enabled ? CLOUD_MAGIC : 0U);
  for (uint8_t i = 0; i < CLOUD_URL_MAX; i++) EEPROM.write(EEPROM_CLOUD_ADDRESS + 1U + i, enabled ? cloudUrl[i] : 0);
  for (uint8_t i = 0; i < CLOUD_TOKEN_MAX; i++) EEPROM.write(EEPROM_CLOUD_ADDRESS + 1U + CLOUD_URL_MAX + i, enabled ? cloudToken[i] : 0);
  EEPROM.commit();
  cloudDrop();
  cloudFails = 0;
  cloudLastCode = 0;
}

// разбирает CLOUD_*, ответ записывает в тот же буфер
void cloudCommand(char *buf)
{
  if (!strncmp_P(buf, PSTR("CLOUD_SET "), 10))
  {
    char *url = buf + 10;
    char *space = strchr(url, ' ');
    if (!space) { strcpy_P(buf, PSTR("CLOUD_BAD")); return; }
    *space = '\0';
    char *token = space + 1;
    size_t tl = strcspn(token, " \r\n");
    token[tl] = '\0';
    size_t ul = strlen(url);
    while (ul > 0 && url[ul - 1] == '/') url[--ul] = '\0';  // без "/" в конце
    if (strncmp_P(url, PSTR("https://"), 8) != 0 || ul < 12 || ul >= CLOUD_URL_MAX || tl < 8 || tl >= CLOUD_TOKEN_MAX)
    {
      strcpy_P(buf, PSTR("CLOUD_BAD"));
      return;
    }
    memset(cloudUrl, 0, sizeof(cloudUrl));
    memset(cloudToken, 0, sizeof(cloudToken));
    strcpy(cloudUrl, url);
    strcpy(cloudToken, token);
    cloudSave(true);
    cloudLastPoll = 0;
    strcpy_P(buf, PSTR("CLOUD_OK"));
  }
  else if (!strncmp_P(buf, PSTR("CLOUD_OFF"), 9))
  {
    cloudUrl[0] = '\0';
    cloudToken[0] = '\0';
    cloudSave(false);
    strcpy_P(buf, PSTR("CLOUD_OK"));
  }
  else
  {
    snprintf_P(buf, MAX_UDP_BUFFER_SIZE, PSTR("CLOUD %u %d %s"), cloudUrl[0] ? 1U : 0U, cloudLastCode, cloudUrl);
  }
}

// из облака принимаются только команды управления светом - без пароля, сброса настроек и смены режима сети
static bool cloudCommandAllowed(const char *cmd)
{
  return !strncmp_P(cmd, PSTR("P_ON"), 4) || !strncmp_P(cmd, PSTR("P_OFF"), 5) || !strncmp_P(cmd, PSTR("BRI"), 3) ||
         !strncmp_P(cmd, PSTR("EFF"), 3) || !strncmp_P(cmd, PSTR("SCA"), 3) || !strncmp_P(cmd, PSTR("SPD"), 3);
}

void cloudTick()
{
  if (!cloudUrl[0] || espMode != 1U || WiFi.status() != WL_CONNECTED) return;
  // одиночный сбой - обычное дело, повторяем сразу; облако недоступно подряд - спрашиваем реже:
  // неудачное рукопожатие держит лампу до 15 с (таймаут TLS в ядре)
  uint32_t interval = cloudFails <= 1U ? CLOUD_POLL_INTERVAL : cloudFails == 2U ? 10000UL : cloudFails == 3U ? 30000UL : 60000UL;
  if (cloudLastPoll != 0 && millis() - cloudLastPoll < interval) return;
  cloudLastPoll = millis() | 1U;

  if (!cloudClient)
  {
    cloudClient = new BearSSL::WiFiClientSecure();
    cloudClient->setInsecure();                             // сертификат не проверяется: команды защищены токеном, но не от подмены сервера в сети
    // приёмный буфер должен вместить самую большую TLS-запись сервера (у Cloudflare это сертификат, ~3,5 КБ);
    // 16 КБ оставляли лампе 2-4 КБ памяти: сеть переставала принимать пакеты, рукопожатие висело 15 с, лампа падала
    cloudClient->setBufferSizes(5120, 512);
    cloudHttp.setReuse(true);                               // держим соединение открытым, чтобы не повторять рукопожатие
  }

  char state[MAX_UDP_BUFFER_SIZE];
  sendCurrent(state);

  String url = String(cloudUrl) + F("/lamp/poll");
  if (!cloudHttp.begin(*cloudClient, url))
  {
    cloudLastCode = -100;
    cloudDrop();
    if (cloudFails < 255U) cloudFails++;
    return;
  }
  cloudHttp.setTimeout(cloudConnRequests == 0U ? CLOUD_TIMEOUT_FIRST : CLOUD_TIMEOUT_NEXT);
  cloudHttp.addHeader(F("Authorization"), String(F("Bearer ")) + cloudToken);
  cloudHttp.addHeader(F("Content-Type"), F("text/plain"));
  int code = cloudHttp.POST((uint8_t *)state, strlen(state));
  cloudLastCode = code;
  if (code != 200)
  {
    #ifdef GENERAL_DEBUG
    LOG.printf_P(PSTR("Облако: ошибка %d\n"), code);
    #endif
    cloudDrop();                                            // после ошибки начинаем с чистого соединения и освобождаем память
    if (cloudFails < 255U) cloudFails++;
    return;
  }
  cloudFails = 0;
  String body = cloudHttp.getString();
  cloudHttp.end();
  if (++cloudConnRequests >= CLOUD_REQUESTS_PER_CONN) cloudDrop();

  int start = 0;
  while (start < (int)body.length())
  {
    int nl = body.indexOf('\n', start);
    if (nl < 0) nl = body.length();
    String cmd = body.substring(start, nl);
    start = nl + 1;
    cmd.trim();
    if (cmd.length() == 0 || cmd.length() >= MAX_UDP_BUFFER_SIZE) continue;

    char in[MAX_UDP_BUFFER_SIZE], out[MAX_UDP_BUFFER_SIZE];
    cmd.toCharArray(in, sizeof(in));
    if (!cloudCommandAllowed(in)) continue;
    #ifdef GENERAL_DEBUG
    LOG.printf_P(PSTR("Облако: команда %s\n"), in);
    #endif
    processInputBuffer(in, out, false);
  }
}

#endif // USE_CLOUD
