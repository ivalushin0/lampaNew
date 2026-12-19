import 'package:flutter_test/flutter_test.dart';
import 'package:lamp_app/core/lamp_client.dart';
import 'package:lamp_app/core/transport_demo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('подключение без пароля и управление', () async {
    final lamp = DemoTransport();
    final c = LampClient();
    await c.connect('10.0.0.5', transport: lamp);
    expect(c.status, LampStatus.ready);
    expect(c.passwordSet, isFalse);
    expect(c.state, isNotNull);
    expect(c.alarms, isNotNull);

    await c.selectEffect(12);
    expect(lamp.effect, 12);
    await c.setPower(false);
    expect(lamp.on, isFalse);

    c.setBrightness(100);
    c.setBrightness(120); // первое значение уходит сразу, последнее - после паузы
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(lamp.brightness[12], 120);
    expect(lamp.sent.where((s) => s.startsWith('BRI')).toList(), ['BRI100', 'BRI120']);

    await c.setAlarm(2, minutes: 450, enabled: true);
    expect(c.alarms!.enabled[2], isTrue);
    expect(c.alarms!.minutes[2], 450);
    c.dispose();
  });

  test('пароль: задать, войти заново, неверный пароль', () async {
    final lamp = DemoTransport();
    final c = LampClient();
    await c.connect('10.0.0.6', transport: lamp);
    expect(await c.changePassword('qwerty1'), isNull);
    expect(c.passwordSet, isTrue);
    c.dispose();

    // новое приложение без сохранённого ключа - нужен пароль
    SharedPreferences.setMockInitialValues({});
    final c2 = LampClient();
    final lamp2 = DemoTransport(password: 'qwerty1');
    await c2.connect('10.0.0.6', transport: lamp2);
    expect(c2.status, LampStatus.needPassword);
    expect(await c2.unlock('wrong'), isFalse);
    expect(c2.error, 'Неверный пароль');
    expect(await c2.unlock('qwerty1'), isTrue);
    expect(c2.status, LampStatus.ready);
    c2.dispose();

    // ключ сохранён - повторное подключение без ввода пароля
    final c3 = LampClient();
    await c3.connect('10.0.0.6', transport: DemoTransport(password: 'qwerty1'));
    expect(c3.status, LampStatus.ready);
    c3.dispose();
  });

  test('Google Home: адрес облака и токен', () async {
    final c = LampClient();
    await c.connect('10.0.0.7', transport: DemoTransport());
    expect((await c.cloudStatus())!.configured, isFalse);
    // без поддерживаемой схемы - отказ
    expect(await c.setCloud('ftp://x', '12345678'), 'Адрес должен начинаться с http:// или https://');
    // http:// принимается, хвостовые слеши отбрасываются
    expect(await c.setCloud('http://lamp-cloud.me.workers.dev/', 'abcdef0123456789'), isNull);
    final s = (await c.cloudStatus())!;
    expect(s.configured, isTrue);
    expect(s.url, 'http://lamp-cloud.me.workers.dev');
    c.dispose();
  });

  test('Google Home: https-адрес облака тоже принимается', () async {
    final c = LampClient();
    await c.connect('10.0.0.8', transport: DemoTransport());
    expect(await c.setCloud('https://lamp-cloud.me.workers.dev/', 'abcdef0123456789'), isNull);
    final s = (await c.cloudStatus())!;
    expect(s.configured, isTrue);
    expect(s.url, 'https://lamp-cloud.me.workers.dev');
    c.dispose();
  });
}
