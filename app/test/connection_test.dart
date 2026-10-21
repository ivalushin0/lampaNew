import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lamp_app/core/effect_catalog.dart';
import 'package:lamp_app/core/effect_info.dart';
import 'package:lamp_app/core/lamp_client.dart';
import 'package:lamp_app/core/transport.dart';
import 'package:lamp_app/core/transport_demo.dart';
import 'package:lamp_app/core/transport_udp.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Лампа, которая не отвечает (выключена или сменила адрес).
class DeadTransport implements LampTransport {
  @override
  Future<String?> request(String command, {String? expect, Duration timeout = const Duration(milliseconds: 900)}) async => null;

  @override
  void close() {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('ползунок: команды уходят во время движения, последняя - финальное значение', () {
    fakeAsync((async) {
      final lamp = DemoTransport();
      final c = LampClient();
      c.connect('10.0.0.5', transport: lamp);
      async.elapse(const Duration(seconds: 1));
      expect(c.status, LampStatus.ready);
      lamp.sent.clear();

      for (var i = 1; i <= 20; i++) {
        c.setBrightness(i * 10); // секунда движения пальцем
        async.elapse(const Duration(milliseconds: 50));
      }
      final during = lamp.sent.where((s) => s.startsWith('BRI')).toList();
      expect(during.first, 'BRI10'); // первое значение - сразу
      expect(during.length, inInclusiveRange(5, 10)); // вслед за пальцем, но не чаще раза в 120 мс

      async.elapse(const Duration(milliseconds: 500));
      expect(lamp.sent.where((s) => s.startsWith('BRI')).last, 'BRI200');
      expect(c.state!.brightness, 200);
      c.dispose();
    });
  });

  test('выбор лампы после смены адреса', () {
    const a = DiscoveredLamp('192.168.1.20', 'Лампа');
    const b = DiscoveredLamp('192.168.1.21', 'Кухня');
    expect(LampClient.pickLamp([a, b], oldHost: '192.168.1.21'), b); // прежний адрес на месте
    expect(LampClient.pickLamp([a, b], oldHost: '192.168.1.5', name: 'Кухня'), b); // по имени
    expect(LampClient.pickLamp([a], oldHost: '192.168.1.5', name: 'Спальня'), a); // единственная в сети
    expect(LampClient.pickLamp([a, b], oldHost: '192.168.1.5'), isNull); // две чужие - не гадаем
    expect(LampClient.pickLamp([a, const DiscoveredLamp('192.168.1.22', 'Лампа')], oldHost: '192.168.1.5', name: 'Лампа'), isNull);
    expect(LampClient.pickLamp([], oldHost: '192.168.1.5'), isNull);
  });

  test('лампа сменила адрес: приложение находит её само', () async {
    SharedPreferences.setMockInitialValues({'host': '10.0.0.5', 'lampName': 'LedLamp 1'});
    final c = LampClient(
      transportFactory: (h) => h == '10.0.0.9' ? DemoTransport() : DeadTransport(),
      discover: () async => [const DiscoveredLamp('10.0.0.9', 'LedLamp 1')],
    );
    await c.connect('10.0.0.5');
    for (var i = 0; i < 100 && c.status != LampStatus.ready; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(c.status, LampStatus.ready);
    expect(c.host, '10.0.0.9');
    final p = await SharedPreferences.getInstance();
    expect(p.getString('host'), '10.0.0.9');
    expect(p.getString('lampName'), 'LedLamp 1');
    c.dispose();
  });

  test('чужие лампы в сети: не переподключаемся наугад', () async {
    final c = LampClient(
      transportFactory: (h) => h == '10.0.0.5' ? DeadTransport() : DemoTransport(),
      discover: () async => [const DiscoveredLamp('10.0.0.8', 'Лампа'), const DiscoveredLamp('10.0.0.9', 'Лампа')],
    );
    await c.connect('10.0.0.5');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(c.status, LampStatus.offline);
    expect(c.host, '10.0.0.5');
    c.dispose();
  });

  test('UDP: запрос после close() возвращает null без исключений', () async {
    final t = UdpTransport('127.0.0.1');
    final queued = t.request('GET', timeout: const Duration(milliseconds: 50)); // стоял в очереди до закрытия
    t.close();
    expect(await queued, isNull);
    expect(await t.request('GET'), isNull);
  });

  test('«Случайно»: другой эффект и случайные настройки к нему', () {
    fakeAsync((async) {
      final lamp = DemoTransport();
      final c = LampClient();
      c.connect('10.0.0.5', transport: lamp);
      async.elapse(const Duration(seconds: 1));
      c.setBrightness(77);
      async.elapse(const Duration(seconds: 1));
      for (var i = 0; i < 10; i++) {
        final before = c.state!.effect;
        lamp.sent.clear();
        c.randomEffect();
        async.elapse(const Duration(seconds: 2));
        final now = lamp.effect;
        expect(now, isNot(before));
        expect(now, lessThan(87)); // часы и бегущая строка не выбираются
        expect(lamp.brightness[now], 77); // яркость, выставленная хозяином, сохраняется
        expect(c.state!.brightness, 77);
        expect(c.state!.effect, now);
        if (now >= 81) {
          final e = effectCatalog[now];
          final spd = int.parse(lamp.sent.firstWhere((s) => s.startsWith('SPD')).substring(3));
          expect(spd, inInclusiveRange(e.speedMin, e.speedMax));
          expect(lamp.sent.any((s) => s.startsWith('RND_')), isFalse); // у мягких эффектов RND_1 не работает
        } else {
          expect(lamp.sent, contains('RND_1'));
        }
      }
      c.dispose();
    });
  });

  test('смена эффектов: без выбранных берутся все, лампа сразу переходит к следующему', () async {
    final lamp = DemoTransport()..fav = 'FAV 0 120 0 0 ${List.filled(effectCatalog.length, '0').join(' ')}';
    final c = LampClient();
    await c.connect('10.0.0.5', transport: lamp);
    await c.selectEffect(5);
    await c.setCycleRunning(true);
    expect(c.cycle!.running, isTrue);
    expect(c.cycle!.included.where((x) => x).length, effectCatalog.where((e) => !e.isUtility).length);
    expect(lamp.fav.startsWith('FAV 1 120'), isTrue);
    expect(lamp.effect, 6); // сразу следующий, не ждём интервал
    await c.setCycleRunning(false);
    expect(lamp.fav.startsWith('FAV 0'), isTrue);
    c.dispose();
  });

  test('смена эффектов: выключенная лампа на «Белом свете» уходит на эффект из списка и не загорается', () async {
    final fire = {for (final e in effectCatalog) e.id: e.category == EffectCategory.fire};
    final lamp = DemoTransport()
      ..effect = 0
      ..on = false
      ..fav = 'FAV 0 30 0 0 ${[for (final e in effectCatalog) fire[e.id]! ? '1' : '0'].join(' ')}';
    final c = LampClient();
    await c.connect('10.0.0.5', transport: lamp);
    await c.setCycleRunning(true);
    expect(lamp.effect, effectCatalog.firstWhere((e) => fire[e.id]!).id);
    expect(lamp.on, isFalse);
    expect(c.cyclePaused, isFalse);
    // хозяин сам выбрал «Белый свет» - смена на паузе, и приложение это показывает
    await c.selectEffect(0);
    expect(c.cyclePaused, isTrue);
    c.dispose();
  });

  test('поворот картинки: читается при подключении, влево от нуля - последний столбец', () async {
    final lamp = DemoTransport();
    final c = LampClient();
    await c.connect('10.0.0.5', transport: lamp);
    expect(c.rotation, 0);
    expect(c.rotationColumns, 16);
    c.setRotation(-1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(lamp.rotation, 15);
    expect(c.rotation, 15);
    c.dispose();
  });
}
