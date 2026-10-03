import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'protocol.dart';
import 'transport.dart';

LampTransport createUdpTransport(String host) => UdpTransport(host);

bool get udpSupported => true;

/// Отправляет файл прошивки лампе (fwupdate.ino): multipart POST с прогрессом. Возвращает ответ лампы ("OK" или "ERROR ...").
Future<String> uploadFirmware(String host, int port, String key, List<int> bytes, void Function(double) onProgress) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final uri = Uri.http('$host:$port', '/update', {'key': key, 'size': '${bytes.length}'});
    final req = await client.postUrl(uri);
    const boundary = 'lampFirmwareBoundary7MA4YWxk';
    final head = utf8.encode(
      '--$boundary\r\nContent-Disposition: form-data; name="firmware"; filename="lamp.bin"\r\n'
      'Content-Type: application/octet-stream\r\n\r\n',
    );
    final tail = utf8.encode('\r\n--$boundary--\r\n');
    req.headers.set(HttpHeaders.contentTypeHeader, 'multipart/form-data; boundary=$boundary');
    req.contentLength = head.length + bytes.length + tail.length;
    req.add(head);
    const chunk = 4096;
    for (var i = 0; i < bytes.length; i += chunk) {
      req.add(bytes.sublist(i, i + chunk > bytes.length ? bytes.length : i + chunk));
      await req.flush();
      onProgress((i + chunk).clamp(0, bytes.length) / bytes.length);
    }
    req.add(tail);
    final res = await req.close().timeout(const Duration(seconds: 60));
    return (await res.transform(utf8.decoder).join()).trim();
  } finally {
    client.close(force: true);
  }
}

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

  /// После close() запросы из очереди не открывают новый сокет, а сразу возвращают null.
  bool _closed = false;

  Future<RawDatagramSocket?> _open() async {
    final existing = _socket;
    if (existing != null) return existing;
    if (_closed) return null;
    final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    if (_closed) {
      s.close(); // транспорт закрыли, пока открывался сокет
      return null;
    }
    s.listen((e) {
      if (e != RawSocketEvent.read) return;
      Datagram? d;
      while ((d = s.receive()) != null) {
        if (!_incoming.isClosed) _incoming.add(utf8.decode(d!.data, allowMalformed: true).replaceAll('\u0000', '').trim());
      }
    });
    return _socket = s;
  }

  @override
  Future<String?> request(String command, {String? expect, Duration timeout = const Duration(milliseconds: 900)}) {
    if (_closed) return Future.value(null);
    // команды выполняются строго по очереди: ответы UDP не несут номера запроса
    final result = _queue.then((_) => _send(command, expect, timeout));
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<String?> _send(String command, String? expect, Duration timeout) async {
    final socket = await _open();
    if (socket == null || _closed) return null;
    final data = utf8.encode(command);
    for (var attempt = 0; attempt < 2; attempt++) {
      if (_closed) return null;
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
    _closed = true;
    _socket?.close();
    _socket = null;
    _incoming.close();
  }
}
