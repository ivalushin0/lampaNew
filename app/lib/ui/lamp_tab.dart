import 'package:flutter/material.dart';

import '../preview/effect_preview.dart';
import 'lamp_scope.dart';
import '../core/scale_labels.dart';
import 'widgets.dart';

/// Главный экран: большое круглое превью, питание, яркость/скорость/масштаб.
class LampTab extends StatelessWidget {
  const LampTab({super.key});

  @override
  Widget build(BuildContext context) {
    final client = LampScope.of(context);
    final t = Theme.of(context);
    final s = client.state;
    final e = client.effect;
    final scaleLabel = scaleLabelFor(e.id);
    final on = s?.on ?? false;
    final speedNorm = s == null ? 0.5 : ((s.speed - e.speedMin) / (e.speedMax - e.speedMin).clamp(1, 255)).clamp(0.0, 1.0);

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(client.isDemo ? 'Демо-лампа' : 'Лампа', style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                        Text(s?.time.isNotEmpty == true ? s!.time.substring(0, 5) : '--:--', style: t.textTheme.headlineSmall),
                      ],
                    ),
                  ),
                  if (s?.timerRunning == true) Chip(avatar: const Icon(Icons.bedtime_rounded, size: 18), label: const Text('Таймер')),
                  const SizedBox(width: 8),
                  _PowerButton(on: on, onPressed: s == null ? null : () => client.setPower(!on)),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SizedBox(
                height: 380, // лампа-цилиндр: ширину задаёт пропорция плафона
                child: AnimatedScale(
                  scale: on ? 1 : 0.92,
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutBack,
                  child: EffectPreview(effect: e.id, scale: s?.scale ?? 50, speed: speedNorm, lampScale: s?.scale, lampSpeed: s?.speed, brightness: (s?.brightness ?? 128) / 255, on: on),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: Text(e.name, key: ValueKey(e.id), style: t.textTheme.headlineLarge, textAlign: TextAlign.center),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Chip(avatar: Icon(e.category.icon, size: 18), label: Text(e.category.title)),
                      const SizedBox(width: 8),
                      Text('№ ${e.id}', style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'Предыдущий',
                        onPressed: s == null ? null : () => client.selectEffect((e.id - 1 + 91) % 91),
                        icon: const Icon(Icons.skip_previous_rounded),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.tonalIcon(
                        onPressed: s == null ? null : client.randomSettings,
                        icon: const Icon(Icons.casino_rounded),
                        label: const Text('Случайно'),
                      ),
                      const SizedBox(width: 12),
                      IconButton.filledTonal(
                        tooltip: 'Следующий',
                        onPressed: s == null ? null : () => client.selectEffect((e.id + 1) % 91),
                        icon: const Icon(Icons.skip_next_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            sliver: SliverToBoxAdapter(
              child: SectionCard(
                child: s == null
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : Column(
                        children: [
                          LabeledSlider(
                            icon: Icons.light_mode_rounded,
                            label: 'Яркость',
                            value: s.brightness,
                            min: 1,
                            max: 255,
                            onChanged: client.setBrightness,
                          ),
                          const SizedBox(height: 8),
                          LabeledSlider(
                            icon: Icons.speed_rounded,
                            label: 'Скорость',
                            value: s.speed,
                            min: e.speedMin,
                            max: e.speedMax,
                            onChanged: client.setSpeed,
                          ),
                          const SizedBox(height: 8),
                          if (scaleLabel.unused)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                              child: Text(
                                'У этого эффекта нет третьей настройки',
                                style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                              ),
                            )
                          else if (e.scaleIsColor)
                            HueSlider(
                              title: scaleLabel.title,
                              hint: scaleLabel.hint,
                              value: s.scale,
                              min: e.scaleMin,
                              max: e.scaleMax,
                              onChanged: client.setScale,
                            )
                          else
                            LabeledSlider(
                              icon: Icons.tune_rounded,
                              label: scaleLabel.title,
                              hint: scaleLabel.hint,
                              showRawValue: scaleLabel.hint != null,
                              value: s.scale,
                              min: e.scaleMin,
                              max: e.scaleMax,
                              onChanged: client.setScale,
                            ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: client.defaultSettings,
                              icon: const Icon(Icons.restart_alt_rounded),
                              label: const Text('По умолчанию'),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Кнопка питания: квадрат со скруглениями превращается в круг при включении.
class _PowerButton extends StatelessWidget {
  const _PowerButton({required this.on, required this.onPressed});

  final bool on;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: on ? 1 : 0),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutBack,
      builder: (context, v, _) => Material(
        color: Color.lerp(c.surfaceContainerHighest, c.primary, v.clamp(0, 1)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18 + 14 * v.clamp(0, 1))),
        child: InkWell(
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18 + 14 * v.clamp(0, 1))),
          onTap: onPressed,
          child: SizedBox(
            width: 64,
            height: 64,
            child: Icon(Icons.power_settings_new_rounded, size: 30, color: Color.lerp(c.onSurfaceVariant, c.onPrimary, v.clamp(0, 1))),
          ),
        ),
      ),
    );
  }
}
