# Лампа: контекст проекта для Claude Code

Хозяин проекта пишет по-русски. Отвечай по-русски, коротко и по шагам: он не программист, но всё делает сам.

Репозиторий публичный (с 23 декабря 2026): https://github.com/ivalushin0/lampaNew, страница прошивки — https://ivalushin0.github.io/lampaNew/.
Документы для пользователя: `docs/FIRMWARE.md` (как прошить), `docs/GOOGLE_HOME.md` (голос), `docs/BUTTON.md` (жесты), `docs/HANDOFF.md` (состояние и передача дел), `docs/TODO.md` (идеи).

## Железо

- ESP8266 (NodeMCU / Wemos D1 mini), матрица WS2812 16x16, свёрнутая **цилиндром** в матовом плафоне на тёмной подставке.
- Лента на D4 (LED_PIN 2), сенсорная кнопка на D2 (BTN_PIN 4).
- Точка доступа для настройки: `LedLamp 1`, пароль `31415926`.
- Прошивать с адреса **0x0** (не 0x1000). Первый раз - с Erase Flash.

## Состав репозитория

| Папка | Что |
|---|---|
| `firmware/gunner47_v2.87in1` | Прошивка: gunner47 / SottNick GyverLamp v2.87in1, облегчённая и доработанная |
| `firmware/libraries` | Библиотеки нужных версий (FastLED 3.3.2 и др.) |
| `firmware/tests` | Проверки на компьютере: `auth_test.cpp`, `run_effects_test.sh`, `fxhost/` |
| `app` | Приложение Flutter (Android), Material 3 Expressive, шрифт Manrope, локаль ru |
| `cloud` | Cloudflare Worker + Durable Object для Google Home |
| `site` | Страница прошивки по USB (ESP Web Tools), публикуется на GitHub Pages |
| `docs/FIRMWARE.md` | Как прошить лампу: USB, из приложения, своей сборкой; настройка Wi-Fi; восстановление |
| `docs/GOOGLE_HOME.md` | Пошаговая настройка голосового управления |
| `docs/BUTTON.md` | Жесты кнопки |
| `docs/HANDOFF.md` | Состояние проекта, что проверено, как устроен релиз |
| `docs/TODO.md` | Идеи и планы |

## Прошивка

- Сборка: arduino-cli, ядро `esp8266:esp8266@2.7.4`, FQBN `esp8266:esp8266:nodemcuv2:eesz=4M2M,xtal=160`, `--libraries firmware/libraries`.
- **Окончания строк:** в репозитории часть файлов прошивки CRLF (`Constants.h`, `effectTicker.ino`, `button.ino`, `effects.ino` и др., проверка: `git ls-files --eol firmware/gunner47_v2.87in1/`), остальные LF. Не меняй окончания строк (весь файл станет диффом).
- WiFiManager и CaptivePortal удалены. Своя настройка Wi-Fi в `wifi.ino`:
  - режим `WIFI_AP_STA` и страница на порту 80;
  - повтор подключения каждые 5 минут;
  - `wifi_station_get_connect_status()` определяет неверный пароль: `WL_WRONG_PASSWORD` в ядре 2.7.4 нет.
- Пароль на управление, `AuthManager.h`:
  - ключ = sha256("GyverLamp:" + пароль) в hex;
  - ответ на вызов = sha256(nonceHex + keyHex);
  - сессия по IP живёт 10 минут; после 5 ошибок блокировка на 60 с;
  - `DISCOVER` работает без пароля.
- Кнопка:
  - 3 нажатия + удержание 5 с - сброс пароля (3 белые вспышки);
  - 4 нажатия + удержание 10 с - полный сброс (5 красных вспышек, `factoryReset()` в wifi.ino).
- Эффекты:
  - 0-80 оригинальные; из огней оставлены Огонь 2021 (18), Огонь 2020 (38), Парящий (57) и Верховой (58), последние два на ядре 2021;
  - 81-86 мягкие (`effectsSoft.ino`): Дыхание, Свеча, Закат, Мягкий салют, Галактика, Медузы;
  - 87 - Часы; 88 - Бегущая строка, она обязана быть последней; `MODE_AMOUNT` 89.
  - У огней (18, 38, 57, 58) и Свечи (82) скорость заводская: `EFF_FIXED_SPEED` в Constants.h, в efList диапазон скорости из одного значения - по нему приложение прячет ползунок. Пауза между кадрами - `EFFECT_INTERVAL` (общий для прошивки и fxhost).
  - Вкл/выкл плавное, 0,5 с (`POWER_FADE_MS` в effectTicker.ino), по кадрам из loop(), без задержек.
