import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Color;

/// Источник кадров 16x16 для превью: строки сверху вниз.
abstract class FrameSource {
  Color colorAt(int i);

  /// Средний цвет кадра - для свечения вокруг превью.
  Color get average;
}

/// Упрощённая симуляция эффектов лампы на матрице 16x16 для превью в приложении.
/// Основное превью - записанные кадры настоящей прошивки (recorded_effects.dart); симуляция нужна,
/// пока кадры загружаются, и если их нет в сборке.
class EffectRenderer implements FrameSource {
  EffectRenderer(this.effect, {this.scale = 50, this.speed = 0.5}) : _fx = _create(effect);

  static const int size = 16;
  final int effect;

  /// Масштаб эффекта 1..100 (у "цветных" эффектов - оттенок).
  int scale;

  /// Нормализованная скорость 0..1.
  double speed;

  final _Fx _fx;
  final Float32List r = Float32List(size * size);
  final Float32List g = Float32List(size * size);
  final Float32List b = Float32List(size * size);
  double _t = 0;

  void step(double dt) {
    final k = 0.35 + speed * 1.3;
    _t += dt * k;
    _fx.frame(this, _t, dt * k);
  }

  @override
  Color colorAt(int i) => Color.fromARGB(255, (r[i].clamp(0, 1) * 255).round(), (g[i].clamp(0, 1) * 255).round(), (b[i].clamp(0, 1) * 255).round());

  @override
  Color get average {
    double sr = 0, sg = 0, sb = 0;
    for (var i = 0; i < size * size; i++) {
      sr += r[i].clamp(0, 1);
      sg += g[i].clamp(0, 1);
      sb += b[i].clamp(0, 1);
    }
    const n = size * size;
    return Color.fromARGB(255, (sr / n * 255).round(), (sg / n * 255).round(), (sb / n * 255).round());
  }

  void set(int x, int y, List<double> c) {
    if (x < 0 || y < 0 || x >= size || y >= size) return;
    final i = y * size + x;
    r[i] = c[0];
    g[i] = c[1];
    b[i] = c[2];
  }

  void add(int x, int y, List<double> c, double k) {
    if (x < 0 || y < 0 || x >= size || y >= size) return;
    final i = y * size + x;
    r[i] += c[0] * k;
    g[i] += c[1] * k;
    b[i] += c[2] * k;
  }

  void fade(double k) {
    for (var i = 0; i < size * size; i++) {
      r[i] *= k;
      g[i] *= k;
      b[i] *= k;
    }
  }

  void clear() {
    r.fillRange(0, r.length, 0);
    g.fillRange(0, g.length, 0);
    b.fillRange(0, b.length, 0);
  }

  /// Мягкая точка с дробными координатами.
  void blob(double cx, double cy, double radius, List<double> c, [double k = 1]) {
    final r2 = radius * radius;
    for (var y = (cy - radius * 2.5).floor(); y <= (cy + radius * 2.5).ceil(); y++) {
      for (var x = (cx - radius * 2.5).floor(); x <= (cx + radius * 2.5).ceil(); x++) {
        final dx = x - cx, dy = y - cy;
        final q = 1 + (dx * dx + dy * dy) / r2;
        add(x, y, c, k / (q * q));
      }
    }
  }

