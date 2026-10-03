import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ota_update/ota_update.dart';

import '../core/updater.dart';

/// Пункт «Обновление приложения»: проверка новой версии на GitHub, загрузка и установка.
class UpdateTile extends StatefulWidget {
  const UpdateTile({super.key});

  @override
  State<UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<UpdateTile> {
  UpdateCheck? _check;
  bool _checking = false;
  double? _progress;
  String? _status;
  StreamSubscription<OtaEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() => _checking = true);
    final c = await Updater.check();
    if (mounted) {
      setState(() {
        _check = c;
        _checking = false;
      });
    }
  }

  void _install(AppUpdate u) {
    setState(() {
      _progress = 0;
      _status = 'Загрузка...';
    });
    _sub = OtaUpdate().execute(u.apkUrl, destinationFilename: 'lamp.apk').listen(
      (e) {
        setState(() {
          switch (e.status) {
            case OtaStatus.DOWNLOADING:
              _progress = (double.tryParse(e.value ?? '') ?? 0) / 100;
              _status = 'Загрузка ${e.value}%';
            case OtaStatus.INSTALLING:
            case OtaStatus.INSTALLATION_DONE:
              _progress = null;
              _status = 'Подтвердите установку в окне Android';
            case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
              _progress = null;
              _status = 'Разрешите установку приложений из этого источника и нажмите ещё раз';
            default:
              _progress = null;
              _status = 'Не удалось обновить: ${e.value ?? e.status.name}';
          }
        });
      },
      onError: (Object e) => setState(() {
        _progress = null;
        _status = 'Не удалось обновить: $e';
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = _check;
    final u = c?.update;
    final subtitle = _checking
        ? 'Проверяю...'
        : c == null
        ? ''
        : c.error != null
        ? '${c.currentVersion}. ${c.error}'
        : u == null
        ? 'Версия ${c.currentVersion} - последняя'
        : 'Доступна новая версия: ${u.version}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: Icon(u != null ? Icons.system_update_rounded : Icons.update_rounded, color: u != null ? t.colorScheme.primary : null),
          title: const Text('Обновление приложения'),
          subtitle: Text(subtitle),
          trailing: u != null && _progress == null
              ? FilledButton(onPressed: () => _install(u), child: const Text('Обновить'))
              : IconButton(onPressed: _checking ? null : _run, icon: const Icon(Icons.refresh_rounded), tooltip: 'Проверить'),
        ),
        if (u != null && u.notes.isNotEmpty && _status == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 16, 12),
            child: Text(u.notes, maxLines: 6, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall),
          ),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_status!, style: t.textTheme.bodyMedium),
                if (_progress != null) ...[const SizedBox(height: 8), LinearProgressIndicator(value: _progress)],
              ],
            ),
          ),
      ],
    );
  }
}
