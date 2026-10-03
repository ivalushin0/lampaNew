import 'package:flutter_test/flutter_test.dart';
import 'package:lamp_app/preview/recorded_effects.dart';

void main() {
  test('оттенок сдвигается по радуге FastLED, как в прошивке', () {
    expect(RecordedPlayer.shiftHue(0, 0), closeTo(0, 0.01));
    expect(RecordedPlayer.shiftHue(0, 32), closeTo(30, 0.01)); // красный -> оранжевый
    expect(RecordedPlayer.shiftHue(0, 64), closeTo(60, 0.01)); // -> жёлтый
    expect(RecordedPlayer.shiftHue(0, 96), closeTo(120, 0.01)); // -> зелёный
    expect(RecordedPlayer.shiftHue(0, 160), closeTo(240, 0.01)); // -> синий
    expect(RecordedPlayer.shiftHue(240, -160), closeTo(0, 0.01)); // и обратно
    // «Цвет» записан на масштабе 99, лампа стоит на 8: в радуге FastLED это красно-оранжевый (~20°), а не оранжевый
    final h = RecordedPlayer.shiftHue(357, (8 - 99) * 2.55);
    expect(h, inInclusiveRange(15, 25));
  });
}