  static _Fx _create(int id) {
    switch (id) {
      case 0:
        return _Solid((t, s) => [1.0, 0.86, 0.7]);
      case 1:
        return _Solid((t, s) => hsv(s / 100, 1, 1));
      case 2:
        return _Solid((t, s) => hsv(t * 0.05, 1, 1));
      case 3:
        return _Noise(_rainbow, zoom: 0.18, flow: 0.9);
      case 4:
        return _Noise(
          const [
            [0.05, 0.1, 0.5],
            [0.3, 0.5, 1.0],
            [1, 1, 1],
            [0.3, 0.5, 1.0],
          ],
          zoom: 0.08,
          flow: 0.15,
        );
      case 5:
        return _Noise(_lava, zoom: 0.1, flow: 0.35);
      case 6:
        return _Noise(
          const [
            [0.5, 0, 1],
            [1, 0.1, 0.5],
            [0.1, 0.2, 1],
            [1, 0.6, 0],
          ],
          zoom: 0.12,
          flow: 0.5,
        );
      case 7:
        return _Noise(_rainbow, zoom: 0.06, flow: 0.4);
      case 8:
        return _Noise(
          const [
            [0, 0.5, 0.6],
            [0.1, 0.1, 0.8],
            [0.5, 0, 0.6],
            [0.1, 0.7, 0.2],
          ],
          zoom: 0.1,
          flow: 0.3,
        );
      case 9:
        return _Noise(
          const [
            [1, 1, 1],
            [0, 0, 0],
            [1, 1, 1],
            [0, 0, 0],
          ],
          zoom: 0.07,
          flow: 0.25,
        );
      case 10:
        return _Noise(
          const [
            [0, 0.25, 0],
            [0.2, 0.6, 0.1],
            [0.5, 0.8, 0.2],
            [0, 0.4, 0.1],
          ],
          zoom: 0.1,
          flow: 0.25,
        );
      case 11:
      case 20:
        return _Noise(
          const [
            [0, 0.05, 0.3],
            [0, 0.3, 0.8],
            [0, 0.7, 0.9],
            [0.6, 0.9, 1],
          ],
          zoom: 0.09,
          flow: 0.25,
        );
      case 21:
        return _Noise(
          const [
            [0.1, 0, 0.2],
            [0.4, 0.1, 0.6],
            [0.05, 0, 0.1],
            [0.6, 0.3, 0.8],
          ],
          zoom: 0.1,
          flow: 0.3,
        );
      case 32:
        return _Aurora();
      case 33:
        return _Noise(
          const [
            [0.9, 0.2, 1],
            [0.2, 0.3, 1],
            [1, 0.3, 0.6],
            [0.4, 0, 0.8],
          ],
          zoom: 0.14,
          flow: 0.6,
        );
      case 66:
        return _Noise(
          const [
            [0, 0, 0],
            [0.4, 0.4, 0.45],
            [0.8, 0.8, 0.85],
            [0.2, 0.2, 0.25],
          ],
          zoom: 0.1,
          flow: 0.35,
          rise: 1,
        );
      case 67:
        return _Noise(_rainbow, zoom: 0.1, flow: 0.35, rise: 1, dark: true);
      case 68:
      case 28:
      case 30:
      case 22:
        return _Noise(_rainbow, zoom: 0.15, flow: 0.7, dark: true);
      case 69:
        return _Waves();
      case 31:
      case 34:
      case 35:
      case 36:
      case 29:
      case 17:
        return _Blobs(
          id == 34
              ? _lava
              : (id == 35 || id == 36
                    ? const [
                        [0.1, 0.3, 1],
                        [0.1, 0.9, 0.9],
                      ]
                    : _rainbow),
          count: id == 17 ? 5 : 4,
        );
      case 18:
      case 19:
      case 39:
      case 40:
      case 41:
      case 42:
      case 61:
      case 62:
        return _Fire(_firePal);
      case 43:
        return _Fire(_firePal, swirl: true);
      case 44:
        return _Fire(_rainbow, swirl: true);
      case 45:
      case 46:
        return _Fire(const [
          [0, 0, 0],
          [0.5, 0, 0],
          [1, 0.2, 0],
          [1, 0.6, 0.1],
        ], bubbles: true);
      case 37:
      case 73:
      case 75:
        return _Rain([0.3, 0.5, 1], drops: 3);
      case 74:
        return _Rain([0.3, 0.5, 1], drops: 4, storm: true);
      case 76:
        return _Rain(null, drops: 3);
      case 77:
        return _Rain([1, 1, 1], drops: 2, snow: true);
      case 78:
        return _Rain([0.9, 0.9, 1], drops: 2, snow: true, wind: 0.6);
      case 47:
      case 48:
        return _Rain([0.4, 0.7, 1], drops: 8, trail: 0.8);
      case 49:
        return _Noise(
          const [
            [0, 0.3, 0.6],
            [0, 0.6, 0.9],
            [0.6, 1, 1],
            [0, 0.4, 0.8],
          ],
          zoom: 0.2,
          flow: 0.4,
        );
      case 50:
      case 51:
      case 52:
      case 53:
        return _Pulse(id == 51 ? null : (id == 52 ? const [1, 1, 1] : null), mono: id == 50);
      case 38:
        return _Rain([0.2, 1, 0.3], drops: 3, trail: 0.85);
      case 56:
      case 57:
      case 58:
      case 59:
      case 63:
        return _Comets(id == 58 ? 2 : (id == 59 ? 3 : 1), mono: id == 57);
      case 85:
        return _Breathing();
      case 86:
        return _Candle();
      case 87:
        return _Sunset();
      case 88:
        return _SoftFireworks();
      case 89:
        return _Galaxy();
      case 90:
        return _Jellyfish();
      case 64:
      case 65:
      case 70:
      case 83:
      case 14:
        return _Sparkles(soft: id != 70);
      case 80:
      case 81:
      case 25:
      case 26:
      case 55:
      case 54:
        return _Movers(count: id == 81 ? 6 : 8, trail: id == 81 ? 0.85 : 0.6, mono: id == 26);
      case 91:
      case 92:
        return _Solid((t, s) => hsv(s / 100, 0.8, 0.5 + 0.2 * sin(t * 2)));
      default:
        return _Movers(count: 6, trail: 0.75);
    }
  }
}

