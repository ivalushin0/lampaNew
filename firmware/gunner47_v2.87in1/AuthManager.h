#pragma once
// Защита управления лампой паролем (UDP).
//
// Пока пароль не задан, лампа принимает любые команды (первое подключение без пароля).
// Пароль задаётся из приложения командой PWD_SET. Сам пароль лампа не получает:
// приложение присылает ключ K = hex(sha256("GyverLamp:" + пароль)) - 64 hex-символа.
//
// Протокол (все ответы - текст в UDP):
//   AUTH_REQ            -> "AUTH_OPEN" (пароль не задан) | "AUTH_NONCE <32 hex>" | "AUTH_LOCKED <секунд>"
//   AUTH <64 hex>       -> "AUTH_OK" | "AUTH_FAIL" | "AUTH_LOCKED <секунд>"
//                          где значение = hex(sha256(nonce_hex + K_hex)), строки склеиваются как ASCII
//   PWD_SET <K hex>     -> "PWD_OK" | "AUTH_REQUIRED" | "PWD_BAD"  (нужна авторизация, если пароль уже задан)
//   PWD_CLEAR           -> "PWD_OK" | "AUTH_REQUIRED"              (только после авторизации)
// Любая другая команда без авторизации при заданном пароле -> "AUTH_REQUIRED".
// DISCOVER остаётся открытым, чтобы приложение могло найти лампу.
//
// Авторизованный клиент запоминается по IP, окно авторизации продлевается при каждой команде.
// Трафик UDP не шифруется: защищён доступ к командам, а не сам канал. MQTT, Blynk, Telnet и OTA
// этим модулем не закрываются.

#include <EEPROM.h>
#include <bearssl/bearssl_hash.h>

#define FACTORY_RESET_HOLD_MS     (10000UL)                     // удержание кнопки (после 4 нажатий) для полного сброса
#define PASSWORD_RESET_HOLD_MS    (5000UL)                      // удержание кнопки (после 3 нажатий) для сброса пароля
#define AUTH_MAGIC                (0xA5)
#define AUTH_KEY_BYTES            (32U)
#define AUTH_KEY_HEX              (AUTH_KEY_BYTES * 2U)
#define AUTH_EEPROM_SIZE          (1U + AUTH_KEY_BYTES)         // байт-метка + ключ
#define AUTH_SESSIONS             (4U)                          // сколько клиентов может быть авторизовано одновременно
#define AUTH_SESSION_TIMEOUT      (600000UL)                    // 10 минут без команд - вход нужно повторить
#define AUTH_NONCE_TIMEOUT        (30000UL)
#define AUTH_MAX_FAILS            (5U)
#define AUTH_LOCKOUT_MS           (60000UL)

class AuthManager
{
  public:
    enum Result : uint8_t { PASS = 0, HANDLED = 1 };            // PASS - пакет можно выполнять как обычно, HANDLED - ответ уже в reply

    void init(uint16_t eepromAddress)
    {
      address = eepromAddress;
      enabled = (EEPROM.read(address) == AUTH_MAGIC);
      clearSessions();
      if (enabled)
      {
        for (uint8_t i = 0; i < AUTH_KEY_BYTES; i++) key[i] = EEPROM.read(address + 1U + i);
      }
    }

    bool isEnabled() { return enabled; }

    // снять пароль без авторизации (вызывается жестом кнопки: 3 нажатия и удержание PASSWORD_RESET_HOLD_MS)
    void reset()
    {
      enabled = false;
      EEPROM.write(address, 0U);
      EEPROM.commit();
      clearSessions();
    }

    // вызывается для каждого входящего UDP-пакета; ip - адрес отправителя
    Result handle(const char *in, char *reply, uint32_t ip)
    {
      if (startsWith(in, "AUTH_REQ"))
      {
        if (!enabled) { strcpy(reply, "AUTH_OPEN"); return HANDLED; }
        if (lockedOut()) { lockedReply(reply); return HANDLED; }
        makeNonce();
        strcpy(reply, "AUTH_NONCE ");
        strcat(reply, nonceHex);
        return HANDLED;
      }

      if (startsWith(in, "AUTH "))
      {
        if (!enabled) { strcpy(reply, "AUTH_OPEN"); return HANDLED; }
        if (lockedOut()) { lockedReply(reply); return HANDLED; }
        if (verify(in + 5U))
        {
          fails = 0;
          touch(ip);
          strcpy(reply, "AUTH_OK");
        }
        else
        {
          if (++fails >= AUTH_MAX_FAILS)
          {
            fails = 0;
            lockUntil = millis() + AUTH_LOCKOUT_MS;
            lockedReply(reply);
          }
          else strcpy(reply, "AUTH_FAIL");
        }
        nonceValid = false;                                     // nonce одноразовый
        return HANDLED;
      }

      if (startsWith(in, "PWD_SET"))
      {
        if (enabled && !authorized(ip)) { strcpy(reply, "AUTH_REQUIRED"); return HANDLED; }
        const char *arg = in + 7U;
        while (*arg == ' ') arg++;
        uint8_t newKey[AUTH_KEY_BYTES];
        if (!hexToBytes(arg, newKey)) { strcpy(reply, "PWD_BAD"); return HANDLED; }
        memcpy(key, newKey, AUTH_KEY_BYTES);
        enabled = true;
        EEPROM.write(address, AUTH_MAGIC);
        for (uint8_t i = 0; i < AUTH_KEY_BYTES; i++) EEPROM.write(address + 1U + i, key[i]);
        EEPROM.commit();
        clearSessions();
        touch(ip);                                              // тот, кто поставил пароль, остаётся авторизованным
        strcpy(reply, "PWD_OK");
        return HANDLED;
      }

      if (startsWith(in, "PWD_CLEAR"))
      {
        if (enabled && !authorized(ip)) { strcpy(reply, "AUTH_REQUIRED"); return HANDLED; }
        reset();
        strcpy(reply, "PWD_OK");
        return HANDLED;
      }

      if (!enabled || startsWith(in, "DISCOVER") || authorized(ip)) return PASS;

      strcpy(reply, "AUTH_REQUIRED");
      return HANDLED;
    }

