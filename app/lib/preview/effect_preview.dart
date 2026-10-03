import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/effect_catalog.dart';
import 'effect_renderer.dart';
import 'recorded_effects.dart';

/// Круглое анимированное превью эффекта - так, как он выглядит через рассеиватель лампы.
class EffectPreview extends StatefulWidget {
  const EffectPreview({
    super.key,
    required this.effect,
    this.scale = 50,
    this.speed = 0.5,
    this.brightness = 1,
    this.on = true,
    this.glow = true,
    this.fps = 30,
    this.lampScale,
    this.lampSpeed,
  });

  final int effect;
  final int scale;
  final double speed;
  final double brightness;
  final bool on;
  final bool glow;
  final int fps;

  /// Масштаб и скорость в единицах прошивки - для записанных кадров. null - заводские, как при записи.
  final int? lampScale;
  final int? lampSpeed;

  @override
  State<EffectPreview> createState() => _EffectPreviewState();
}

class _EffectPreviewState extends State<EffectPreview> with SingleTickerProviderStateMixin {
  late EffectRenderer _renderer;
  RecordedPlayer? _player;
  late final Ticker _ticker;
  final _repaint = ValueNotifier<int>(0);
  Duration _last = Duration.zero;
  double _acc = 0;

  @override
  void initState() {
    super.initState();
    _renderer = _make();
    for (var i = 0; i < 20; i++) {
      _renderer.step(1 / 30); // чтобы первый кадр не был пустым
    }
    _ticker = createTicker(_tick)..start();
    _loadRecorded();
  }

  FrameSource get _source => _player ?? _renderer;

  Future<void> _loadRecorded() async {
    final effect = widget.effect;
    final index = await RecordedEffects.index();
    final data = index == null ? null : await RecordedEffects.frames(effect);
    if (!mounted || effect != widget.effect || index == null || data == null || data.isEmpty) return;
    final info = effectCatalog.where((e) => e.id == effect);
    _player = RecordedPlayer(
      effect,
      data,
      index,
      scaleIsColor: info.isNotEmpty && info.first.scaleIsColor,
      scale: widget.lampScale,
      speed: widget.lampSpeed,
    )..step(0);
    _repaint.value++;
  }

  EffectRenderer _make() => EffectRenderer(widget.effect, scale: widget.scale, speed: widget.speed);

  @override
  void didUpdateWidget(EffectPreview old) {
    super.didUpdateWidget(old);
    if (old.effect != widget.effect) {
      _renderer = _make();
      for (var i = 0; i < 20; i++) {
        _renderer.step(1 / 30);
      }
      _player = null;
      _loadRecorded();
    }
    _player
      ?..scale = widget.lampScale
      ..speed = widget.lampSpeed;
    _renderer
      ..scale = widget.scale
      ..speed = widget.speed;
  }

  void _tick(Duration now) {
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
    _last = now;
    _acc += dt;
    final frame = 1 / widget.fps;
    if (_acc < frame) return;
    if (_player != null) {
      _player!.step(_acc);
    } else {
      _renderer.step(_acc);
    }
    _acc = 0;
    _repaint.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AspectRatio(
        aspectRatio: _LampPainter.aspect,
        child: CustomPaint(painter: _LampPainter(_source, _repaint, widget.brightness, widget.on, widget.glow)),
      ),
    );
  }
}

class _LampPainter extends CustomPainter {
  _LampPainter(this.renderer, Listenable repaint, this.brightness, this.on, this.glow) : super(repaint: repaint);

  final FrameSource renderer;
  final double brightness;
  final bool on;
  final bool glow;

  /// Отношение ширины к высоте всей лампы (плафон + подставка), как у настоящей.
  static const aspect = 0.5;

  @override
  void paint(Canvas canvas, Size size) {
    // Лампа - цилиндр: матрица 16x16 свёрнута трубкой внутри матового плафона, внизу тёмная подставка.
    final h = size.height < size.width / aspect ? size.height : size.width / aspect;
    final w = h * aspect;
    final left = (size.width - w) / 2;
    final top = (size.height - h) / 2;
    final baseH = h * 0.09;
    final tube = Rect.fromLTWH(left, top, w, h - baseH);
    final tubeShape = RRect.fromRectAndCorners(tube, topLeft: Radius.circular(w * 0.1), topRight: Radius.circular(w * 0.1));
    final base = RRect.fromRectAndCorners(
      Rect.fromLTWH(left + w * 0.03, tube.bottom, w * 0.94, baseH),
      bottomLeft: Radius.circular(w * 0.06),
      bottomRight: Radius.circular(w * 0.06),
    );
    // кадр записи берётся готовым из кэша: считается один раз, дальше анимация - это показ готовых картинок
    final frame = on ? _frame() : null;
    final avg = frame?.avg ?? const Color(0xFF000000);
    // глаз (и камера) привыкают к светящейся лампе: тёмный в целом эффект на ней выглядит ярче, чем его значения
    final exposure = frame?.exposure ?? 1.0;
    // яркость лампы - после гаммы, на готовом цвете: так 1 % заметно тусклее 100 % (до гаммы разница сжималась)
    final level = math.sqrt(brightness.clamp(0.0, 1.0));
    final dim = on ? 0.5 + 0.5 * level : 0.0;
    final vis = on ? exposure : 0.0;
    // на большой яркости свет «пересвечивает» к белому, как у настоящей яркой лампы
    final bloom = on ? math.pow(((level - 0.4) / 0.6).clamp(0.0, 1.0), 1.3).toDouble() * 0.85 : 0.0;

    if (glow && on) {
      // ореол растёт с яркостью: на минимуме почти не виден, на максимуме лампа светит вокруг
      canvas.drawRRect(
        tubeShape.inflate(w * (0.04 + 0.1 * level)),
        Paint()
          ..color = _shown(avg, 1).withValues(alpha: (0.3 + 0.65 * level).clamp(0.0, 1.0))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * (0.12 + 0.3 * level)),
      );
    }

