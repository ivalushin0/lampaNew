import 'package:flutter/material.dart';

import '../core/effect_catalog.dart';
import '../core/effect_info.dart';
import '../core/lamp_client.dart';
import '../core/protocol.dart';
import 'lamp_scope.dart';

/// Подпись интервала смены эффектов: «30 с», «2 мин».
String cycleIntervalLabel(int seconds) => seconds < 60 ? '$seconds с' : '${seconds ~/ 60} мин';

/// Кнопка «Смена эффектов» на главном экране: показывает, включена ли смена, и открывает настройки.
class CycleButton extends StatelessWidget {
  const CycleButton({super.key, required this.client});

  final LampClient client;

  @override
  Widget build(BuildContext context) {
    final c = client.cycle;
    if (c == null) return const SizedBox.shrink(); // старая прошивка без «Цикла»
    void open() => showCycleSheet(context);
    if (c.running) {
      final paused = client.cyclePaused;
      return FilledButton.tonalIcon(
        onPressed: open,
        icon: Icon(paused ? Icons.pause_rounded : Icons.autorenew_rounded),
        label: Text(paused ? 'Смена: пауза' : 'Смена: ${cycleIntervalLabel(c.interval)}', maxLines: 1, overflow: TextOverflow.ellipsis),
      );
    }
    return TextButton.icon(onPressed: open, icon: const Icon(Icons.autorenew_rounded), label: const Text('Смена эффектов', maxLines: 1, overflow: TextOverflow.ellipsis));
  }
}

Future<void> showCycleSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _CycleSheet(),
    );

class _CycleSheet extends StatelessWidget {
  const _CycleSheet();

  static const _intervals = [30, 60, 120, 300, 600];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final client = LampScope.of(context);
    final c = client.cycle;
    if (c == null) return const SizedBox.shrink();
    final effects = effectCatalog.where((e) => !e.isUtility && e.id < c.included.length).toList();
    final count = effects.where((e) => c.included[e.id]).length;
    void save({int? interval, List<bool>? included}) =>
        client.setCycle(CycleState(c.running, interval ?? c.interval, c.dispersion, true, included ?? c.included));
    bool allIn(Iterable<EffectInfo> list) => list.isNotEmpty && list.every((e) => c.included[e.id]);
    List<bool> toggled(Iterable<EffectInfo> list) {
      final on = !allIn(list);
      final next = [...c.included];
      for (final e in list) {
        next[e.id] = on;
      }
      return next;
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Смена эффектов', style: t.textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text('Лампа сама переключает эффекты по очереди, пока горит.',
                style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Менять эффекты сами'),
              subtitle: Text(client.cyclePaused
                  ? 'Пауза: на «Белом свете» смена ждёт. Выберите любой эффект - и она продолжится'
                  : c.running
                      ? 'Включено, каждые ${cycleIntervalLabel(c.interval)}'
                      : 'Выключено'),
              value: c.running,
              onChanged: client.setCycleRunning,
            ),
            const SizedBox(height: 12),
            Text('Как часто', style: t.textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in _intervals)
                  ChoiceChip(label: Text(cycleIntervalLabel(s)), selected: c.interval == s, onSelected: (_) => save(interval: s)),
              ],
            ),
            const SizedBox(height: 16),
            Text('Какие эффекты', style: t.textTheme.titleMedium),
            Text(count == 0 ? 'Не выбраны - при включении возьмутся все' : 'Выбрано: $count из ${effects.length}',
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(label: const Text('Все'), selected: allIn(effects), onSelected: (_) => save(included: toggled(effects))),
                for (final cat in EffectCategory.values)
                  if (effects.any((e) => e.category == cat))
                    FilterChip(
                      showCheckmark: false, // галочка рисуется поверх иконки - выбор и так виден по заливке
                      avatar: Icon(cat.icon, size: 18),
                      label: Text(cat.title),
                      selected: allIn(effects.where((e) => e.category == cat)),
                      onSelected: (_) => save(included: toggled(effects.where((e) => e.category == cat))),
                    ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
