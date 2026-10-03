// Google Home через облачный посредник (cloud/ в репозитории).
// Адрес Worker и токен лампы задаются из приложения командой CLOUD_SET и хранятся в EEPROM (EEPROM_CLOUD_ADDRESS).
// Лампа раз в CLOUD_POLL_INTERVAL отправляет строку состояния "CURR ..." и выполняет команды из ответа, по одной на строку.
//
// Команды (по UDP, проходят проверку пароля AuthManager):
//   CLOUD_SET <https://адрес> <токен>  -> "CLOUD_OK" | "CLOUD_BAD"
//   CLOUD_OFF                          -> "CLOUD_OK"
//   CLOUD_GET                          -> "CLOUD <настроено 0/1> <код последнего ответа облака> <адрес>"
//
// Пока лампа ждёт сеть, эффект не рисуется. Поэтому запрос уходит одной записью без ожидания подтверждения
// от сервера, а ответ читается по кусочку в следующих проходах loop(), не останавливая анимацию.
// Останавливает её только новое TLS-рукопожатие (~0,8 с, в основном вычисления ключей).
#ifdef USE_CLOUD

#include <WiFiClientSecureBearSSL.h>

#define CLOUD_MAGIC      (0xC1)
#define CLOUD_URL_MAX    (100U)
#define CLOUD_TOKEN_MAX  (65U)
// Путь до Cloudflare у провайдера ненадёжный: соединение перестаёт доставлять ответы примерно через 10-12 с
// (с ESP8266 по HTTPS и с компьютера по HTTP; в домашней сети тот же код работает без сбоев). При опросе раз в 3 с
// проходят 4 запроса, 5-й ответа не получает никогда. Поэтому соединение заменяется новым после
// CLOUD_REQUESTS_PER_CONN запросов (возобновить сессию нельзя: Cloudflare в TLS 1.2 возобновляет только
// по билетам, а BearSSL их не поддерживает).
#define CLOUD_REQUESTS_PER_CONN (4U)
#define CLOUD_TIMEOUT_FIRST     (5000U)                     // первый запрос в соединении: может ждать запуска хранилища Cloudflare
#define CLOUD_TIMEOUT_NEXT      (1500U)                     // остальные: обычный ответ приходит за 0,1-0,3 с
#define CLOUD_BODY_MAX          (256U)                      // ответ - несколько коротких команд

// После записи ядро ждёт подтверждения от сервера (до 300 мс, обычно столько, сколько сервер готовит ответ),
// и всё это время лампа стоит. Здесь запись только передаёт данные в сеть, подтверждения никто не ждёт.
class CloudTlsClient : public BearSSL::WiFiClientSecure
{
  public:
    void flush() override { (void)BearSSL::WiFiClientSecure::flush(1U); }
};

enum CloudStage : uint8_t { CLOUD_IDLE, CLOUD_STATUS, CLOUD_HEADERS, CLOUD_BODY };

static char cloudUrl[CLOUD_URL_MAX] = "";
static char cloudToken[CLOUD_TOKEN_MAX] = "";
static CloudTlsClient *cloudClient = nullptr;
static uint32_t cloudLastPoll = 0;
static uint8_t cloudFails = 0;
static uint8_t cloudConnRequests = 0;                       // сколько запросов уже прошло по текущему соединению
static int16_t cloudLastCode = 0;

// разбор ответа по мере прихода
static CloudStage cloudStage = CLOUD_IDLE;
static uint32_t cloudSentAt = 0;
static char cloudLine[96];                                  // строка заголовка; длинные строки обрезаются - нужны только код и длина
static uint8_t cloudLineLen = 0;
static int16_t cloudCode = 0;
static int16_t cloudLength = -1;
static char cloudBody[CLOUD_BODY_MAX];
static uint16_t cloudBodyLen = 0;                           // сколько байт тела пришло (сохраняется не больше CLOUD_BODY_MAX - 1)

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
  if (cloudClient) cloudClient->stop();
  delete cloudClient;
  cloudClient = nullptr;
  cloudConnRequests = 0;
  cloudStage = CLOUD_IDLE;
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

static void cloudFail(int16_t code)
{
  cloudLastCode = code;
  #ifdef GENERAL_DEBUG
  LOG.printf_P(PSTR("Облако: ошибка %d\n"), code);
  #endif
  cloudDrop();                                              // после ошибки начинаем с чистого соединения и освобождаем память
  if (cloudFails < 255U) cloudFails++;
}

// выполняет команды из тела ответа, по одной на строку
static void cloudRunCommands()
{
  cloudBody[cloudBodyLen] = '\0';
  char *line = cloudBody;
  while (line && *line)
  {
    char *next = strchr(line, '\n');
    if (next) *next++ = '\0';
    line[strcspn(line, "\r")] = '\0';
    while (*line == ' ') line++;
    if (*line && strlen(line) < MAX_UDP_BUFFER_SIZE && cloudCommandAllowed(line))
    {
      char in[MAX_UDP_BUFFER_SIZE], out[MAX_UDP_BUFFER_SIZE];
      strcpy(in, line);
      #ifdef GENERAL_DEBUG
      LOG.printf_P(PSTR("Облако: команда %s\n"), in);
      #endif
      processInputBuffer(in, out, false);
    }
    line = next;
  }
}

