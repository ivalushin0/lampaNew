// Google Home через облачный посредник (cloud/ в репозитории).
// Адрес Worker и токен лампы задаются из приложения командой CLOUD_SET и хранятся в EEPROM (EEPROM_CLOUD_ADDRESS).
// Лампа раз в CLOUD_POLL_INTERVAL отправляет строку состояния "CURR ..." и выполняет команды из ответа, по одной на строку.
//
// Команды (по UDP, проходят проверку пароля AuthManager):
//   CLOUD_SET <https://адрес | http://адрес> <токен>  -> "CLOUD_OK" | "CLOUD_BAD"
//   CLOUD_OFF                          -> "CLOUD_OK"
//   CLOUD_GET                          -> "CLOUD <настроено 0/1> <код последнего ответа облака> <адрес>"
//
// Пока лампа ждёт сеть, эффект не рисуется. Поэтому запрос уходит одной записью без ожидания подтверждения
// от сервера, а ответ читается по кусочку в следующих проходах loop(), не останавливая анимацию.
// Останавливает её только новое TLS-рукопожатие (~0,8 с, в основном вычисления ключей).
// По http:// лампа идёт без TLS (запасной порт 8880, сразу на anycast-адрес Cloudflare) и подписывает тело запроса
// HMAC-SHA256: токен по сети не передаётся, а рукопожатие и память под BearSSL не нужны вовсе.
#ifdef USE_CLOUD

#include <StackThunk.h>
#include "CloudTlsClient.h"
#include <bearssl/bearssl.h>                            // SHA-256 для подписи запроса; TLS при этом не используется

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
#define CLOUD_CONNECT_TIMEOUT   (2000U)                     // перебор anycast-адресов: мёртвый адрес не должен держать лампу по 5 с
#define CLOUD_BODY_MAX          (256U)                      // ответ - несколько коротких команд
// Порт для http: Cloudflare отдаёт HTTP и на запасных портах (8880, 2052, 2082, 2086, 2095),
// а провайдер хозяина порой душит или обрывает соединения на 80 - из-за этого лампа получала -11
#define CLOUD_HTTP_PORT         (8880U)

enum CloudStage : uint8_t { CLOUD_IDLE, CLOUD_STATUS, CLOUD_HEADERS, CLOUD_BODY };

// anycast-адреса Cloudflare: DNS провайдера для workers.dev может не отвечать, поэтому по http идём сразу на IP.
// Первым стоит адрес, который отвечает у провайдера хозяина лампы; остальные - запасные, перебираются по кругу.
static const uint8_t cloudAnycast[][4] = {
  {104, 17, 0, 1}, {104, 16, 0, 1}, {104, 19, 0, 1}, {104, 18, 0, 1}, {172, 66, 0, 1}, {162, 159, 128, 1}
};
#define CLOUD_ANYCAST_COUNT ((uint8_t)(sizeof(cloudAnycast) / sizeof(cloudAnycast[0])))
#define CLOUD_WORKER_HOST   "lamp-cloud.ivalushin0.workers.dev"

static char cloudUrl[CLOUD_URL_MAX] = "";
static char cloudToken[CLOUD_TOKEN_MAX] = "";
static CloudTlsClient *cloudTls = nullptr;              // https://
static CloudPlainClient *cloudPlain = nullptr;          // http://
static WiFiClient *cloudClient = nullptr;               // активный сокет: один из двух выше
static uint8_t cloudAnycastIdx = 0;                     // рабочий anycast-адрес: с него начинаем следующую попытку
static bool cloudPlainAnycast = false;                  // текущее соединение http:// открыто на anycast-адрес из списка
static bool cloudTlsRef = false;                        // стек TLS уже зарезервирован (stack_thunk_add_ref)
static uint32_t cloudLastPoll = 0;
static uint8_t cloudFails = 0;
static uint8_t cloudConnRequests = 0;                   // сколько запросов уже прошло по текущему соединению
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
  bool https = strncmp_P(cloudUrl, PSTR("https://"), 8) == 0;
  if (!https && strncmp_P(cloudUrl, PSTR("http://"), 7) != 0) { cloudUrl[0] = '\0'; return; }
  // стек для шифрования (~6 КБ) выделяется один раз и навсегда, пока память ещё не раздроблена; иначе он
  // освобождается и выделяется заново при каждом переподключении (раз в ~12 с) и дробит память.
  // По http шифрования нет - стек не нужен и не резервируется (всю память лампы получает анимация)
  if (https) { stack_thunk_add_ref(); cloudTlsRef = true; }
}

