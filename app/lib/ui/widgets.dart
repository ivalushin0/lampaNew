import 'package:flutter/material.dart';

/// Карточка-секция с заголовком.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, this.icon, this.trailing, required this.child, this.padding = const EdgeInsets.all(20)});

  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    if (icon != null) ...[Icon(icon, color: t.colorScheme.primary), const SizedBox(width: 10)],
                    Expanded(child: Text(title!, style: t.textTheme.titleLarge)),
                    ?trailing,
                  ],
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

/// Толстый ползунок с иконкой и значением в процентах.
class LabeledSlider extends StatelessWidget {
  const LabeledSlider({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.hint,
    this.showRawValue = false,
  });

  final String? hint;

  /// Показывать само значение вместо процента (там, где важны диапазоны значений).
  final bool showRawValue;

  final IconData icon;
  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final span = (max - min).clamp(1, 1 << 30);
    final v = value.clamp(min, max);
    final percent = ((v - min) * 100 / span).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Icon(icon, size: 20, color: t.colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              // название с подсказкой забирают всё место, число прижато к правому краю
              Expanded(
                child: Row(
                  children: [
                    Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium)),
                    if (hint != null) _HintButton(title: label, text: hint!),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                showRawValue ? '$v' : '$percent%',
                style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.primary, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        ),
        Slider(value: v.toDouble(), min: min.toDouble(), max: max.toDouble(), onChanged: (x) => onChanged(x.round())),
      ],
    );
  }
}

/// Цветной ползунок выбора оттенка (для эффектов, где Масштаб - это цвет).
class HueSlider extends StatelessWidget {
  const HueSlider({super.key, required this.value, required this.onChanged, this.title = 'Цвет', this.hint, this.min = 1, this.max = 100});

  final int value;
  final ValueChanged<int> onChanged;
  final String title;
  final String? hint;
  final int min;
  final int max;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Icon(Icons.palette_rounded, size: 20, color: t.colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium)),
              if (hint != null) _HintButton(title: title, text: hint!),
            ],
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final span = (max - min).clamp(1, 1 << 30);
            final x = (value.clamp(min, max) - min) / span * (w - 32) + 16;
            void pick(double dx) => onChanged(((dx - 16) / (w - 32) * span + min).round().clamp(min, max));
            return GestureDetector(
              onPanDown: (d) => pick(d.localPosition.dx),
              onPanUpdate: (d) => pick(d.localPosition.dx),
              child: SizedBox(
                height: 40,
                child: Stack(
                  children: [
                    Positioned.fill(
                      top: 6,
                      bottom: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: LinearGradient(colors: [for (var h = 0; h <= 360; h += 30) HSVColor.fromAHSV(1, h % 360, 0.8, 1).toColor()]),
                        ),
                      ),
                    ),
                    Positioned(
                      left: x - 8,
                      top: 0,
                      bottom: 0,
                      child: Container(
                        width: 16,
                        decoration: BoxDecoration(
                          color: HSVColor.fromAHSV(1, (value.clamp(min, max) - min) / span * 360 % 360, 0.8, 1).toColor(),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black38)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Пояснение под заголовком ползунка.
/// Значок ⓘ у названия настройки: пояснение открывается по нажатию, а не занимает место на экране
/// (иначе блок ползунков менял высоту от эффекта к эффекту).
class _HintButton extends StatelessWidget {
  const _HintButton({required this.title, required this.text});
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return IconButton(
      tooltip: 'Что это',
      // по высоте строки текста: иначе строка со значком выше остальных и кнопки ниже сдвигаются
      style: IconButton.styleFrom(
        minimumSize: const Size(32, 24),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      icon: Icon(Icons.info_outline_rounded, size: 18, color: t.colorScheme.onSurfaceVariant),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(text, style: t.textTheme.bodyLarge),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
