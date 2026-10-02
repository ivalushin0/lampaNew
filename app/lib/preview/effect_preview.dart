import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'effect_renderer.dart';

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
  });

  final int effect;
  final int scale;
  final double speed;
  final double brightness;
  final bool on;
  final bool glow;
  final int fps;

  @override
  State<EffectPreview> createState() => _EffectPreviewState();
}

class _EffectPreviewState extends State<EffectPreview> with SingleTickerProviderStateMixin {
  late EffectRenderer _renderer;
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
    }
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
    _renderer.step(_acc);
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
      child: AspectRatio(aspectRatio: 1, child: CustomPaint(painter: _LampPainter(_renderer, _repaint, widget.brightness, widget.on, widget.glow))),
    );
  }
}

class _LampPainter extends CustomPainter {
  _LampPainter(this.renderer, Listenable repaint, this.brightness, this.on, this.glow) : super(repaint: repaint);

  final EffectRenderer renderer;
  final double brightness;
  final bool on;
  final bool glow;

  @override
  void paint(Canvas canvas, Size size) {
    final d = size.shortestSide;
    final center = size.center(Offset.zero);
    final radius = d / 2 * (glow ? 0.86 : 0.98);
    final vis = on ? 0.35 + 0.65 * brightness.clamp(0.0, 1.0) : 0.0;

    if (glow && on) {
      final avg = renderer.average;
      canvas.drawCircle(
        center,
        radius * 0.98,
        Paint()
          ..color = avg.withValues(alpha: 0.75 * vis)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.07),
      );
    }

    final circle = Rect.fromCircle(center: center, radius: radius);
    canvas.save();
    canvas.clipPath(Path()..addOval(circle));
    canvas.drawRect(circle, Paint()..color = const Color(0xFF0B0A10));

    if (on) {
      const n = EffectRenderer.size;
      final cell = radius * 2 / n;
      canvas.saveLayer(circle.inflate(cell), Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: cell * 0.6, sigmaY: cell * 0.6));
      final paint = Paint();
      for (var y = 0; y < n; y++) {
        for (var x = 0; x < n; x++) {
          final c = renderer.colorAt(y * n + x);
          paint.color = Color.fromARGB(255, (c.r * 255 * vis).round(), (c.g * 255 * vis).round(), (c.b * 255 * vis).round());
          canvas.drawRect(Rect.fromLTWH(circle.left + x * cell - 0.5, circle.top + y * cell - 0.5, cell + 1, cell + 1), paint);
        }
      }
      canvas.restore();
    }

    // объём плафона: блик сверху слева и затемнение к краю
    canvas.drawRect(
      circle,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 0.9,
          colors: [
            Colors.white.withValues(alpha: on ? 0.16 : 0.08),
            Colors.transparent,
          ],
        ).createShader(circle),
    );
    canvas.drawRect(
      circle,
      Paint()..shader = RadialGradient(colors: [Colors.transparent, Colors.black.withValues(alpha: 0.45)], stops: const [0.72, 1]).createShader(circle),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LampPainter old) => old.brightness != brightness || old.on != on || old.renderer != renderer;
}
