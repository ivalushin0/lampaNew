import 'package:flutter/material.dart';

import 'lamp_scope.dart';

/// Сервис: бегущая строка, случайные настройки в цикле, сбросы.
class ServiceScreen extends StatefulWidget {
  const ServiceScreen({super.key});

  @override
  State<ServiceScreen> createState() => _ServiceScreenState();
}

class _ServiceScreenState extends State<ServiceScreen> {
  final _text = TextEditingController();

  void _done(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded),
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
          ],
        ),
      ) ==
      true;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final client = LampScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Сервис')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Бегущая строка', style: t.textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text('Текст для эффекта «Бегущая строка» (№ 88)', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _text,
                    maxLength: 120,
                    decoration: const InputDecoration(labelText: 'Текст'),
                  ),
                  FilledButton.icon(
                    onPressed: () async {
                      if (_text.text.trim().isEmpty) return;
                      await client.setRunningText(_text.text.trim());
                      await client.selectEffect(88);
                      _done('Текст отправлен');
                    },
                    icon: const Icon(Icons.send_rounded),
                    label: const Text('Показать на лампе'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.casino_rounded),
                  title: const Text('Случайные настройки в «Цикле»'),
                  subtitle: const Text('Каждый эффект цикла включается со случайной скоростью и масштабом'),
                  trailing: Wrap(
                    spacing: 4,
                    children: [
                      TextButton(
                        onPressed: () async {
                          await client.setRandomInCycle(true);
                          _done('Включено');
                        },
                        child: const Text('Вкл'),
                      ),
                      TextButton(
                        onPressed: () async {
                          await client.setRandomInCycle(false);
                          _done('Выключено');
                        },
                        child: const Text('Выкл'),
                      ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.settings_backup_restore_rounded),
                  title: const Text('Заводские настройки эффектов'),
                  subtitle: const Text('Яркость, скорость и масштаб всех эффектов'),
                  onTap: () async {
                    if (await _confirm('Сбросить настройки эффектов?', 'Яркость, скорость и масштаб всех эффектов вернутся к заводским.', 'Сбросить')) {
                      await client.resetEffects();
                      _done('Настройки эффектов сброшены');
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.wifi_off_rounded),
                  title: const Text('Забыть домашний Wi-Fi'),
                  subtitle: const Text('После перезагрузки лампа создаст сеть «LedLamp 1» для настройки'),
                  onTap: () async {
                    if (await _confirm(
                      'Забыть Wi-Fi?',
                      'Лампа забудет домашнюю сеть. После перезагрузки её нужно будет подключить заново через «Новая лампа».',
                      'Забыть',
                    )) {
                      await client.resetWifi();
                      _done('Сеть забыта. Перезагрузите лампу');
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: t.colorScheme.errorContainer,
            child: ListTile(
              contentPadding: const EdgeInsets.all(16),
              leading: Icon(Icons.restart_alt_rounded, color: t.colorScheme.onErrorContainer),
              title: Text('Полный сброс', style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.onErrorContainer)),
              subtitle: Text(
                'Стирает Wi-Fi, пароль, будильники, Google Home и настройки эффектов. То же самое - 4 нажатия кнопки и удержание 10 секунд.',
                style: TextStyle(color: t.colorScheme.onErrorContainer),
              ),
              onTap: () async {
                if (!await _confirm(
                  'Полный сброс лампы?',
                  'Лампа станет как новая и создаст сеть «LedLamp 1». Подключить её можно будет через «Новая лампа».',
                  'Сбросить всё',
                )) {
                  return;
                }
                final ok = await client.factoryReset();
                if (!ok) {
                  _done('Лампа не ответила. Нужна прошивка с полным сбросом или жест кнопкой');
                  return;
                }
                if (!context.mounted) return;
                Navigator.of(context).popUntil((r) => r.isFirst);
                client.disconnect();
                await client.forget();
              },
            ),
          ),
        ],
      ),
    );
  }
}
