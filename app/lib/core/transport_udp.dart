import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'protocol.dart';
import 'transport.dart';

LampTransport createUdpTransport(String host) => UdpTransport(host);

bool get udpSupported => true;

/// Ищет лампы широковещательным запросом DISCOVER (лампа отвечает "IP a.b.c.d:порт[:имя]", только в режиме клиента Wi-Fi).
Future<List<DiscoveredLamp>> discoverLamps({Duration wait = const Duration(milliseconds: 1800)}) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  socket.broadcastEnabled = true;
  final found = <String, DiscoveredLamp>{};
  socket.listen((e) {
    if (e != RawSocketEvent.read) return;
    final d = socket.receive();
    if (d == null) return;
    final text = utf8.decode(d.data, allowMalformed: true).trim();
    final m = RegExp(r'^IP (\d+\.\d+\.\d+\.\d+):(\d+)(?::(.*))?$').firstMatch(text);
    if (m != null) found[m.group(1)!] = DiscoveredLamp(m.group(1)!, m.group(3) ?? 'Лампа');
  });
  final data = utf8.encode('DISCOVER');
  for (var i = 0; i < 3; i++) {
    socket.send(data, InternetAddress('255.255.255.255'), lampPort);
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  await Future<void>.delayed(wait);
  socket.close();
  return found.values.toList();
}

class UdpTransport implements LampTransport {
  UdpTransport(String host) : _host = InternetAddress(host);

  final InternetAddress _host;
  RawDatagramSocket? _socket;
  final _incoming = StreamController<String>.broadcast();
  Future<void> _queue = Future.value();

  Future<RawDatagramSocket> _open() async {
    final existing = _socket;
    if (existing != null) return existing;
    final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    s.listen((e) {
      if (e != RawSocketEvent.read) return;
      Datagram? d;
      while ((d = s.receive()) != null) {
        _incoming.add(utf8.decode(d!.data, allowMalformed: true).replaceAll('\u0000', '').trim());
      }
    });
    return _socket = s;
  }

  @override
  Future<String?> request(String command, {String? expect, Duration timeout = const Duration(milliseconds: 900)}) {
    // команды выполняются строго по очереди: ответы UDP не несут номера запроса
    final result = _queue.then((_) => _send(command, expect, timeout));
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<String?> _send(String command, String? expect, Duration timeout) async {
    final socket = await _open();
    final data = utf8.encode(command);
    for (var attempt = 0; attempt < 2; attempt++) {
      final completer = Completer<String?>();
      final sub = _incoming.stream.listen((text) {
        if (!completer.isCompleted && (expect == null || text.startsWith(expect) || text == 'AUTH_REQUIRED')) completer.complete(text);
      });
      socket.send(data, _host, lampPort);
      final reply = await completer.future.timeout(timeout, onTimeout: () => null);
      await sub.cancel();
      if (reply != null) return reply;
    }
    return null;
  }

  @override
  void close() {
    _socket?.close();
    _socket = null;
    _incoming.close();
  }
}
