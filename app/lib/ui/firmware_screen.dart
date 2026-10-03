import 'dart:async';

import 'package:flutter/material.dart';

import '../core/bundled_firmware.dart';
import 'lamp_scope.dart';

/// Обновление прошивки лампы по домашней сети. Прошивка вложена в приложение.
class FirmwareScreen extends StatefulWidget {
  const FirmwareScreen({super.key});

  @override
  State<FirmwareScreen> createState() => _FirmwareScreenState();
}

class _FirmwareScreenState extends State<FirmwareScreen> {
  BundledFirmware? _fw;
  bool _loaded = false;
  double? _progress;
  String? _status;
  String? _error;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    BundledFirmware.load().then((f) {
      if (mounted) {
        setState(() {
          _fw = f;
          _loaded = true;
        });
      }
    });
  }

  Future<void> _update() async {
    final fw = _fw!;
    final client = LampScope.read(context);
    final host = client.host!;
    setState(() {
      _error = null;
      _progress = 0;
      _status = 'Передаю прошивку на лампу...';
    });
    final err = await client.updateFirmware(fw.bytes, fw.md5hex, (p) {
      if (mounted) setState(() => _progress = p);
    });
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _progress = null;
        _status = null;
        _error = err;
      });
      await client.connect(host);
      return;
    }
    setState(() {
      _progress = null;
      _status = 'Лампа проверила прошивку и перезагружается...';
    });
    await Future<void>.delayed(const Duration(seconds: 12));
    if (!mounted) return;
    await client.connect(host);
    if (!mounted) return;
    setState(() {
      _done = true;
      _status = client.firmwareVersion == fw.version ? 'Готово! Прошивка обновлена.' : 'Лампа перезагрузилась. Проверьте версию ниже.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final client = LampScope.of(context);
    final current = client.firmwareVersion;
    final fw = _fw;
    final same = fw != null && current == fw.version;
    final busy = _progress != null || (_status != null && !_done);

    Widget row(String label, String value, {bool accent = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ),
          Text(value, style: t.textTheme.titleMedium?.copyWith(color: accent ? t.colorScheme.primary : null)),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Прошивка лампы')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  row('На лампе', current ?? 'старая, без обновления по воздуху'),
                  row('В приложении', !_loaded ? '...' : (fw?.version ?? 'не вложена'), accent: fw != null && !same),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (_loaded && fw == null)
            Text('В эту сборку приложения прошивка не вложена. Установите приложение из релиза на GitHub.', style: t.textTheme.bodyLarge)
          else if (fw != null) ...[
            Text(
              same
                  ? 'На лампе уже эта версия. Прошить заново можно, если лампа ведёт себя странно.'
                  : 'Лампа скачает прошивку с телефона по домашнему Wi-Fi, проверит её и перезагрузится. Около минуты. Настройки, Wi-Fi и пароль сохранятся.',
              style: t.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            if (_progress != null) ...[LinearProgressIndicator(value: _progress), const SizedBox(height: 8)],
            if (_status != null) Text(_status!, style: t.textTheme.titleMedium),
            if (_error != null)
              Card(
                color: t.colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!, style: TextStyle(color: t.colorScheme.onErrorContainer)),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: busy || client.isDemo || current == null ? null : _update,
              icon: const Icon(Icons.system_update_alt_rounded),
              label: Text(same ? 'Прошить заново' : 'Обновить прошивку'),
            ),
            const SizedBox(height: 16),
            Text(
              'Не отключайте лампу и не закрывайте приложение, пока идёт обновление. Если что-то пойдёт не так, лампа продолжит работать на старой прошивке.',
              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}
