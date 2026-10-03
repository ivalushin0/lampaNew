import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lamp_app/core/transport_udp.dart';

void main() {
  test('прошивка уходит multipart-запросом с ключом и размером, прогресс доходит до 100%', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final firmware = List<int>.generate(50000, (i) => i % 251);
    late Map<String, String> query;
    late List<int> body;
    late String contentType;
    server.listen((req) async {
      query = req.uri.queryParameters;
      contentType = req.headers.contentType.toString();
      body = await req.fold<List<int>>([], (a, b) => a..addAll(b));
      req.response.write('OK');
      await req.response.close();
    });
    final progress = <double>[];
    final res = await uploadFirmware('127.0.0.1', server.port, 'abc123', firmware, progress.add);
    await server.close();

    expect(res, 'OK');
    expect(query['key'], 'abc123');
    expect(query['size'], '50000');
    expect(contentType, startsWith('multipart/form-data; boundary='));
    expect(progress.last, 1.0);
    // файл в теле запроса целиком и без искажений
    final text = String.fromCharCodes(body.take(200));
    expect(text, contains('name="firmware"; filename="lamp.bin"'));
    final start = body.indexOf(13, text.indexOf('\r\n\r\n')) + 4;
    expect(body.sublist(start, start + firmware.length), firmware);
  });
}
