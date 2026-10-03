import 'package:flutter/material.dart';

/// Инструкция по кнопке лампы (источник: docs/BUTTON.md и firmware/.../button.ino).
class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key});

  static const _clicks = [
    ('1', 'Включить или выключить лампу. Во время рассвета - выключить будильник'),
    ('2', 'Следующий эффект. На выключенной лампе - белый свет'),
    ('3', 'Предыдущий эффект'),
    ('4', 'Режим прошивки по воздуху (если включён в прошивке)'),
    ('5', 'Показать IP-адрес лампы бегущей строкой'),
    ('6', 'Показать время бегущей строкой'),
    ('7', 'Сменить режим сети: точка доступа / Wi-Fi клиент'),
  ];

  static const _holds = [
    (Icons.light_mode_rounded, 'Удержание', 'Яркость. Направление меняется при каждом новом удержании'),
    (Icons.speed_rounded, '1 нажатие + удержание', 'Скорость эффекта'),
    (Icons.zoom_out_map_rounded, '2 нажатия + удержание', 'Масштаб эффекта'),
    (Icons.wb_incandescent_rounded, 'Удержание выключенной лампы', 'Включить белый свет'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Кнопка лампы')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            color: t.colorScheme.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lock_reset_rounded, color: t.colorScheme.onTertiaryContainer, size: 28),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Сброс забытого пароля', style: t.textTheme.titleLarge?.copyWith(color: t.colorScheme.onTertiaryContainer)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final (i, s) in const [
                    'Три раза коротко нажмите кнопку',
                    'На третьем нажатии не отпускайте - держите 5 секунд',
                    'Лампа мигнёт белым три раза: пароль снят',
                  ].indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: t.colorScheme.onTertiaryContainer,
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(fontSize: 13, color: t.colorScheme.tertiaryContainer, fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(s, style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onTertiaryContainer)),
                          ),
                        ],
                      ),
                    ),
                  Text(
                    'Не работает, если лампа заблокировала кнопку при включении.',
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onTertiaryContainer),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text('Нажатия подряд', style: t.textTheme.titleLarge),
          Text('Пауза между нажатиями - не больше полсекунды', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          for (final (n, text) in _clicks)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(color: t.colorScheme.primaryContainer, shape: const StarBorder.polygon(sides: 6, pointRounding: 0.5)),
                    child: Text(n, style: t.textTheme.titleLarge?.copyWith(color: t.colorScheme.onPrimaryContainer)),
                  ),
                  title: Text(text),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Text('Удержание', style: t.textTheme.titleLarge),
          const SizedBox(height: 8),
          for (final (icon, gesture, text) in _holds)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Icon(icon, color: t.colorScheme.primary, size: 30),
                  title: Text(gesture, style: t.textTheme.titleMedium),
                  subtitle: Text(text),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
