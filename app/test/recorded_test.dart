import 'package:flutter_test/flutter_test.dart';
import 'package:lamp_app/core/effect_catalog.dart';
import 'package:lamp_app/preview/recorded_effects.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('кадры с прошивки есть для каждого эффекта из каталога', () async {
    final index = await RecordedEffects.index();
    expect(index, isNotNull);
    for (final e in effectCatalog.where((e) => e.id < index!.defaults.length)) {
      final data = await RecordedEffects.frames(e.id);
      expect(data, isNotNull, reason: e.name);
      expect(data!.length, index!.frames * 16 * 16 * 3, reason: e.name);
    }
  });

  test('проигрыватель идёт по кадрам и сдвигает оттенок по масштабу', () async {
    final index = (await RecordedEffects.index())!;
    final fire = RecordedPlayer(42, (await RecordedEffects.frames(42))!, index, scaleIsColor: true);
    final first = [for (var i = 0; i < 256; i++) fire.colorAt(i)];
    fire.step(0.5);
    expect([for (var i = 0; i < 256; i++) fire.colorAt(i)], isNot(first));

    final color = RecordedPlayer(1, (await RecordedEffects.frames(1))!, index, scaleIsColor: true);
    final base = color.colorAt(100);
    color.scale = index.defaults[1][2] - 33; // примерно на 120 градусов по кругу
    expect(color.colorAt(100), isNot(base));
  });
}