// ------------------------------------------------------------ утилиты

List<double> hsv(double h, double s, double v) {
  h = (h % 1 + 1) % 1 * 6;
  final i = h.floor();
  final f = h - i;
  final p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f));
  switch (i) {
    case 0:
      return [v, t, p];
    case 1:
      return [q, v, p];
    case 2:
      return [p, v, t];
    case 3:
      return [p, q, v];
    case 4:
      return [t, p, v];
    default:
      return [v, p, q];
  }
}

List<double> palette(List<List<double>> pal, double x, {bool wrap = true}) {
  x = wrap ? (x % 1 + 1) % 1 : x.clamp(0, 0.9999);
  final n = wrap ? pal.length : pal.length - 1;
  final f = x * n;
  final i = f.floor();
  final k = f - i;
  final a = pal[i % pal.length], c = pal[(i + 1) % pal.length];
  return [a[0] + (c[0] - a[0]) * k, a[1] + (c[1] - a[1]) * k, a[2] + (c[2] - a[2]) * k];
}

const _rainbow = [
  [1.0, 0.0, 0.0],
  [1.0, 0.8, 0.0],
  [0.0, 1.0, 0.2],
  [0.0, 0.6, 1.0],
  [0.6, 0.0, 1.0],
  [1.0, 0.0, 0.6],
];
const _lava = [
  [0.0, 0.0, 0.0],
  [0.6, 0.0, 0.0],
  [1.0, 0.3, 0.0],
  [1.0, 0.8, 0.2],
  [0.6, 0.0, 0.0],
];
const _firePal = [
  [0.0, 0.0, 0.0],
  [0.6, 0.02, 0.0],
  [1.0, 0.3, 0.0],
  [1.0, 0.75, 0.15],
  [1.0, 1.0, 0.7],
];

final _perm = List<int>.generate(512, (i) => (i * 2654435761 >> 7) & 255);

double _hash(int x, int y, int z) => _perm[(_perm[(_perm[x & 255] + y) & 255] + z) & 255] / 255.0;

