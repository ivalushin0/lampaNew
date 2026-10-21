import 'package:flutter_test/flutter_test.dart';
import 'package:lamp_app/core/auth.dart';
import 'package:lamp_app/core/effect_catalog.dart';
import 'package:lamp_app/core/protocol.dart';

void main() {
  test('разбор CURR', () {
    final s = LampState.parse('CURR 87 40 226 50 1 1 1 0 1 21:34:05')!;
    expect(s.effect, 87);
    expect(s.brightness, 40);
    expect(s.speed, 226);
    expect(s.scale, 50);
    expect(s.on, isTrue);
    expect(s.espMode, 1);
    expect(s.timerRunning, isFalse);
    expect(s.buttonEnabled, isTrue);
    expect(s.time, '21:34:05');
    expect(LampState.parse('AUTH_REQUIRED'), isNull);
    expect(LampState.parse('CURR 1 2'), isNull);
  });

  test('разбор ALMS, TMR, FAV', () {
    final a = AlarmsState.parse('ALMS 1 0 0 0 0 0 1 420 430 440 450 460 470 600 3')!;
    expect(a.enabled, [true, false, false, false, false, false, true]);
    expect(a.minutes.first, 420);
    expect(a.minutes.last, 600);
    expect(a.dawnDuration, 15);

    final t = TimerState.parse('TMR 1 0 1795')!;
    expect(t.running, isTrue);
    expect(t.secondsLeft, 1795);

    final c = CycleState.parse('FAV 1 60 0 1 1 0 1')!;
    expect(c.running, isTrue);
    expect(c.interval, 60);
    expect(c.included, [true, false, true]);
    expect(c.command(), 'FAV_SET 1 60 0 1 1 0 1');
  });

  test('команды совпадают с форматом прошивки', () {
    expect(Cmd.alarmTime(0, 420), 'ALM_SET1 420');
    expect(Cmd.alarmOn(6, true), 'ALM_SET7 ON');
    expect(Cmd.timerSet(true, 900), 'TMR_SET 1 0 900');
    // TXT-time=ЧЧ:ММ Д: прошивка требует длину > 15 и день 1..7
    final cmd = Cmd.setTime(DateTime(2026, 10, 5, 7, 5)); // понедельник
    expect(cmd, 'TXT-time=07:05 1');
    expect(cmd.length, greaterThan(15));
  });

  test('ключ и ответ пароля совпадают с прошивкой (sha256)', () {
    // значения посчитаны независимо: python3 hashlib
    final key = deriveKey('secret');
    expect(key, '7484f97ed1d3e8c9fc466eafd4193223c563653c97103bb337c481d463471613');
    expect(authResponse('0123456789abcdef0123456789abcdef', key), '2a791be9dd10f68cc023bbf05f33b92e29138e0d57a4ac378f1288327f35114f');
  });

  test('каталог: 89 эффектов по порядку, названия без латиницы-подмены', () {
    expect(effectCatalog.length, 89);
    for (var i = 0; i < effectCatalog.length; i++) {
      expect(effectCatalog[i].id, i);
    }
    expect(effectCatalog[81].name, 'Дыхание');
    expect(effectCatalog[88].name, 'Бегущая строка');
    // из огней остались 2021, 2020, Парящий и Верховой
    expect(effectCatalog.where((e) => e.name.toLowerCase().contains('огонь') || e.name == 'Пламя').map((e) => e.name).toList(), ['Огонь 2021', 'Огонь 2020', 'Парящий огонь', 'Верховой огонь']);
    final mixed = RegExp(r'[а-яё][a-z]|[a-z][а-яё]', caseSensitive: false);
    for (final e in effectCatalog) {
      expect(mixed.hasMatch(e.name), isFalse, reason: e.name);
    }
  });
}
