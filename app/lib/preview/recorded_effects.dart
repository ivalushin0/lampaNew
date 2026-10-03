import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:flutter/painting.dart' show HSVColor;
import 'package:flutter/services.dart' show rootBundle;

import 'effect_renderer.dart';

/// Кадры, записанные с настоящего кода прошивки (firmware/tests/fxhost) на заводских настройках эффекта.
/// Файл эффекта - assets/effects/N.rgb: кадры 16x16 подряд, строки сверху вниз, по 3 байта RGB.
class RecordedIndex {
  RecordedIndex(this.fps, this.frames, this.defaults);
  final int fps;
  final int frames;

  /// Яркость, скорость и масштаб, на которых записан эффект.
  final List<List<int>> defaults;
}

class RecordedEffects {
  static Future<RecordedIndex?>? _index;
  static final _frames = <int, Future<Uint8List?>>{};

  static Future<RecordedIndex?> index() => _index ??= _loadIndex();

  static Future<RecordedIndex?> _loadIndex() async {
    try {
      final j = jsonDecode(await rootBundle.loadString('assets/effects/index.json')) as Map<String, dynamic>;
      final defaults = [for (final d in j['defaults'] as List) (d as List).cast<int>()];
      return RecordedIndex(j['fps'] as int, j['frames'] as int, defaults);
    } catch (_) {
      return null; // кадры не собраны - превью останется упрощённым
    }
  }

  static Future<Uint8List?> frames(int effect) => _frames[effect] ??= _loadFrames(effect);

  static Future<Uint8List?> _loadFrames(int effect) async {
    try {
      final data = await rootBundle.load('assets/effects/$effect.rgb');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (_) {
      return null;
    }
  }
}

/// Проигрыватель записанных кадров с тем же интерфейсом, что у упрощённого EffectRenderer.
class RecordedPlayer implements FrameSource {
  RecordedPlayer(this.effect, this.data, this.index, {required this.scaleIsColor, this.scale, this.speed});

  final int effect;
  final Uint8List data;
  final RecordedIndex index;
  final bool scaleIsColor;

  /// Масштаб и скорость с лампы (сырые значения прошивки) или null - как при записи.
  int? scale;
  int? speed;

  static const _px = EffectRenderer.size * EffectRenderer.size;
  double _pos = 0;
  int _frame = 0;
  final _shifted = <int, Color>{};
  int _shiftedFrame = -1;

  int get _frameCount => data.length ~/ (_px * 3);

  List<int> get _def => effect < index.defaults.length ? index.defaults[effect] : const [128, 128, 50];

  /// Во сколько раз эффект на лампе идёт быстрее записи. Для эффектов от «Матрицы» (38) скорость в прошивке -
  /// это пауза между кадрами 256 - Speed мс; у шумовых (0-11) скорость - множитель движения.
  double get _rate {
    final s = speed;
    if (s == null) return 1;
    final d = _def[1];
    double r;
    if (effect >= 38) {
      r = (256 - d) / (256 - s).clamp(1, 255);
    } else if (effect <= 11) {
      r = s / d.clamp(1, 255);
    } else {
      return 1;
    }
    return r.clamp(0.3, 3.0);
  }

  /// Сдвиг оттенка, если масштаб у эффекта задаёт цвет (CHSV(scale * 2.55, ...) в прошивке).
  double get _hueShift {
    final s = scale;
    if (!scaleIsColor || s == null) return 0;
    return (s - _def[2]) * 2.55 / 256 * 360;
  }

  void step(double dt) {
    final n = _frameCount;
    if (n == 0) return;
    _pos += dt * _rate * index.fps;
    _frame = _pos.floor() % n;
  }

  @override
  Color colorAt(int i) {
    final o = (_frame * _px + i) * 3;
    final c = Color.fromARGB(255, data[o], data[o + 1], data[o + 2]);
    final shift = _hueShift;
    if (shift.abs() < 1) return c;
    if (_shiftedFrame != _frame) {
      _shifted.clear();
      _shiftedFrame = _frame;
    }
    return _shifted.putIfAbsent(i, () {
      final hsv = HSVColor.fromColor(c);
      return hsv.withHue((hsv.hue + shift) % 360).toColor();
    });
  }

  @override
  Color get average {
    double sr = 0, sg = 0, sb = 0;
    for (var i = 0; i < _px; i++) {
      final c = colorAt(i);
      sr += c.r;
      sg += c.g;
      sb += c.b;
    }
    return Color.fromARGB(255, (sr / _px * 255).round(), (sg / _px * 255).round(), (sb / _px * 255).round());
  }
}
