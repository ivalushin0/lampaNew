// Разрыв соединения облака без ожидания (см. CloudTlsClient.h). Отдельный файл: заголовки ClientContext и lwIP
// подключаются в том же порядке, что в ядре (WiFiClient.cpp), и не сталкиваются с остальной прошивкой.
#define LWIP_INTERNAL                                       // состояния TCP берутся из lwIP, как при сборке ядра
extern "C"
{
  #include "include/wl_definitions.h"
  #include "osapi.h"
  #include "ets_sys.h"
}
#include "debug.h"
#include "ESP8266WiFi.h"
#include "WiFiClient.h"
#include "lwip/opt.h"
#include "lwip/ip.h"
#include "lwip/tcp.h"
#include "lwip/inet.h"
#include "lwip/netif.h"
#include <include/ClientContext.h>
#include "c_types.h"
#include "CloudTlsClient.h"

void CloudTlsClient::abortNow()
{
  if (_client) _client->abort();
  BearSSL::WiFiClientSecure::stop(0U);
}

void CloudPlainClient::abortNow()
{
  if (_client) _client->abort();       // RST: pcb уходит из lwIP сразу, без FIN и без повторов отправки
  WiFiClient::stop(0U);                // pcb уже пуст, поэтому ничего не ждёт - только сбрасывает состояние клиента
}

int CloudPlainClient::available()
{
  return _client ? (int)_client->getSize() : 0;   // без optimistic_yield(100): ждать данные здесь нельзя, лампа рисует
}
