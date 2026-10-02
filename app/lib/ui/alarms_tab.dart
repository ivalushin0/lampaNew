import 'package:flutter/material.dart';

import '../core/protocol.dart';
import 'lamp_scope.dart';
import 'widgets.dart';

const _days = ['Понедельник', 'Вторник', 'Среда', 'Четверг', 'Пятница', 'Суббота', 'Воскресенье'];

/// Будильники-рассвет, таймер сна и режим "Цикл".
class AlarmsTab extends StatelessWidget {
  const AlarmsTab({super.key});

  String _fmt(int minutes) => '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final client = LampScope.of(context);
    final a = client.alarms;
    final timer = client.timer;
    final cycle = client.cycle;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('Будильник', style: t.textTheme.displaySmall),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Перед будильником лампа плавно разгорается, как рассвет.',
              style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 16),
          if (a == null)
            const Center(
              child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()),
            )
          else ...[
            for (var d = 0; d < 7; d++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  animationDuration: const Duration(milliseconds: 250),
                  color: a.enabled[d] ? t.colorScheme.secondaryContainer : t.colorScheme.surfaceContainer,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(a.enabled[d] ? 32 : 22)),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
                    title: Text(_fmt(a.minutes[d]), style: t.textTheme.headlineMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                    subtitle: Text(_days[d]),
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(hour: a.minutes[d] ~/ 60, minute: a.minutes[d] % 60),
                        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
                      );
                      if (picked != null) await client.setAlarm(d, minutes: picked.hour * 60 + picked.minute, enabled: true);
                    },
                    trailing: Switch(
                      value: a.enabled[d],
                      onChanged: (v) => client.setAlarm(d, enabled: v),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            SectionCard(
              title: 'Длительность рассвета',
              icon: Icons.wb_twilight_rounded,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < AlarmsState.dawnMinutes.length; i++)
                    ChoiceChip(label: Text('${AlarmsState.dawnMinutes[i]} мин'), selected: a.dawnIndex == i + 1, onSelected: (_) => client.setDawn(i + 1)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SectionCard(
            title: 'Таймер сна',
            icon: Icons.bedtime_rounded,
            trailing: timer?.running == true
                ? Text('ещё ${(timer!.secondsLeft / 60).ceil()} мин', style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.primary))
                : null,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in [5, 15, 30, 60, 90])
                  ActionChip(
                    label: Text('$m мин'),
                    onPressed: () => client.setTimer(Duration(minutes: m)),
                  ),
                if (timer?.running == true)
                  ActionChip(avatar: const Icon(Icons.close_rounded, size: 18), label: const Text('Отменить'), onPressed: () => client.setTimer(null)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (cycle != null)
            SectionCard(
              title: 'Цикл эффектов',
              icon: Icons.all_inclusive_rounded,
              trailing: Switch(
                value: cycle.running,
                onChanged: (v) => client.setCycle(CycleState(v, cycle.interval, cycle.dispersion, cycle.keepRunning, cycle.included)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Лампа сама меняет эффекты через заданный интервал.', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  LabeledSliderSeconds(
                    value: cycle.interval,
                    onChanged: (v) => client.setCycle(CycleState(cycle.running, v, cycle.dispersion, cycle.keepRunning, cycle.included)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Интервал цикла 30 с .. 30 мин.
class LabeledSliderSeconds extends StatefulWidget {
  const LabeledSliderSeconds({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<LabeledSliderSeconds> createState() => _LabeledSliderSecondsState();
}

class _LabeledSliderSecondsState extends State<LabeledSliderSeconds> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final v = _drag ?? widget.value.clamp(30, 1800).toDouble();
    final label = v >= 60 ? '${(v / 60).toStringAsFixed(v % 60 == 0 ? 0 : 1)} мин' : '${v.round()} с';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Интервал: $label', style: Theme.of(context).textTheme.titleMedium),
        Slider(
          value: v,
          min: 30,
          max: 1800,
          divisions: 59,
          onChanged: (x) => setState(() => _drag = x),
          onChangeEnd: (x) {
            widget.onChanged(x.round());
            setState(() => _drag = null);
          },
        ),
      ],
    );
  }
}
