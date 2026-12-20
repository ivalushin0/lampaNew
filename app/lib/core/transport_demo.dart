import 'dart:async';
import 'dart:math';

import 'auth.dart';
import 'effect_catalog.dart';
import 'transport.dart';

/// Симуляция лампы для демо-режима и тестов: отвечает так же, как прошивка (включая пароль).
class DemoTransport implements LampTransport {
  DemoTransport({String? password}) : _key = password == null ? null : deriveKey(password);

  final _rnd = Random();
  String? _key;
  String? _nonce;
  bool _authorized = false;

  int effect = 83; // Закат
  bool on = true;
  int rotation = 0;
  final brightness = List<int>.filled(effectCatalog.length, 120);
  final speed = List<int>.generate(effectCatalog.length, (i) => (effectCatalog[i].speedMin + effectCatalog[i].speedMax) ~/ 2);
  final scale = List<int>.filled(effectCatalog.length, 50);
  final alarmOn = List<bool>.filled(7, false);
  final alarmMin = List<int>.filled(7, 420);
  int dawn = 3;
  bool timer = false;
  int timerEnd = 0;
  String cloudUrl = '';
  String wifiSsid = '';
  String wifiPassword = '';
  DateTime? wifiSetAt;
  static const demoNets = [('Домашний Wi-Fi', -48, true), ('Домашний Wi-Fi', -70, true), ('Кафе у дома', -74, false), ('TP-LINK 5G', -81, true)];
  String fav = 'FAV 0 60 0 0 ${List.filled(effectCatalog.length, '1').join(' ')}';

  /// Последние полученные команды (для тестов).
  final sent = <String>[];

  @override
  Future<String?> request(String command, {String? expect, Duration timeout = const Duration(milliseconds: 900)}) async {
    await Future<void>.delayed(const Duration(milliseconds: 15));
    sent.add(command);
    final reply = _handle(command.trim());
    if (reply == null || (expect != null && !reply.startsWith(expect) && reply != 'AUTH_REQUIRED')) return null;
    return reply;
  }

  String? _handle(String c) {
    if (c == 'AUTH_REQ') {
      if (_key == null) return 'AUTH_OPEN';
      _nonce = List.generate(32, (_) => _rnd.nextInt(16).toRadixString(16)).join();
      return 'AUTH_NONCE $_nonce';
    }
    if (c.startsWith('AUTH ')) {
      if (_key == null) return 'AUTH_OPEN';
      final ok = _nonce != null && c.substring(5) == authResponse(_nonce!, _key!);
      _nonce = null;
      _authorized = ok;
      return ok ? 'AUTH_OK' : 'AUTH_FAIL';
    }
    if (c.startsWith('PWD_SET')) {
      if (_key != null && !_authorized) return 'AUTH_REQUIRED';
      final k = c.substring(7).trim();
      if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(k)) return 'PWD_BAD';
      _key = k.toLowerCase();
      _authorized = true;
      return 'PWD_OK';
    }
    if (c.startsWith('PWD_CLEAR')) {
      if (_key != null && !_authorized) return 'AUTH_REQUIRED';
      _key = null;
      return 'PWD_OK';
    }
    if (_key != null && !_authorized && !c.startsWith('DISCOVER')) return 'AUTH_REQUIRED';

