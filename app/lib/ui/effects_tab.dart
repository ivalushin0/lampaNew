import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/effect_catalog.dart';
import '../core/effect_info.dart';
import '../preview/effect_preview.dart';
import 'lamp_scope.dart';

/// Каталог эффектов: поиск, категории, живые превью.
class EffectsTab extends StatefulWidget {
  const EffectsTab({super.key, required this.onPicked});

  final VoidCallback onPicked;

  @override
  State<EffectsTab> createState() => _EffectsTabState();
}

class _EffectsTabState extends State<EffectsTab> {
  EffectCategory? _category;
  String _query = '';

  /// Пока список листают, превью стоят на текущем кадре: телефон только двигает готовые картинки.
  final _scrolling = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _scrolling.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final client = LampScope.of(context);
    final current = client.state?.effect;
    final list = effectCatalog
        .where((e) => !e.isUtility)
        .where((e) => _category == null || e.category == _category)
        .where((e) => _query.isEmpty || e.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();

    return SafeArea(
      bottom: false,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.depth == 0) {
            if (n is ScrollStartNotification) _scrolling.value = true;
            if (n is ScrollEndNotification) _scrolling.value = false;
          }
          return false;
        },
        child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            sliver: SliverToBoxAdapter(child: Text('Эффекты', style: t.textTheme.displaySmall)),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            sliver: SliverToBoxAdapter(
              child: SearchBar(
                hintText: 'Поиск по названию',
                leading: const Icon(Icons.search_rounded),
                elevation: const WidgetStatePropertyAll(0),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(label: const Text('Все'), selected: _category == null, onSelected: (_) => setState(() => _category = null)),
                  ),
                  for (final c in EffectCategory.values.where((c) => c != EffectCategory.other))
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        showCheckmark: false, // галочка рисуется поверх иконки - выбор и так виден по заливке
                        avatar: Icon(c.icon, size: 18),
                        label: Text(c.title),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = _category == c ? null : c),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 140,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.74,
              ),
              itemCount: list.length,
              itemBuilder: (context, i) => _EffectCard(
                scrolling: _scrolling,
                effect: list[i],
                selected: list[i].id == current,
                onTap: () {
                  client.selectEffect(list[i].id);
                  widget.onPicked();
                },
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _EffectCard extends StatelessWidget {
  const _EffectCard({required this.effect, required this.selected, required this.onTap, required this.scrolling});

  final EffectInfo effect;
  final ValueListenable<bool> scrolling;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected ? t.colorScheme.primaryContainer : t.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(selected ? 36 : 24),
        border: selected ? Border.all(color: t.colorScheme.primary, width: 2) : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(selected ? 36 : 24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                Expanded(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: scrolling,
                    builder: (context, moving, child) => TickerMode(enabled: !moving, child: child!),
                    child: EffectPreview(effect: effect.id, glow: false, fps: 12, scale: effect.scaleIsColor ? 60 : 50),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  effect.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: selected ? t.colorScheme.onPrimaryContainer : null),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
