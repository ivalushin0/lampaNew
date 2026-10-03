import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'firmware_screen.dart';
import 'google_home_screen.dart';
import 'guide_screen.dart';
import 'lamp_scope.dart';
import 'service_screen.dart';
import 'update_tile.dart';

/// Адрес страницы прошивки по USB (GitHub Pages репозитория).
const flasherUrl = 'https://ivalushin0.github.io/lampaNew/';

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final client = LampScope.of(context);
    final s = client.state;

    Widget group(String title, List<Widget> tiles) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text(title, style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.primary)),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(children: tiles),
          ),
        ],
      ),
    );

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
            child: Text('Ещё', style: t.textTheme.displaySmall),
          ),
          group('Лампа', [
            ListTile(
              leading: const Icon(Icons.lan_rounded),
              title: Text(client.isDemo ? 'Демо-режим' : 'Адрес ${client.host}'),
              subtitle: Text(s == null ? 'нет данных' : (s.espMode == 1 ? 'Клиент Wi-Fi' : 'Точка доступа')),
              trailing: TextButton(onPressed: client.forget, child: const Text('Сменить')),
            ),
            ListTile(
              leading: Icon(client.passwordSet ? Icons.lock_rounded : Icons.lock_open_rounded),
              title: const Text('Пароль'),
              subtitle: Text(
                !client.passwordSupported
                    ? 'Прошивка лампы не поддерживает пароль'
                    : client.passwordSet
                    ? 'Задан. Нажмите, чтобы сменить или снять'
                    : 'Не задан - лампой может управлять любой в сети',
              ),
              enabled: client.passwordSupported,
              onTap: () => _passwordDialog(context),
            ),
            ListTile(
              leading: const Icon(Icons.wifi_rounded),
              title: const Text('Подключить к другому Wi-Fi'),
              subtitle: const Text('Лампа найдёт сети, вы выберете нужную'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: client.isDemo || s == null ? null : () => client.startWizard(fromStep: 2),
            ),
            ListTile(
              leading: const Icon(Icons.build_rounded),
              title: const Text('Сервис'),
              subtitle: const Text('Бегущая строка, сбросы, полный сброс'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ServiceScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.wifi_tethering_rounded),
              title: const Text('Режим сети'),
              subtitle: const Text('Переключить: точка доступа / клиент Wi-Fi'),
              onTap: s == null ? null : () => _networkDialog(context, s.espMode),
            ),
            const _TimeSyncTile(),
            ListTile(
              leading: const Icon(Icons.memory_rounded),
              title: const Text('Прошивка лампы'),
              subtitle: Text(client.firmwareVersion ?? 'Старая версия: без пароля, новых эффектов и Google Home'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FirmwareScreen())),
            ),
          ]),
          group('Приложение', [const UpdateTile()]),
          group('Помощь', [
            ListTile(
              leading: const Icon(Icons.touch_app_rounded),
              title: const Text('Кнопка лампы'),
              subtitle: const Text('Все жесты, вспышки и скрытые команды'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GuideScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.record_voice_over_rounded),
              title: const Text('Google Home'),
              subtitle: const Text('Управление голосом'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GoogleHomeScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.usb_rounded),
              title: const Text('Прошить лампу по USB'),
              subtitle: const Text('Страница в браузере Chrome на компьютере'),
              trailing: const Icon(Icons.open_in_new_rounded),
              onTap: () => launchUrl(Uri.parse(flasherUrl), mode: LaunchMode.externalApplication),
            ),
          ]),
        ],
      ),
    );
  }

  Future<void> _passwordDialog(BuildContext context) async {
    final client = LampScope.read(context);
    final pw = TextEditingController();
    final pw2 = TextEditingController();
    String? error;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          icon: const Icon(Icons.key_rounded),
          title: Text(client.passwordSet ? 'Сменить пароль' : 'Задать пароль'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pw,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Новый пароль'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pw2,
                obscureText: true,
                decoration: InputDecoration(labelText: 'Повторите пароль', errorText: error),
              ),
              const SizedBox(height: 12),
              const Text('Если забудете пароль: 3 нажатия кнопки лампы и удержание 5 секунд.'),
            ],
          ),
          actions: [
            if (client.passwordSet)
              TextButton(
                onPressed: () async {
                  final e = await client.changePassword('');
                  if (e == null && context.mounted) Navigator.pop(context);
                  setState(() => error = e);
                },
                child: const Text('Снять пароль'),
              ),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
            FilledButton(
              onPressed: () async {
                if (pw.text.length < 4) return setState(() => error = 'Не короче 4 символов');
                if (pw.text != pw2.text) return setState(() => error = 'Пароли не совпадают');
                final e = await client.changePassword(pw.text);
                if (e == null && context.mounted) Navigator.pop(context);
                setState(() => error = e);
              },
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _networkDialog(BuildContext context, int mode) async {
    final client = LampScope.read(context);
    final toClient = mode == 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.wifi_tethering_rounded),
        title: Text(toClient ? 'Подключить к роутеру?' : 'Включить точку доступа?'),
        content: Text(
          toClient
              ? 'Лампа перезагрузится и попробует подключиться к сохранённой сети Wi-Fi. Если сети нет, она поднимет точку доступа для настройки.'
              : 'Лампа перезагрузится и создаст свою сеть «LedLamp» (пароль по умолчанию 31415926). Адрес лампы будет 192.168.4.1.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Переключить')),
        ],
      ),
    );
    if (ok == true) await client.setNetworkMode(toClient ? 1 : 0);
  }
}

class _TimeSyncTile extends StatefulWidget {
  const _TimeSyncTile();

  @override
  State<_TimeSyncTile> createState() => _TimeSyncTileState();
}

class _TimeSyncTileState extends State<_TimeSyncTile> {
  bool _on = true;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => mounted ? setState(() => _on = p.getBool('syncTime') ?? true) : null);
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: const Icon(Icons.schedule_rounded),
    title: const Text('Время с телефона'),
    subtitle: const Text('Передавать время при подключении (нужно, если у лампы нет интернета)'),
    value: _on,
    onChanged: (v) async {
      setState(() => _on = v);
      (await SharedPreferences.getInstance()).setBool('syncTime', v);
    },
  );
}
