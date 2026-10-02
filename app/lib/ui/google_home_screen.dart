import 'package:flutter/material.dart';

/// Как подключить лампу к Google Home (через облачный посредник на Cloudflare Workers).
class GoogleHomeScreen extends StatelessWidget {
  const GoogleHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    const steps = [
      ('Облачный посредник', 'Разверните Worker из папки cloud/ репозитория в своём аккаунте Cloudflare (инструкция в cloud/README.md).'),
      ('Лампа', 'Включите в прошивке опрос облака и укажите адрес Worker и токен лампы, затем прошейте лампу.'),
      ('Google Home Developer Console', 'Создайте интеграцию Cloud-to-cloud, укажите адреса Worker для авторизации и выполнения команд.'),
      ('Приложение Google Home', 'Добавьте устройство: «Работает с Google» → интеграция с пометкой [test] → войдите кодом из Worker.'),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Google Home')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text('«Окей, Google, включи лампу»', style: t.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            'Голосом можно включать и выключать лампу, менять яркость и выбирать некоторые эффекты. '
            'Лампа сама опрашивает облачный посредник раз в несколько секунд, поэтому команда выполняется с небольшой задержкой.',
            style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          for (final (i, (title, text)) in steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: CircleAvatar(
                    child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  title: Text(title, style: t.textTheme.titleMedium),
                  subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: Text(text)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