// ответ получен целиком
static void cloudDone()
{
  cloudStage = CLOUD_IDLE;
  if (cloudBodyLen > CLOUD_BODY_MAX - 1U) cloudBodyLen = CLOUD_BODY_MAX - 1U;
  if (cloudCode != 200)
  {
    cloudFail(cloudCode);
    return;
  }
  cloudLastCode = cloudCode;
  cloudFails = 0;
  if (++cloudConnRequests >= CLOUD_REQUESTS_PER_CONN) cloudDrop();
  cloudRunCommands();
}

// одна строка статуса или заголовка (без \r\n)
static void cloudHeaderLine()
{
  cloudLine[cloudLineLen] = '\0';
  if (cloudStage == CLOUD_STATUS)
  {
    const char *sp = strchr(cloudLine, ' ');             // "HTTP/1.1 200 OK"
    cloudCode = sp ? atoi(sp + 1) : -1;
    cloudStage = CLOUD_HEADERS;
  }
  else if (cloudLineLen == 0)                               // пустая строка - конец заголовков
  {
    cloudStage = CLOUD_BODY;
    if (cloudLength <= 0) cloudDone();                      // тело пустое (или длина неизвестна - команд не ждём)
  }
  else if (!strncasecmp_P(cloudLine, PSTR("content-length:"), 15))
  {
    cloudLength = atoi(cloudLine + 15);
  }
  cloudLineLen = 0;
}

// читает то, что уже пришло, и сразу возвращается в loop()
static void cloudReceive()
{
  int n = cloudClient->available();
  while (n-- > 0 && cloudStage != CLOUD_IDLE)
  {
    int c = cloudClient->read();
    if (c < 0) break;
    if (cloudStage == CLOUD_BODY)
    {
      if (cloudBodyLen < CLOUD_BODY_MAX - 1U) cloudBody[cloudBodyLen] = (char)c;
      if (++cloudBodyLen >= (uint16_t)cloudLength) cloudDone();
    }
    else if (c == '\n') cloudHeaderLine();
    else if (c != '\r' && cloudLineLen < sizeof(cloudLine) - 1U) cloudLine[cloudLineLen++] = (char)c;
  }
  if (cloudStage == CLOUD_IDLE) return;
  uint32_t timeout = cloudConnRequests == 0U ? CLOUD_TIMEOUT_FIRST : CLOUD_TIMEOUT_NEXT;
  if (millis() - cloudSentAt > timeout) cloudFail(-11);    // как HTTPC_ERROR_READ_TIMEOUT
  else if (!cloudClient->connected() && cloudClient->available() <= 0) cloudFail(-5);   // сервер закрыл соединение
}

void cloudTick()
{
  if (!cloudUrl[0] || espMode != 1U || WiFi.status() != WL_CONNECTED)
  {
    if (cloudClient) cloudDrop();
    return;
  }
  if (cloudStage != CLOUD_IDLE)
  {
    cloudReceive();
    return;
  }
  // одиночный сбой - обычное дело, повторяем сразу; облако недоступно подряд - спрашиваем реже:
  // неудачное рукопожатие держит лампу до 15 с (таймаут TLS в ядре)
  uint32_t interval = cloudFails <= 1U ? CLOUD_POLL_INTERVAL : cloudFails == 2U ? 10000UL : cloudFails == 3U ? 30000UL : 60000UL;
  if (cloudLastPoll != 0 && millis() - cloudLastPoll < interval) return;
  cloudLastPoll = millis() | 1U;

  // https://хост[/путь]
  const char *host = cloudUrl + 8;
  const char *slash = strchr(host, '/');
  char hostName[CLOUD_URL_MAX];
  size_t hostLen = slash ? (size_t)(slash - host) : strlen(host);
  memcpy(hostName, host, hostLen);
  hostName[hostLen] = '\0';
  const char *path = slash ? slash : "";

  if (cloudClient && !cloudClient->connected()) cloudDrop();
  if (!cloudClient)
  {
    cloudClient = new CloudTlsClient();
    cloudClient->setInsecure();                             // сертификат не проверяется: команды защищены токеном, но не от подмены сервера в сети
    // приёмный буфер должен вместить самую большую TLS-запись сервера (у Cloudflare это сертификат, ~3,5 КБ);
    // 16 КБ оставляли лампе 2-4 КБ памяти: сеть переставала принимать пакеты, рукопожатие висело 15 с, лампа падала
    cloudClient->setBufferSizes(5120, 512);
    if (!cloudClient->connect(hostName, 443))
    {
      cloudFail(-1);                                        // как HTTPC_ERROR_CONNECTION_FAILED
      return;
    }
  }

  char state[MAX_UDP_BUFFER_SIZE];
  sendCurrent(state);
  char request[200 + CLOUD_URL_MAX + CLOUD_TOKEN_MAX + MAX_UDP_BUFFER_SIZE];
  int len = snprintf_P(request, sizeof(request),
    PSTR("POST %s/lamp/poll HTTP/1.1\r\nHost: %s\r\nAuthorization: Bearer %s\r\nContent-Length: %u\r\n\r\n%s"),
    path, hostName, cloudToken, (unsigned)strlen(state), state);
  // одной записью: запрос уходит одной TLS-записью
  if (len <= 0 || len >= (int)sizeof(request) || cloudClient->write((const uint8_t *)request, len) != (size_t)len)
  {
    cloudFail(-3);                                          // как HTTPC_ERROR_SEND_PAYLOAD_FAILED
    return;
  }
  cloudSentAt = millis();
  cloudStage = CLOUD_STATUS;
  cloudLineLen = 0;
  cloudCode = 0;
  cloudLength = -1;
  cloudBodyLen = 0;
}

#endif // USE_CLOUD
