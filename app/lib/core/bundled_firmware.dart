import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

/// Прошивка лампы, вложенная в приложение при сборке в GitHub Actions (assets/firmware/lamp.bin и firmware.json).
class BundledFirmware {
  const BundledFirmware(this.version, this.bytes, this.md5hex);
  final String version;
  final Uint8List bytes;
  final String md5hex;

  /// null - в эту сборку приложения прошивка не вложена (например, локальная сборка).
  static Future<BundledFirmware?> load() async {
    try {
      final info = jsonDecode(await rootBundle.loadString('assets/firmware/firmware.json')) as Map<String, dynamic>;
      final data = await rootBundle.load('assets/firmware/lamp.bin');
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      return BundledFirmware(info['version'] as String, bytes, md5.convert(bytes).toString());
    } catch (_) {
      return null;
    }
  }
}