- Поворот картинки вокруг цилиндра: `RotatedStrip.h` сдвигает кадр на `lampRotation` столбцов при выводе на ленту (свой контроллер FastLED), EEPROM адрес 29.
  - В облаке (`cloud/worker.js`) у эффектов свои постоянные ключи (старые номера): при перенумерации прошивки меняется только второй столбец EFFECTS, и Google Home не нужно заново привязывать.
- EEPROM:
  - auth по постоянному адресу 430 (`EEPROM_AUTH_ADDRESS`), 33 байта;
  - за ним cloud, 166 байт;
  - `FIRST_RUN_MARK` 26. Со старой метки 25 (прошивка с 93 эффектами) сбрасываются только настройки эффектов, пароль и облако остаются.
- Обновление по воздуху (`fwupdate.ino`): UDP `FWUPD_BEGIN <md5>` → `FWUPD_READY 8080 <key>`, затем HTTP POST `/update?key=&size=` на порт 8080. Окно 120 с.
- Облако (`cloud.ino`):
  - опрос `/lamp/poll` каждые 3 с; при сбоях подряд лампа сама снижает частоту: 3 с → 10 с → 30 с → 60 с;
  - адрес из приложения (`CLOUD_SET <http://|https://адрес> <токен>`); `http://` - без TLS: для известного хоста `CLOUD_WORKER_HOST` (`lamp-cloud.ivalushin0.workers.dev`) сразу на anycast-адреса Cloudflare и запасной порт `CLOUD_HTTP_PORT` 8880 (порт 80 провайдер душит, лампа получала -11), остальные адреса - по имени на порт 80;
  - по `http://` токен по сети не передаётся: тело запроса подписывается HMAC-SHA256 с ключом токена (`X-Lamp-Signature`, hex, 64 символа), облако проверяет подпись; свободной памяти около 30 КБ, анимация не замирает;
  - `https://` - старый путь через BearSSL (`CloudTlsClient`, insecure, буферы 5120/512, `Authorization: Bearer`), оставлен для чужих Worker и провайдеров, которые режут порт 80;
  - без HTTPClient: запрос одной записью без ожидания подтверждения, ответ читается по кусочку в `loop()` - анимация не стоит;
  - новое соединение после 4 запросов (`CLOUD_REQUESTS_PER_CONN`): у провайдера соединение с Cloudflare перестаёт отвечать через ~10-12 с; рукопожатие TLS останавливает эффект на ~0,6 с, по http его нет вовсе;
  - таймаут 5000 мс на первый запрос в соединении, 1500 мс на остальные;
  - Wi-Fi без сна (`WIFI_NONE_SLEEP`);
  - неудачное и оборванное соединение рвётся сразу (`abortNow()`, RST вместо вежливого закрытия): иначе pcb висели в lwIP минутами, память падала с 14 до 2 КБ, лампа падала (исключение 29) и при перезагрузке мигал белый светодиод внизу (D4 = GPIO2 дёргается при загрузке);
  - стек BearSSL (~6 КБ) закреплён только для `https://` (`stack_thunk_add_ref()` в `cloudInit()`, если адрес начинается с `https://`), чтобы не дробить память; на `http://` стек TLS и его буферы не резервируются;
  - из облака принимаются только P_ON/P_OFF/BRI/EFF/SCA/SPD;
  - коды последнего ответа (`CLOUD_GET`): 200 на связи, 401 токен не совпал, -1 нет соединения, -11 ответ не пришёл вовремя, -3 не отправился запрос.
- Версия: `FIRMWARE_VERSION "2.87in1-lampanew"`. В CI превращается в `2.87in1-lampanew-a<номер запуска>` (приложение, `app.yml`) или `2.87in1-lampanew-<номер запуска>` (страница прошивки, `firmware.yml`); из-за разного суффикса приложение может предложить обновить лампу ещё раз после прошивки со страницы.

## Протокол (UDP 8888, текст)

- **Основные команды:**
  - `GET` → `CURR ...`
  - `EFF n`, `BRI n`, `SPD n`, `SCA n`
  - `P_ON`, `P_OFF`
  - `ALM_SET`, `ALM_GET`, `DAWN`, `TMR_SET`, `TMR_GET`, `FAV_SET`, `FAV_GET`
  - `TXT-...` - секретные команды
  - `DISCOVER` → `IP a.b.c.d:port:имя`
