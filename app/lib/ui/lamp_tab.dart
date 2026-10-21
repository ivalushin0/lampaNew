import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/effect_catalog.dart';
import '../core/lamp_client.dart';
import '../preview/effect_preview.dart';
import 'lamp_scope.dart';
import '../core/scale_labels.dart';
import 'cycle_sheet.dart';
import 'widgets.dart';

/// Главный экран: лампа (нажатие включает и выключает), выбор эффекта, яркость/скорость/масштаб.
/// Лампа занимает всё свободное место, а остальное помещается на экране без прокрутки.
class LampTab extends StatelessWidget {
  const LampTab({super.key});

  @override
  Widget build(BuildContext context) {
    final client = LampScope.of(context);
    final t = Theme.of(context);
    final s = client.state;
    final e = client.effect;
    final on = s?.on ?? false;
    final offline = client.status == LampStatus.offline;
    final speedNorm = s == null ? 0.5 : ((s.speed - e.speedMin) / (e.speedMax - e.speedMin).clamp(1, 255)).clamp(0.0, 1.0);

    final lamp = _LampButton(
      on: on,
      onTap: s == null ? null : () => client.setPower(!on),
      child: AnimatedScale(
        scale: on ? 1 : 0.94,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutBack,
        child: EffectPreview(effect: e.id, scale: s?.scale ?? 50, speed: speedNorm, lampScale: s?.scale, lampSpeed: s?.speed, brightness: (s?.brightness ?? 128) / 255, on: on),
      ),
    );

    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: Text(e.name, key: ValueKey(e.id), style: t.textTheme.headlineMedium, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            if (client.isDemo) const Chip(label: Text('Демо')),
            Chip(avatar: Icon(e.category.icon, size: 18), label: Text(e.category.title)),
            if (s?.timerRunning == true) const Chip(avatar: Icon(Icons.bedtime_rounded, size: 18), label: Text('Таймер')),
            Text('№ ${e.id}', style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.filledTonal(
              tooltip: 'Предыдущий',
              onPressed: s == null ? null : () => client.selectEffect((e.id - 1 + _selectable) % _selectable),
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            const SizedBox(width: 12),
            FilledButton.tonalIcon(
              onPressed: s == null ? null : client.randomEffect,
              icon: const Icon(Icons.casino_rounded),
              label: const Text('Случайно'),
            ),
            const SizedBox(width: 12),
            IconButton.filledTonal(
              tooltip: 'Следующий',
              onPressed: s == null ? null : () => client.selectEffect((e.id + 1) % _selectable),
              icon: const Icon(Icons.skip_next_rounded),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: _Settings(client: client),
        ),
      ],
    );

    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, box) {
          // телефон лежит горизонтально: лампа слева, управление справа
          if (box.maxWidth > box.maxHeight && box.maxWidth >= 600) {
            return Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 0, 16), child: _Dim(off: offline, child: lamp)),
                ),
                Expanded(
                  flex: 3,
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: _Dim(off: offline, child: controls),
                    ),
                  ),
                ),
              ],
            );
          }
          // на очень низком экране - прокрутка и лампа фиксированной высоты
          if (box.maxHeight < 620) {
            return ListView(
              padding: const EdgeInsets.only(top: 8),
              children: [SizedBox(height: 240, child: _Dim(off: offline, child: lamp)), _Dim(off: offline, child: controls)],
            );
          }
          return Column(
            children: [
              Expanded(
                child: Padding(padding: const EdgeInsets.fromLTRB(0, 16, 0, 8), child: _Dim(off: offline, child: lamp)),
              ),
              _Dim(off: offline, child: controls),
            ],
          );
        },
      ),
    );
  }
}

/// Сколько эффектов перебирают кнопки «назад» и «вперёд»: все, кроме часов и бегущей строки.
final _selectable = effectCatalog.where((e) => !e.isUtility).length;

/// Пока нет связи с лампой, управление приглушено и не нажимается (баннер сверху объясняет почему).
class _Dim extends StatelessWidget {
  const _Dim({required this.off, required this.child});

  final bool off;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: off,
        child: AnimatedOpacity(opacity: off ? 0.38 : 1, duration: const Duration(milliseconds: 300), child: child),
      );
}

/// Лампа-кнопка: нажатие включает и выключает. Под выключенной лампой - подсказка.
class _LampButton extends StatelessWidget {
  const _LampButton({required this.on, required this.onTap, required this.child});

  final bool on;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Semantics(
      button: true,
      label: on ? 'Выключить лампу' : 'Включить лампу',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.lightImpact();
                onTap!();
              },
        child: Column(
          children: [
            Expanded(child: child),
            AnimatedOpacity(
              opacity: on || onTap == null ? 0 : 1,
              duration: const Duration(milliseconds: 300),
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Нажмите на лампу, чтобы включить', style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Яркость, скорость и третья настройка эффекта.
class _Settings extends StatelessWidget {
  const _Settings({required this.client});

  final LampClient client;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = client.state;
    final e = client.effect;
    final scaleLabel = scaleLabelFor(e.id);
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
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
                if (e.hasSpeed)
                  LabeledSlider(
                    icon: e.speedIsSaturation ? Icons.opacity_rounded : Icons.speed_rounded,
                    label: e.speedIsSaturation ? 'Насыщенность' : 'Скорость',
                    value: s.speed,
                    min: e.speedMin,
                    max: e.speedMax,
                    onChanged: client.setSpeed,
                  )
                else
                  // место ползунка сохраняется, чтобы кнопки ниже не прыгали при смене эффекта
                  Stack(
                    children: [
                      const Visibility(
                        visible: false,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: LabeledSlider(icon: Icons.speed_rounded, label: ' ', value: 0, min: 0, max: 1, onChanged: _ignore),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                        child: Row(
                          children: [
                            Icon(Icons.speed_rounded, size: 20, color: t.colorScheme.onSurfaceVariant),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Скорость у этого эффекта своя, как у живого огня',
                                style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                // место под третью настройку - как у ползунка (пояснение открывается значком ⓘ):
                // при смене эффекта кнопки выше не прыгают и «Случайно» остаётся под пальцем
                Stack(
                  children: [
                    const Visibility(
                      visible: false,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: LabeledSlider(icon: Icons.tune_rounded, label: ' ', value: 0, min: 0, max: 1, onChanged: _ignore),
                    ),
                    const Visibility(
                      visible: false,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: HueSlider(title: ' ', value: 1, onChanged: _ignore),
                    ),
                    if (scaleLabel.unused)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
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
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(child: CycleButton(client: client)),
                    const SizedBox(width: 8),
                    Flexible(
                      child: TextButton.icon(
                        onPressed: client.defaultSettings,
                        icon: const Icon(Icons.restart_alt_rounded),
                        label: const Text('По умолчанию', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

void _ignore(int _) {}