// разрывает соединение и освобождает буферы TLS (~9 КБ)
static void cloudDrop()
{
  if (cloudTls)
  {
    cloudTls->abortNow();
    delete cloudTls;
  }
  else if (cloudPlain)
  {
    // без вежливого закрытия: stop() ждёт подтверждений и оставляет pcb в lwIP, а оборванные провайдером
    // соединения копятся и съедают память (см. CloudPlainClient в CloudTlsClient.h)
    cloudPlain->abortNow();
    delete cloudPlain;
  }
  cloudTls = nullptr;
  cloudPlain = nullptr;
  cloudClient = nullptr;
  cloudPlainAnycast = false;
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
    bool https = strncmp_P(url, PSTR("https://"), 8) == 0;
    bool http = !https && strncmp_P(url, PSTR("http://"), 7) == 0;
    // минимальная длина - схема и хост: "https://a.bc" (12) или "http://a.bc" (11)
    if ((!https && !http) || ul < (https ? 12U : 11U) || ul >= CLOUD_URL_MAX || tl < 8 || tl >= CLOUD_TOKEN_MAX)
    {
      strcpy_P(buf, PSTR("CLOUD_BAD"));
      return;
    }
    memset(cloudUrl, 0, sizeof(cloudUrl));
    memset(cloudToken, 0, sizeof(cloudToken));
    strcpy(cloudUrl, url);
    strcpy(cloudToken, token);
    // переключили облако на https после загрузки - резервируем стек TLS сразу, пока память не раздроблена
    if (https && !cloudTlsRef) { stack_thunk_add_ref(); cloudTlsRef = true; }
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
  // Соединение по http было открыто, но ответа нет (таймаут, обрыв, ошибка записи): скорее всего, edge по этому
  // адресу молчит. Переходим на следующий anycast-адрес, чтобы не стучаться в чёрную дыру бесконечно.
  // Код ответа HTTP сюда не относится: сервер ответил, значит адрес живой, и менять его незачем.
  if (cloudPlain && cloudPlainAnycast && code < 0) cloudAnycastIdx = (uint8_t)((cloudAnycastIdx + 1U) % CLOUD_ANYCAST_COUNT);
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

// HMAC-SHA256 от тела запроса с ключом-токеном: 64 hex-символа в нижнем регистре и '\0' (в out - 65 байт).
// Считается на примитивах BearSSL (SHA-256), стек TLS для этого не нужен.
static void cloudSign(const char *key, const char *msg, char *out)
{
  static const char hex_P[] PROGMEM = "0123456789abcdef";
  uint8_t pad[64], inner[32], mac[32], keyHash[32];
  br_sha256_context ctx;
  const uint8_t *k = (const uint8_t *)key;
  size_t keyLen = strlen(key);
  if (keyLen > sizeof(pad))                                  // ключ длиннее блока - сначала хешируем его
  {
    br_sha256_init(&ctx);
    br_sha256_update(&ctx, key, keyLen);
    br_sha256_out(&ctx, keyHash);
    k = keyHash;
    keyLen = sizeof(keyHash);
  }
  for (uint8_t i = 0; i < sizeof(pad); i++) pad[i] = (i < keyLen ? k[i] : 0) ^ 0x36;
  br_sha256_init(&ctx);
  br_sha256_update(&ctx, pad, sizeof(pad));
  br_sha256_update(&ctx, msg, strlen(msg));
  br_sha256_out(&ctx, inner);
  for (uint8_t i = 0; i < sizeof(pad); i++) pad[i] = (i < keyLen ? k[i] : 0) ^ 0x5c;
  br_sha256_init(&ctx);
  br_sha256_update(&ctx, pad, sizeof(pad));
  br_sha256_update(&ctx, inner, sizeof(inner));
  br_sha256_out(&ctx, mac);
  for (uint8_t i = 0; i < sizeof(mac); i++)
  {
    out[i * 2] = (char)pgm_read_byte(&hex_P[mac[i] >> 4]);
    out[i * 2 + 1] = (char)pgm_read_byte(&hex_P[mac[i] & 0x0F]);
  }
  out[sizeof(mac) * 2] = '\0';
}

// Соединение без TLS: обычный порт 80. Для известного адреса Worker идём сразу на anycast-адреса Cloudflare
// (DNS провайдера может не отвечать), перебирая их по кругу и запасным портом CLOUD_HTTP_PORT (на 80 провайдер душит соединение);
// остальные адреса - обычным подключением по имени на 80.
static bool cloudConnectPlain(const char *hostName)
{
  cloudPlainAnycast = false;
  if (strcmp_P(hostName, PSTR(CLOUD_WORKER_HOST)) != 0) return cloudPlain->connect(hostName, 80);
  // мёртвый адрес молчит до конца таймаута (по умолчанию 5 с), и всё это время лампа стоит: перебираем с коротким
  cloudPlain->setTimeout(CLOUD_CONNECT_TIMEOUT);
  for (uint8_t i = 0; i < CLOUD_ANYCAST_COUNT; i++)
  {
    uint8_t idx = (uint8_t)((cloudAnycastIdx + i) % CLOUD_ANYCAST_COUNT);
    IPAddress ip(cloudAnycast[idx][0], cloudAnycast[idx][1], cloudAnycast[idx][2], cloudAnycast[idx][3]);
    if (cloudPlain->connect(ip, CLOUD_HTTP_PORT))
    {
      cloudAnycastIdx = idx;                                // остаёмся на рабочем адресе, а не уходим на следующий
      cloudPlainAnycast = true;
      cloudPlain->setTimeout(5000U);                        // дальше на запись и чтение - обычный таймаут ядра
      return true;
    }
    cloudPlain->abortNow();                                 // неудачная попытка: pcb должен уйти из lwIP сразу
  }
  cloudPlain->setTimeout(5000U);
  return false;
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

  // https://хост[/путь] или http://хост[/путь]
  bool https = strncmp_P(cloudUrl, PSTR("https://"), 8) == 0;
  const char *host = cloudUrl + (https ? 8 : 7);
  const char *slash = strchr(host, '/');
  char hostName[CLOUD_URL_MAX];
  size_t hostLen = slash ? (size_t)(slash - host) : strlen(host);
  memcpy(hostName, host, hostLen);
  hostName[hostLen] = '\0';
  const char *path = slash ? slash : "";

  if (cloudClient && !cloudClient->connected()) cloudDrop();
  if (!cloudClient)
  {
    if (https)
    {
      cloudTls = new CloudTlsClient();
      if (!cloudTls) { cloudFail(-1); return; }
      cloudTls->setInsecure();                              // сертификат не проверяется: команды защищены токеном, но не от подмены сервера в сети
      // приёмный буфер должен вместить самую большую TLS-запись сервера (у Cloudflare это сертификат, ~3,5 КБ);
      // 16 КБ оставляли лампе 2-4 КБ памяти: сеть переставала принимать пакеты, рукопожатие висело 15 с, лампа падала
      cloudTls->setBufferSizes(5120, 512);
      if (!cloudTls->connect(hostName, 443))
      {
        cloudFail(-1);                                      // как HTTPC_ERROR_CONNECTION_FAILED
        return;
      }
      cloudClient = cloudTls;
    }
    else
    {
      cloudPlain = new CloudPlainClient();
      if (!cloudPlain) { cloudFail(-1); return; }
      if (!cloudConnectPlain(hostName))
      {
        cloudFail(-1);                                      // как HTTPC_ERROR_CONNECTION_FAILED
        return;
      }
      // connect() в ядре сбрасывает эти настройки на значения по умолчанию, поэтому ставим их после подключения:
      // запрос должен уйти сразу, без склейки пакетов, и без ожидания ACK после write (ответ читаем асинхронно)
      cloudPlain->setNoDelay(true);
      cloudPlain->setSync(false);
      cloudClient = cloudPlain;
    }
  }

  char state[MAX_UDP_BUFFER_SIZE];
  sendCurrent(state);
  // по http токен не передаётся: облако проверяет подпись тела (X-Lamp-Signature) и знает токен только как ключ
  char sign[65] = "";
  if (!https) cloudSign(cloudToken, state, sign);
  char request[320 + CLOUD_URL_MAX + CLOUD_TOKEN_MAX + MAX_UDP_BUFFER_SIZE];
  int len = https ?
    snprintf_P(request, sizeof(request),
      PSTR("POST %s/lamp/poll HTTP/1.1\r\nHost: %s\r\nAuthorization: Bearer %s\r\nContent-Length: %u\r\n\r\n%s"),
      path, hostName, cloudToken, (unsigned)strlen(state), state) :
    snprintf_P(request, sizeof(request),
      PSTR("POST %s/lamp/poll HTTP/1.1\r\nHost: %s\r\nX-Lamp-Signature: %s\r\nContent-Length: %u\r\n\r\n%s"),
      path, hostName, sign, (unsigned)strlen(state), state);
  // одной записью: запрос уходит одной TLS-записью (по http - одним TCP-пакетом)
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