  private:
    bool startsWith(const char *s, const char *prefix) { return strncmp(s, prefix, strlen(prefix)) == 0; }

    void sha256(const uint8_t *data, size_t len, uint8_t *out)
    {
      br_sha256_context ctx;
      br_sha256_init(&ctx);
      br_sha256_update(&ctx, data, len);
      br_sha256_out(&ctx, out);
    }

    void bytesToHex(const uint8_t *in, size_t n, char *out)
    {
      static const char digits[] = "0123456789abcdef";
      for (size_t i = 0; i < n; i++) { out[2U * i] = digits[in[i] >> 4]; out[2U * i + 1U] = digits[in[i] & 0x0F]; }
      out[2U * n] = '\0';
    }

    int8_t hexVal(char c)
    {
      if (c >= '0' && c <= '9') return c - '0';
      if (c >= 'a' && c <= 'f') return c - 'a' + 10;
      if (c >= 'A' && c <= 'F') return c - 'A' + 10;
      return -1;
    }

    // строка должна состоять ровно из AUTH_KEY_HEX hex-символов (хвостовые пробелы и \r\n допускаются)
    bool hexToBytes(const char *hex, uint8_t *out)
    {
      for (uint8_t i = 0; i < AUTH_KEY_BYTES; i++)
      {
        int8_t hi = hexVal(hex[2U * i]);
        if (hi < 0) return false;
        int8_t lo = hexVal(hex[2U * i + 1U]);
        if (lo < 0) return false;
        out[i] = (uint8_t)((hi << 4) | lo);
      }
      char tail = hex[AUTH_KEY_HEX];
      return tail == '\0' || tail == ' ' || tail == '\r' || tail == '\n';
    }

    void makeNonce()
    {
      uint8_t raw[16];
      for (uint8_t i = 0; i < 16U; i += 4U)
      {
        uint32_t r = RANDOM_REG32;                              // аппаратный генератор ESP8266
        memcpy(raw + i, &r, 4U);
      }
      bytesToHex(raw, 16U, nonceHex);
      nonceValid = true;
      nonceTime = millis();
    }

    bool verify(const char *responseHex)
    {
      if (!nonceValid || millis() - nonceTime > AUTH_NONCE_TIMEOUT) return false;
      uint8_t got[32];
      if (!hexToBytes(responseHex, got)) return false;

      char keyHex[AUTH_KEY_HEX + 1U];
      bytesToHex(key, AUTH_KEY_BYTES, keyHex);
      char msg[32U + AUTH_KEY_HEX];                             // 32 символа nonce + 64 символа ключа
      memcpy(msg, nonceHex, 32U);
      memcpy(msg + 32U, keyHex, AUTH_KEY_HEX);
      uint8_t expected[32];
      sha256((const uint8_t *)msg, sizeof(msg), expected);

      uint8_t diff = 0;                                         // сравнение за постоянное время
      for (uint8_t i = 0; i < 32U; i++) diff |= expected[i] ^ got[i];
      return diff == 0;
    }

    bool lockedOut() { return lockUntil != 0 && (int32_t)(lockUntil - millis()) > 0; }

    void lockedReply(char *reply)
    {
      sprintf(reply, "AUTH_LOCKED %lu", (unsigned long)((lockUntil - millis()) / 1000UL + 1UL));
    }

    void touch(uint32_t ip)
    {
      uint8_t slot = 0;
      uint32_t oldest = 0;
      for (uint8_t i = 0; i < AUTH_SESSIONS; i++)
      {
        if (sessions[i].ip == ip) { slot = i; break; }
        uint32_t age = millis() - sessions[i].last;
        if (sessions[i].ip == 0) age = 0xFFFFFFFFUL;
        if (age >= oldest) { oldest = age; slot = i; }
      }
      sessions[slot].ip = ip;
      sessions[slot].last = millis();
    }

    bool authorized(uint32_t ip)
    {
      for (uint8_t i = 0; i < AUTH_SESSIONS; i++)
      {
        if (sessions[i].ip == ip && ip != 0)
        {
          if (millis() - sessions[i].last > AUTH_SESSION_TIMEOUT) { sessions[i].ip = 0; return false; }
          sessions[i].last = millis();
          return true;
        }
      }
      return false;
    }

    void clearSessions() { for (uint8_t i = 0; i < AUTH_SESSIONS; i++) sessions[i].ip = 0; }

    struct Session { uint32_t ip; uint32_t last; };

    uint16_t address = 0;
    bool enabled = false;
    uint8_t key[AUTH_KEY_BYTES] = {0};
    char nonceHex[33] = {0};
    bool nonceValid = false;
    uint32_t nonceTime = 0;
    uint8_t fails = 0;
    uint32_t lockUntil = 0;
    Session sessions[AUTH_SESSIONS] = {};
};

AuthManager lampAuth;