double _smooth(double t) => t * t * (3 - 2 * t);

/// Гладкий шум 0..1.
double noise3(double x, double y, double z) {
  final xi = x.floor(), yi = y.floor(), zi = z.floor();
  final xf = _smooth(x - xi), yf = _smooth(y - yi), zf = _smooth(z - zi);
  double l(double a, double b, double t) => a + (b - a) * t;
  double c(int dx, int dy, int dz) => _hash(xi + dx, yi + dy, zi + dz);
  return l(l(l(c(0, 0, 0), c(1, 0, 0), xf), l(c(0, 1, 0), c(1, 1, 0), xf), yf), l(l(c(0, 0, 1), c(1, 0, 1), xf), l(c(0, 1, 1), c(1, 1, 1), xf), yf), zf);
}

const double _c = (EffectRenderer.size - 1) / 2;
const double _rmax = EffectRenderer.size / 2;
final _rnd = Random(7);

abstract class _Fx {
  void frame(EffectRenderer m, double t, double dt);
}

// ------------------------------------------------------------ эффекты-приближения

class _Solid extends _Fx {
  _Solid(this.color);
  final List<double> Function(double t, int scale) color;
  @override
  void frame(EffectRenderer m, double t, double dt) {
    final c = color(t, m.scale);
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        m.set(x, y, c);
      }
    }
  }
}

class _Noise extends _Fx {
  _Noise(this.pal, {required this.zoom, required this.flow, this.rise = 0, this.dark = false});
  final List<List<double>> pal;
  final double zoom, flow, rise;
  final bool dark;
  @override
  void frame(EffectRenderer m, double t, double dt) {
    final z = zoom * (0.6 + m.scale / 80);
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        final n = noise3(x * z * 4, (y - t * rise * 3) * z * 4, t * flow);
        final c = palette(pal, n * 1.6 + t * 0.03);
        final v = dark ? pow(noise3(x * 0.3, y * 0.3, t * flow * 0.7 + 50), 1.5) * 1.6 : 1.0;
        m.set(x, y, [c[0] * v, c[1] * v, c[2] * v]);
      }
    }
  }
}

class _Aurora extends _Fx {
  @override
  void frame(EffectRenderer m, double t, double dt) {
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        final band = noise3(x * 0.15, t * 0.25, 3) * 16;
        final d = (y - band).abs();
        final v = 1 / (1 + d * d * 0.15);
        final c = palette(const [
          [0.0, 1.0, 0.4],
          [0.0, 0.6, 1.0],
          [0.6, 0.1, 1.0],
        ], x / 24 + t * 0.03);
        m.set(x, y, [c[0] * v, c[1] * v, c[2] * v]);
      }
    }
  }
}

class _Waves extends _Fx {
  @override
  void frame(EffectRenderer m, double t, double dt) {
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        final w = sin(x * 0.5 + t * 2) * 3 + 8;
        final v = (1 - ((y - w).abs() / 6)).clamp(0.0, 1.0);
        final c = hsv(m.scale / 100 + y / 40, 0.9, v);
        m.set(x, y, c);
      }
    }
  }
}

class _Blobs extends _Fx {
  _Blobs(this.pal, {this.count = 4});
  final List<List<double>> pal;
  final int count;
  @override
  void frame(EffectRenderer m, double t, double dt) {
    m.clear();
    for (var i = 0; i < count; i++) {
      final x = _c + sin(t * (0.4 + i * 0.13) + i * 2) * 5;
      final y = _c + cos(t * (0.3 + i * 0.11) + i) * 6;
      m.blob(x, y, 3.2, palette(pal, i / count + t * 0.02), 0.9);
    }
  }
}