    canvas.save();
    canvas.clipRRect(tubeShape);
    // выключенная лампа - молочное матовое стекло, как настоящий плафон; включённая - тёмная основа под светом диодов
    canvas.drawRect(tube, Paint()..color = on ? const Color(0xFF15131B) : const Color(0xFFC9C5D1));

    if (on) {
      // плафон рассеивает свет всех диодов, и задних тоже: всё стекло подсвечено средним цветом
      canvas.drawRect(tube, Paint()..color = _shown(avg, vis * 0.65, dim));
      // Свет диодов рисуется маленькой картинкой (столбцы видимой половины цилиндра x 16 строк), размытой
      // прямо в памяти и растянутой на плафон с плавным сглаживанием. Раньше каждый кадр размывался огромным
      // размытием на весь плафон - приложение подтормаживало, особенно в каталоге с десятком превью.
      // яркость накладывается на готовую картинку фильтром, без пересчёта кадра
      final img = frame!.image;
      final src = Rect.fromLTWH(0, 0, _cols.toDouble(), EffectRenderer.size.toDouble());
      final d = (dim * 255).round();
      canvas.drawImageRect(img, src, tube, Paint()
        ..filterQuality = FilterQuality.high
        ..colorFilter = ColorFilter.mode(Color.fromARGB(255, d, d, d), BlendMode.modulate));
      if (bloom > 0) {
        canvas.drawImageRect(img, src, tube, Paint()
          ..filterQuality = FilterQuality.high
          ..blendMode = BlendMode.plus
          ..color = Color.fromRGBO(255, 255, 255, bloom.clamp(0.0, 1.0)));
      }
      if (renderer is! RecordedPlayer) img.dispose(); // упрощённый эффект не кэшируется
    }