- **Новые команды:**
  - пароль: `AUTH_REQ`, `AUTH`, `PWD_SET`, `PWD_CLEAR`;
  - облако: `CLOUD_SET`, `CLOUD_OFF`, `CLOUD_GET`;
  - Wi-Fi: `WIFI_SCAN` → `WIFI_ITEM`, `WIFI_SET ssid\tpass`, `WIFI_STATUS`;
  - сброс: `FACTORY_RESET`;
  - прошивка: `VER`, `FWUPD_BEGIN`;
  - поворот: `ROT` → `ROT <столбцы> <ширина>`, `ROT n` - задать;
  - диагностика: `DIAG` → `DIAG up=<с> rst=<причина перезапуска> exc= epc= heap=<свободно> min=<минимум> blk=<наибольший кусок> blkmin= frag=<%> cloud=<код>` (rst: 2 - исключение, 4 - программный перезапуск, 6 - питание/кнопка).

## Приложение (app/)

- Flutter stable (3.47.x), Dart 3.13. Перед коммитом: `flutter analyze` и `flutter test`.
- Транспорт:
  - на Android - UDP;
  - в вебе - демо;
  - Android MethodChannel `lamp/wifi` (WifiNetworkSpecifier + bindProcessToNetwork) для подключения к `LedLamp 1`.
- Превью эффекта:
  - `lib/preview/effect_preview.dart` рисует лампу-цилиндр;
  - кадры берутся из `assets/effects/N.rgb` - их пишет настоящий код прошивки через `firmware/tests/fxhost/run.sh app/assets/effects 15 6`;
  - упрощённый `effect_renderer.dart` - запасной вариант, пока кадры не загрузились.
- `lib/core/effect_catalog.dart` генерируется `app/tool/gen_catalog.py` из Constants.h. Руками не править.
- Иконка - адаптивная (передний слой, фон, одноцветный силуэт): рисует `app/tool/draw_icon.py` (нужен Pillow), руками PNG не править.
- Подпись: ключ в репозитории не хранится. `app.yml` восстанавливает `app/android/app/lamp-release.p12` из секрета `LAMP_KEYSTORE_BASE64`, пароль берётся из `LAMP_KEYSTORE_PASSWORD`; локально нужен свой файл (`lamp-release.p12` в `app/android/app/` игнорируется git-ом, либо путь в `LAMP_KEYSTORE_FILE`) и переменная окружения `LAMP_KEYSTORE_PASSWORD`, иначе сборка падает с понятным сообщением.
  - Ключ сменили (старый лежал в репозитории и считается скомпрометированным): сборки до 1.0.59 подписаны старым, новые - новым. Поэтому старую версию приложения нужно один раз удалить и поставить новую вручную; дальше обновления по воздуху работают.
- APK собираются отдельно под каждый процессор (split-per-abi) с обфускацией. Обновления приложения приходят из GitHub Releases `app-v<номер>`.

## Облако (cloud/)

- Worker `lamp-cloud.ivalushin0.workers.dev`: OAuth для Google, `/fulfillment` (SYNC/QUERY/EXECUTE), `/lamp/poll`.
- Лампа ходит по `http://` без TLS с подписью тела (HMAC-SHA256, токен не передаётся); `https://` с `Authorization: Bearer` оставлен как запасной путь. Подробности - `cloud/README.md` и `docs/GOOGLE_HOME.md`.
- Тесты: `cd cloud && npm test`. Деплой - workflow `cloud.yml`.
- Секреты лежат **только** в GitHub Secrets и Cloudflare: `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`, `LAMP_TOKEN`, `LINK_PASSWORD`, `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`. Никогда не клади их в код и не проси прислать в чат.

## CI (.github/workflows)

- `app.yml`:
  1. компилирует прошивку и кладёт её в `app/assets/firmware`;
  2. пересобирает кадры эффектов;
  3. запускает analyze и test;
  4. собирает APK;
  5. на main публикует релиз.
- `firmware.yml`: тесты на компьютере, сборка .bin (артефакт `lamp-firmware`, 7 дней), страница Pages из `site/*` + `firmware.bin` с подстановкой `__VERSION__`/`__BUILT__`. Pages включён (Settings → Pages → Source: GitHub Actions), публикуется с `main`.
- `cloud.yml`: тесты и `wrangler deploy`.
- Загрузка артефактов помечена `continue-on-error`: квота хранилища GitHub не должна ломать сборку и релиз.

## Порядок работы

- Работа идёт в ветке, а в `main` попадает через PR (main = рабочая версия).
- Проверки на компьютере перед пушем:
  - `firmware/tests/run_effects_test.sh`;
  - `g++ -Istubs auth_test.cpp -lcrypto`;
  - `sh firmware/tests/fxhost/run.sh /tmp/fx 5 1`;
  - `flutter analyze && flutter test`.
