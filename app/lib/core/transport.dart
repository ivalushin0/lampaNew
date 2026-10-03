import 'dart:async';

/// Найденная в сети лампа.
class DiscoveredLamp {
  const DiscoveredLamp(this.host, this.name);
  final String host;
  final String name;
}

/// Канал связи с лампой: настоящий UDP или демо-симуляция.
abstract class LampTransport {
  /// Отправляет команду и ждёт ответ, начинающийся с [expect] (если задан). null - лампа не ответила.
  Future<String?> request(String command, {String? expect, Duration timeout = const Duration(milliseconds: 900)});
  void close();
}