class _Fire extends _Fx {
  _Fire(this.pal, {this.swirl = false, this.bubbles = false});
  final List<List<double>> pal;
  final bool swirl, bubbles;
  @override
  void frame(EffectRenderer m, double t, double dt) {
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        final h = y / 15; // 0 - низ
        final xs = swirl ? x + sin(t * 1.5 + y * 0.4) * 2 : x.toDouble();
        final n = noise3(xs * 0.35, y * 0.3 - t * 2.2, t * 0.5);
        var v = (1 - h * 1.15) + (n - 0.5) * 0.9;
        if (bubbles) v = 0.25 + n * 0.8 - h * 0.3;
        m.set(x, 15 - y, palette(pal, v.clamp(0.0, 1.0) * 0.999, wrap: swirl && pal == _rainbow));
      }
    }
  }
}

class _Rain extends _Fx {
  _Rain(this.color, {required this.drops, this.snow = false, this.storm = false, this.wind = 0, this.trail = 0.7});
  final List<double>? color;
  final int drops;
  final bool snow, storm;
  final double wind, trail;
  final _p = <List<double>>[];
  double _flash = 0;
  @override
  void frame(EffectRenderer m, double t, double dt) {
    m.fade(snow ? 0.55 : trail);
    if (_rnd.nextDouble() < drops * dt * 3) _p.add([_rnd.nextDouble() * 16, -1, _rnd.nextDouble()]);
    final sp = snow ? 4.0 : 12.0;
    for (final p in _p) {
      p[1] += dt * sp * (snow ? 0.7 + p[2] * 0.6 : 1);
      p[0] += dt * (wind * sp + (snow ? sin(t * 3 + p[2] * 10) * 0.8 : 0));
      final c = color ?? hsv(p[2], 1, 1);
      if (snow) {
        m.blob(p[0], p[1], 0.6, c, 0.9);
      } else {
        m.add(p[0].floor(), p[1].floor(), c, 1);
      }
    }
    _p.removeWhere((p) => p[1] > 17);
    if (storm) {
      if (_rnd.nextDouble() < dt * 0.6) _flash = 1;
      _flash *= 0.8;
      if (_flash > 0.05) {
        for (var i = 0; i < 256; i++) {
          m.r[i] += _flash * 0.8;
          m.g[i] += _flash * 0.8;
          m.b[i] += _flash;
        }
      }
    }
  }
}

class _Pulse extends _Fx {
  _Pulse(this.color, {this.mono = false});
  final List<double>? color;
  final bool mono;
  final _rings = <List<double>>[];
  @override
  void frame(EffectRenderer m, double t, double dt) {
    m.fade(0.6);
    if (_rings.isEmpty || _rings.last[0] > 3) _rings.add([0, _rnd.nextDouble(), _c + (_rnd.nextDouble() - .5) * 6, _c + (_rnd.nextDouble() - .5) * 6]);
    for (final ring in _rings) {
      ring[0] += dt * 6;
      final c = color ?? (mono ? hsv(m.scale / 100, 1, 1) : hsv(ring[1], 1, 1));
      for (var y = 0; y < 16; y++) {
        for (var x = 0; x < 16; x++) {
          final d = sqrt(pow(x - ring[2], 2) + pow(y - ring[3], 2));
          final q = (d - ring[0]) / 1.2;
          m.add(x, y, c, (1 - ring[0] / 12).clamp(0, 1) / (1 + q * q));
        }
      }
    }
    _rings.removeWhere((r) => r[0] > 12);
  }
}

class _Comets extends _Fx {
  _Comets(this.count, {this.mono = false});
  final int count;
  final bool mono;
  @override
  void frame(EffectRenderer m, double t, double dt) {
    m.fade(0.82);
    for (var i = 0; i < count; i++) {
      final a = t * 1.6 + i * 2 * pi / count;
      final rr = 3 + sin(t * 0.7 + i) * 3;
      final c = mono ? hsv(m.scale / 100, 1, 1) : hsv(t * 0.1 + i / count, 1, 1);
      m.blob(_c + cos(a) * rr, _c + sin(a) * rr, 0.8, c, 1);
    }
  }
}