    int arg(int from) => int.tryParse(c.substring(from).trim()) ?? 0;
    if (c.startsWith('GET')) return _curr();
    if (c.startsWith('EFF')) {
      effect = arg(3).clamp(0, effectCatalog.length - 1);
      return _curr();
    }
    if (c.startsWith('BRI')) {
      brightness[effect] = arg(3).clamp(1, 255);
      return _curr();
    }
    if (c.startsWith('SPD')) {
      speed[effect] = arg(3);
      return _curr();
    }
    if (c.startsWith('SCA')) {
      scale[effect] = arg(3);
      return _curr();
    }
    if (c == 'P_ON' || c == 'P_OFF') {
      on = c == 'P_ON';
      return _curr();
    }
    if (c.startsWith('ALM_SET')) {
      final day = int.parse(c[7]) - 1;
      final rest = c.substring(8).trim();
      if (rest == 'ON' || rest == 'OFF') {
        alarmOn[day] = rest == 'ON';
      } else {
        alarmMin[day] = int.tryParse(rest) ?? alarmMin[day];
      }
      return _alms();
    }
    if (c.startsWith('ALM_GET')) return _alms();
    if (c.startsWith('DAWN')) {
      dawn = arg(4);
      return _alms();
    }
    if (c.startsWith('TMR_SET')) {
      final p = c.split(' ');
      timer = p[1] == '1';
      timerEnd = DateTime.now().millisecondsSinceEpoch ~/ 1000 + int.parse(p[3]);
      return _tmr();
    }
    if (c.startsWith('TMR_GET')) return _tmr();
    if (c.startsWith('FAV_SET')) {
      fav = c.replaceFirst('FAV_SET', 'FAV');
      return fav;
    }
    if (c.startsWith('FAV_GET')) return fav;
    if (c.startsWith('ROT')) {
      if (c.startsWith('ROT ')) rotation = (int.tryParse(c.substring(4)) ?? 0) % 16;
      return 'ROT $rotation 16';
    }
    if (c.startsWith('RND_')) return _curr();
    if (c.startsWith('CLOUD_SET ')) {
      final p = c.split(' ');
      if (p.length < 3 || !(p[1].startsWith('https://') || p[1].startsWith('http://'))) return 'CLOUD_BAD';
      cloudUrl = p[1];
      return 'CLOUD_OK';
    }
    if (c == 'CLOUD_OFF') {
      cloudUrl = '';
      return 'CLOUD_OK';
    }
    if (c == 'WIFI_SCAN') return 'WIFI_SCAN ${demoNets.length}';
    if (c.startsWith('WIFI_ITEM ')) {
      final i = int.tryParse(c.substring(10)) ?? -1;
      if (i < 0 || i >= demoNets.length) return 'WIFI_ITEM -1';
      final n = demoNets[i];
      return 'WIFI_ITEM $i ${n.$2} ${n.$3 ? 1 : 0} ${n.$1}';
    }
    if (c.startsWith('WIFI_SET ')) {
      final p = c.substring(9).split('\t');
      wifiSsid = p.first;
      wifiPassword = p.length > 1 ? p[1] : '';
      wifiSetAt = DateTime.now();
      return 'WIFI_OK';
    }
    if (c == 'WIFI_STATUS') {
      var stage = wifiSsid.isEmpty ? 0 : 1;
      if (wifiSetAt != null && DateTime.now().difference(wifiSetAt!) > const Duration(seconds: 2)) {
        stage = wifiPassword == 'wrongpass' ? 3 : 2;
      }
      return 'WIFI_STATUS 1 1 $stage ${stage == 2 ? '192.168.1.77' : '192.168.4.1'} $wifiSsid';
    }
    if (c == 'FACTORY_RESET') {
      _key = null;
      return 'RESET_OK';
    }
    if (c == 'VER') return 'VER 2.87in1-lampanew-demo';
    if (c == 'CLOUD_GET') return 'CLOUD ${cloudUrl.isEmpty ? 0 : 1} ${cloudUrl.isEmpty ? 0 : 200} $cloudUrl';
    return c;
  }

  String _curr() {
    final t = DateTime.now();
    final time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
    return 'CURR $effect ${brightness[effect]} ${speed[effect]} ${scale[effect]} ${on ? 1 : 0} 1 1 ${timer ? 1 : 0} 1 $time';
  }

  String _alms() => 'ALMS ${alarmOn.map((e) => e ? 1 : 0).join(' ')} ${alarmMin.join(' ')} $dawn';

  String _tmr() {
    final left = timer ? max(0, timerEnd - DateTime.now().millisecondsSinceEpoch ~/ 1000) : 0;
    if (left == 0) timer = false;
    return 'TMR ${timer ? 1 : 0} 0 $left';
  }

  @override
  void close() {}
}
