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
    final avg = renderer.average;
    // глаз (и камера) привыкают к светящейся лампе: тёмный в целом эффект на ней выглядит ярче, чем его значения
    final exposure = (0.45 / math.max(0.01, math.max(avg.r, math.max(avg.g, avg.b)))).clamp(1.0, 3.0);
    // яркость лампы - после гаммы, на готовом цвете: так 1 % заметно тусклее 100 % (до гаммы разница сжималась)
    final level = math.sqrt(brightness.clamp(0.0, 1.0));
    final dim = on ? 0.28 + 0.72 * level : 0.0;
    final vis = on ? exposure : 0.0;
    // на большой яркости свет «пересвечивает» к белому, как у настоящей яркой лампы
    final bloom = on ? math.pow(((level - 0.55) / 0.45).clamp(0.0, 1.0), 1.5).toDouble() * 0.55 : 0.0;

    if (glow && on) {
      // ореол растёт с яркостью: на минимуме почти не виден, на максимуме лампа светит вокруг
      canvas.drawRRect(
        tubeShape.inflate(w * (0.02 + 0.08 * level)),
        Paint()
          ..color = _shown(avg, 1).withValues(alpha: (0.08 + 0.72 * level * level).clamp(0.0, 1.0))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * (0.06 + 0.26 * level)),
      );
    }

    canvas.save();
    canvas.clipRRect(tubeShape);
    // выключенная лампа - молочное матовое стекло, как настоящий плафон; включённая - тёмная основа под светом диодов
    canvas.drawRect(tube, Paint()..color = on ? const Color(0xFF15131B) : const Color(0xFFC9C5D1));

    if (on) {
      // плафон рассеивает свет всех диодов, и задних тоже: всё стекло подсвечено средним цветом
      canvas.drawRect(tube, Paint()..color = _shown(avg, vis * 0.65, dim));
      const n = EffectRenderer.size;
      final rowH = tube.height / n;
      final cx = tube.center.dx;
      final r = w / 2;
      final sigma = w * 0.15; // над матрицей рассеиватель, затем матовый плафон: свет диодов сильно расплывается
      void leds(double k, double d) {
        final paint = Paint();
        for (var x = 0; x < n; x++) {
        // столбец на окружности; столбец 8 смотрит на зрителя
        final a0 = (x - 8) / n * 2 * math.pi;
        final a1 = (x - 7) / n * 2 * math.pi;
        final mid = (a0 + a1) / 2;
        final depth = math.cos(mid);
        if (depth <= 0) continue; // задняя сторона цилиндра не видна
        final x0 = cx + math.sin(a0) * r;
        final x1 = cx + math.sin(a1) * r;
        final shade = 0.8 + 0.2 * depth; // матовое стекло светится почти одинаково до самого края
        for (var y = 0; y < n; y++) {
          paint.color = _shown(renderer.colorAt(y * n + x), k * shade, d);
          canvas.drawRect(Rect.fromLTRB(math.min(x0, x1) - 0.5, tube.top + y * rowH - 0.5, math.max(x0, x1) + 0.5, tube.top + (y + 1) * rowH + 0.5), paint);
        }
        }
      }

      final blur = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma * 1.3);
      canvas.saveLayer(tube.inflate(sigma * 2), Paint()..imageFilter = blur);
      leds(vis, dim);
      canvas.restore();
      if (bloom > 0) {
        canvas.saveLayer(tube.inflate(sigma * 2), Paint()
          ..imageFilter = blur
          ..blendMode = BlendMode.plus);
        leds(vis, bloom);
        canvas.restore();
      }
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