class _Sparkles extends _Fx {
  _Sparkles({this.soft = true});
  final bool soft;
  @override
  void frame(EffectRenderer m, double t, double dt) {
    m.fade(soft ? 0.85 : 0.7);
    for (var i = 0; i < 1 + m.scale ~/ 25; i++) {
      if (_rnd.nextDouble() < 0.6) m.add(_rnd.nextInt(16), _rnd.nextInt(16), hsv(_rnd.nextDouble(), 0.9, 1), 1);
    }
  }
}

class _Movers extends _Fx {
  _Movers({required this.count, required this.trail, this.mono = false});
  final int count;
  final double trail;
  final bool mono;
  final _p = <List<double>>[];
  @override
  void frame(EffectRenderer m, double t, double dt) {
    while (_p.length < count) {
      _p.add([_rnd.nextDouble() * 15, _rnd.nextDouble() * 15, (_rnd.nextDouble() - .5) * 6, (_rnd.nextDouble() - .5) * 6, _rnd.nextDouble()]);
    }
    m.fade(trail);
    for (final p in _p) {
      p[0] += p[2] * dt;
      p[1] += p[3] * dt;
      if (p[0] < 0 || p[0] > 15) p[2] = -p[2];
      if (p[1] < 0 || p[1] > 15) p[3] = -p[3];
      final c = mono ? hsv(m.scale / 100, 0.8, 1) : hsv(p[4] + t * 0.02, 0.9, 1);
      m.blob(p[0], p[1], 0.7, c, 0.8);
    }
  }
}

// ------------------------------------------------------------ новые эффекты (как в effectsSoft.ino)

double _radius(int x, int y) => sqrt(pow(x - _c, 2) + pow(y - _c, 2)) / _rmax;

class _Breathing extends _Fx {
  double _phase = -1.57;
  @override
  void frame(EffectRenderer m, double t, double dt) {
    _phase += dt * 0.66;
    final v = (exp(sin(_phase)) - 0.36788) * 0.4254;
    final hue = m.scale * 2.55 / 255;
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        final r = _radius(x, y);
        m.set(x, y, hsv(hue + r * 10 / 255, 0.94, (6 + 249 * v * (1 - 0.45 * r)) / 255));
      }
    }
  }
}

class _Candle extends _Fx {
  double _flick = 0.7;
  @override
  void frame(EffectRenderer m, double t, double dt) {
    final strength = m.scale / 100;
    final target = 0.7 + (noise3(t * 2.2, 0, 0) - 0.5) * 0.9 * strength * 2;
    _flick += (target - _flick) * 0.25;
    final sway = (noise3(0, t * 1.1, 5) - 0.5) * 1.6 * strength * 2;
    const rr = _rmax * _rmax * 0.8;
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        final dx = x - _c - sway, dy = y - _c;
        final k = 1 + 3 * (dx * dx + dy * dy * 0.7) / rr;
        final core = 1 / (k * k);
        m.set(x, y, hsv((12 + 16 * core) / 255, (255 - 150 * core * core) / 255, (_flick * core).clamp(0.0, 1.0)));
      }
    }
  }
}

class _Sunset extends _Fx {
  static const _pal = [
    [0.02, 0.0, 0.12],
    [0.31, 0.0, 0.43],
    [0.78, 0.12, 0.27],
    [1.0, 0.43, 0.04],
    [1.0, 0.78, 0.31],
  ];
  @override
  void frame(EffectRenderer m, double t, double dt) {
    final sun = (sin(t * (0.08 + m.scale * 0.004)) + 1) / 2;
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        final yf = (15 - y) / 15;
        final idx = (yf * 95 + sun * 160) / 255 + (noise3(x * 0.3, y * 0.3, t * 0.2) - 0.5) * 0.06;
        final c = palette(_pal, idx, wrap: false);
        final v = 1 - 0.27 * _radius(x, y);
        m.set(x, y, [c[0] * v, c[1] * v, c[2] * v]);
      }
    }
  }
}

