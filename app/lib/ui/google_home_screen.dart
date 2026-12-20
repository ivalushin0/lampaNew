import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/protocol.dart';
import 'lamp_scope.dart';

/// Голосовое управление через Google Home: настройка облачного посредника (папка cloud/ репозитория).
class GoogleHomeScreen extends StatefulWidget {
  const GoogleHomeScreen({super.key});

  @override
  State<GoogleHomeScreen> createState() => _GoogleHomeScreenState();
}

class _GoogleHomeScreenState extends State<GoogleHomeScreen> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  CloudState? _state;
  bool _loading = true;
  bool _supported = true;
  String? _message;

  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    _load();
    // лампа опрашивает облако сама - показываем свежий статус, пока экран открыт
    _refresh = Timer.periodic(const Duration(seconds: 5), (_) => _reloadStatus());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _reloadStatus() async {
    if (_loading || !_supported) return;
    final s = await LampScope.read(context).cloudStatus();
    if (mounted && s != null) setState(() => _state = s);
  }

  Future<void> _load() async {
    final s = await LampScope.read(context).cloudStatus();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _supported = s != null;
      _state = s;
      if (s != null && s.url.isNotEmpty) _url.text = s.url;
    });
  }

  void _generate() {
    final r = Random.secure();
    _token.text = List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
    setState(() {});
  }

  Future<void> _save() async {
    final err = await LampScope.read(context).setCloud(_url.text, _token.text);
    setState(() => _message = err ?? 'Сохранено. Лампа начнёт опрашивать облако в течение нескольких секунд.');
    if (err == null) {
      await Future<void>.delayed(const Duration(seconds: 6));
      if (mounted) _load();
    }
  }

  String _status(CloudState s) {
    if (!s.configured) return 'Не настроено';
    return switch (s.lastCode) {
      0 => 'Настроено, ждём первого ответа облака',
      200 => 'Облако на связи',
      401 => 'Облако отвергло токен: проверьте LAMP_TOKEN в Worker',
      -1 => 'Нет соединения с облаком',
      -11 => 'Облако отвечает слишком долго. Лампа повторит попытку сама',
      _ => 'Ошибка облака: код ${s.lastCode}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    const steps = [
      ('Разверните облако', 'На компьютере: папка cloud/ репозитория, команды из cloud/README.md (нужен бесплатный аккаунт Cloudflare).'),
      ('Свяжите лампу с облаком', 'Вставьте ниже адрес Worker, сгенерируйте токен и сохраните. Этот же токен задайте в Worker как LAMP_TOKEN.'),
      ('Google Home Developer Console', 'Создайте Cloud-to-cloud интеграцию с адресами /oauth/authorize, /oauth/token и /fulfillment вашего Worker.'),
      ('Приложение Google Home', '«Добавить устройство» → «Работает с Google» → ваша интеграция [test] → пароль привязки (LINK_PASSWORD).'),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Google Home')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text('«Окей, Google, включи свечу на лампе»', style: t.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            'Голосом можно включать и выключать лампу, менять яркость и цвет, выбирать эффекты: огонь, свеча, закат, галактика и другие. '
            'Лампа опрашивает облако раз в 3 секунды, поэтому команда выполняется с небольшой задержкой.',
            style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : !_supported
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          LampScope.of(context).firmwareVersion == null
                              ? 'Прошивка лампы не поддерживает Google Home. Обновите её через «Прошить лампу по USB».'
                              : 'Лампа не ответила на запрос настроек облака. Проверьте, что она на связи, и повторите.',
                          style: t.textTheme.bodyLarge,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () {
                            setState(() => _loading = true);
                            _load();
                          },
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Повторить'),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _state?.lastCode == 200 ? Icons.cloud_done_rounded : Icons.cloud_outlined,
                              color: _state?.lastCode == 200 ? t.colorScheme.primary : t.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(_state == null ? '' : _status(_state!), style: t.textTheme.titleMedium)),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _url,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'Адрес Worker',
                            hintText: 'https://lamp-cloud.имя.workers.dev',
                            helperText: 'Можно http:// или https://',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _token,
                          decoration: InputDecoration(
                            labelText: 'Токен лампы (LAMP_TOKEN)',
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(tooltip: 'Сгенерировать', onPressed: _generate, icon: const Icon(Icons.casino_rounded)),
                                IconButton(
                                  tooltip: 'Скопировать',
                                  onPressed: _token.text.isEmpty ? null : () => Clipboard.setData(ClipboardData(text: _token.text)),
                                  icon: const Icon(Icons.copy_rounded),
                                ),
                              ],
                            ),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        if (_message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_message!)),
                        const SizedBox(height: 16),
                        FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save_rounded), label: const Text('Сохранить в лампу')),
                        if (_state?.configured == true)
                          TextButton(
                            onPressed: () async {
                              await LampScope.read(context).disableCloud();
                              _load();
                            },
                            child: const Text('Отключить облако'),
                          ),
                      ],
                    ),
            ),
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