    // матовое стекло: светлая дымка и лёгкое затемнение к краям цилиндра
    canvas.drawRect(
      tube,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.black.withValues(alpha: on ? 0.2 : 0.45),
            Colors.white.withValues(alpha: on ? 0.06 : 0.1),
            Colors.white.withValues(alpha: on ? 0.1 : 0.3),
            Colors.white.withValues(alpha: on ? 0.06 : 0.1),
            Colors.black.withValues(alpha: on ? 0.2 : 0.45),
          ],
          stops: const [0, 0.22, 0.42, 0.7, 1],
        ).createShader(tube),
    );
    canvas.restore();

    // подставка: тёмная, с отсветом лампы на верхней кромке
    canvas.drawRRect(base, Paint()..color = const Color(0xFF2A2830));
    canvas.drawRRect(
      base,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _shown(avg, 1).withValues(alpha: on ? (0.15 + 0.5 * level).clamp(0.0, 1.0) : 0),
            Colors.transparent,
          ],
        ).createShader(base.outerRect),
    );
  }

  /// Готовые кадры записанных эффектов: эффект, масштаб и номер кадра -> картинка света и средний цвет.
  static final _cache = <String, _Frame>{};
  static const _cacheMax = 3000; // ~6 МБ: картинка кадра 32x16

  _Frame _frame() {
    final src = renderer;
    if (src is! RecordedPlayer) return _bake(src.average);
    final key = '${src.effect}|${src.scale}|${src.frame}';
    final hit = _cache.remove(key);
    if (hit != null) return _cache[key] = hit; // в конец: давно не нужные кадры вытесняются первыми
    final f = _bake(src.average);
    _cache[key] = f;
    if (_cache.length > _cacheMax) _cache.remove(_cache.keys.first)?.image.dispose();
    return f;
  }

  _Frame _bake(Color avg) {
    // глаз (и камера) привыкают к светящейся лампе: тёмный в целом эффект на ней выглядит ярче, чем его значения
    final exposure = (0.45 / math.max(0.01, math.max(avg.r, math.max(avg.g, avg.b)))).clamp(1.0, 3.0);
    return _Frame(_ledImage(exposure, 1), avg, exposure);
  }

  /// Столбцов в картинке света: видимая половина цилиндра (8 столбцов матрицы) с запасом на плавность.
  static const _cols = 32;

  /// Картинка света видимой половины цилиндра: столбец - точка на окружности, цвет - между соседними
  /// столбцами матрицы; затем размытие в памяти (рассеиватель над матрицей и матовый плафон).
  ui.Image _ledImage(double k, double dim) {
    const n = EffectRenderer.size;
    final r = List<double>.filled(_cols * n, 0), g = List<double>.filled(_cols * n, 0), b = List<double>.filled(_cols * n, 0);
    for (var j = 0; j < _cols; j++) {
      final a = math.asin(((j + 0.5) / _cols) * 2 - 1); // угол точки на цилиндре, 0 - смотрит на зрителя
      final col = 7.5 + a / (2 * math.pi) * n; // столбец 8 смотрит на зрителя (центры столбцов - x + 0.5)
      final c0 = col.floor(), t = col - c0;
      final shade = 0.8 + 0.2 * math.cos(a); // матовое стекло светится почти одинаково до самого края
      for (var y = 0; y < n; y++) {
        final p = renderer.colorAt(y * n + (c0 % n + n) % n), q = renderer.colorAt(y * n + ((c0 + 1) % n + n) % n);
        final c = _shown(Color.from(alpha: 1, red: p.r + (q.r - p.r) * t, green: p.g + (q.g - p.g) * t, blue: p.b + (q.b - p.b) * t), k * shade, dim);
        r[y * _cols + j] = c.r;
        g[y * _cols + j] = c.g;
        b[y * _cols + j] = c.b;
      }
    }
    // размытие как у прежнего: по горизонтали ~1,6 столбца матрицы, по вертикали ~2,4 строки, три прохода - почти гаусс
    for (final ch in [r, g, b]) {
      for (var pass = 0; pass < 3; pass++) {
        _blur(ch, _cols, n, 6, true);
        _blur(ch, _cols, n, 2, false);
      }
    }
    final rec = ui.PictureRecorder();
    final cv = Canvas(rec);
    final paint = Paint();
    for (var y = 0; y < n; y++) {
      for (var j = 0; j < _cols; j++) {
        final i = y * _cols + j;
        paint.color = Color.from(alpha: 1, red: r[i], green: g[i], blue: b[i]);
        cv.drawRect(Rect.fromLTWH(j.toDouble(), y.toDouble(), 1, 1), paint);
      }
    }
    return rec.endRecording().toImageSync(_cols, n);
  }

  /// Скользящее среднее радиуса [rad] по строкам ([horizontal]) или столбцам; края повторяются.
  static void _blur(List<double> v, int w, int h, int rad, bool horizontal) {
    final len = horizontal ? w : h, lines = horizontal ? h : w;
    final tmp = List<double>.filled(len, 0);
    for (var l = 0; l < lines; l++) {
      int at(int i) => horizontal ? l * w + i.clamp(0, len - 1) : i.clamp(0, len - 1) * w + l;
      for (var i = 0; i < len; i++) {
        var sum = 0.0;
        for (var d = -rad; d <= rad; d++) {
          sum += v[at(i + d)];
        }
        tmp[i] = sum / (2 * rad + 1);
      }
      for (var i = 0; i < len; i++) {
        v[at(i)] = tmp[i];
      }
    }
  }

  /// Значения светодиодов - линейная яркость (ШИМ), а экран ждёт sRGB: без гаммы тусклый фон эффекта
  /// выглядел бы почти чёрным, хотя на лампе он заметно светится. Гамма применяется к яркости цвета целиком,
  /// а соотношение каналов сохраняется: поканальная гамма уводила красные эффекты в оранжевый и жёлтый
  /// (сверено с камерой на «Цвете», «Свече» и «Огне»).
  static Color _shown(Color c, double k, [double dim = 1]) {
    final m = math.max(c.r, math.max(c.g, c.b)) * k;
    if (m <= 0) return const Color(0xFF000000);
    final f = math.pow(m.clamp(0.0, 1.0), 1 / 2.2) / m * k * dim;
    int ch(double v) => (v * f * 255).round().clamp(0, 255);
    return Color.fromARGB(255, ch(c.r), ch(c.g), ch(c.b));
  }

  @override
  bool shouldRepaint(_LampPainter old) => old.brightness != brightness || old.on != on || old.renderer != renderer;
}

/// Готовый кадр превью: свет видимой половины цилиндра, средний цвет и «экспозиция» кадра.
class _Frame {
  _Frame(this.image, this.avg, this.exposure);
  final ui.Image image;
  final Color avg;
  final double exposure;
}