class _SoftFireworks extends _Fx {
  final _b = <List<double>>[]; // x, y, r, life, hue
  @override
  void frame(EffectRenderer m, double t, double dt) {
    m.fade(170 / 255);
    if (_b.length < 3 && _rnd.nextDouble() < (4 + m.scale / 5) / 255 * 8) {
      _b.add([_c + (_rnd.nextDouble() - .5) * 9.6, _c + (_rnd.nextDouble() - .5) * 9.6, 0, 1, _rnd.nextDouble()]);
    }
    for (final b in _b) {
      b[2] += 0.28 * dt * 30;
      b[3] -= 0.022 * dt * 30;
      if (b[3] <= 0) continue;
      for (var y = 0; y < 16; y++) {
        for (var x = 0; x < 16; x++) {
          final d = sqrt(pow(x - b[0], 2) + pow(y - b[1], 2));
          final ring = (d - b[2]) / 1.4;
          var v = 1 / ((1 + ring * ring) * (1 + ring * ring)) + 0.6 * b[3] * b[3] / (1 + d * d);
          v *= b[3];
          if (v < 0.02) continue;
          m.add(x, y, hsv(b[4] + d * 4 / 255, 0.9, 1), v.clamp(0, 1));
        }
      }
    }
    _b.removeWhere((b) => b[3] <= 0);
  }
}

class _Galaxy extends _Fx {
  @override
  void frame(EffectRenderer m, double t, double dt) {
    final rot = t * 15;
    final base = m.scale * 2.55 / 255;
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        final dx = x - _c, dy = y - _c;
        final r = sqrt(dx * dx + dy * dy) / _rmax;
        final th = (atan2(dy, dx) + pi) * 40.74;
        var arm = (sin((th * 2 + r * 70 - rot) / 256 * 2 * pi) + 1) / 2;
        arm = arm * arm;
        final core = 1 / (1 + r * r * 18);
        final v = (core + arm * (1 - 0.7 * r) * 0.8).clamp(0.0, 1.0);
        m.set(x, y, hsv(base + r * 40 / 255, (255 - 200 * core) / 255, v));
      }
    }
  }
}

class _Jellyfish extends _Fx {
  final _j = List.generate(4, (i) => [_rnd.nextDouble() * 15, _rnd.nextDouble() * 15, _rnd.nextDouble() * 6.28, _rnd.nextDouble() * 40 / 255]);
  @override
  void frame(EffectRenderer m, double t, double dt) {
    m.clear();
    final base = m.scale * 2.55 / 255;
    final f = dt * 30;
    for (var i = 0; i < _j.length; i++) {
      final j = _j[i];
      j[2] += 0.12 * f;
      final pulse = (sin(j[2]) + 1) / 2;
      final size = _rmax * 0.45 * (0.75 + 0.35 * pulse);
      j[1] -= (0.03 + 0.05 * (1 - pulse)) * f; // в превью медузы всплывают вверх экрана
      j[0] += sin(j[2] * 0.3 + i) * 0.02 * f;
      if (j[1] < -size * 2) {
        j[0] = _rnd.nextDouble() * 15;
        j[1] = 17;
        j[3] = _rnd.nextDouble() * 40 / 255;
      }
      final c = hsv(base + j[3], 200 / 255, 1);
      for (var y = 0; y < 16; y++) {
        for (var x = 0; x < 16; x++) {
          final dx = x - j[0];
          var dy = y - j[1];
          dy = dy > 0 ? dy * 0.45 : dy * 1.2; // шлейф вниз
          final k = 1 + (dx * dx + dy * dy) / (size * size);
          final v = 1 / (k * k) * (0.6 + 0.4 * pulse);
          if (v >= 0.02) m.add(x, y, c, v);
        }
      }
    }
  }
}
