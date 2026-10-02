import 'package:flutter/material.dart';

import '../core/lamp_client.dart';
import '../core/transport.dart';
import '../core/transport_factory.dart';
import '../preview/effect_preview.dart';
import 'lamp_scope.dart';

/// Первый экран: поиск лампы в сети, ручной ввод адреса или демо-режим.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _ip = TextEditingController();
  List<DiscoveredLamp> _found = [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    if (udpSupported) _search();
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    try {
      final f = await discoverLamps();
      if (mounted) setState(() => _found = f);
    } catch (_) {
      // поиск может не сработать без Wi-Fi - остаётся ручной ввод
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final client = LampScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            const Center(child: SizedBox(width: 220, child: EffectPreview(effect: 89, scale: 70, speed: 0.4))),
            const SizedBox(height: 16),
            Text('Подключите лампу', style: t.textTheme.headlineLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'Телефон и лампа должны быть в одной сети Wi-Fi. Если лампа работает точкой доступа, подключитесь к сети «LedLamp» и используйте адрес 192.168.4.1.',
              style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (client.error != null && client.status == LampStatus.offline)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Card(
                  color: t.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(client.error!, style: TextStyle(color: t.colorScheme.onErrorContainer)),
                  ),
                ),
              ),
            if (udpSupported) ...[
              Row(
                children: [
                  Text('Найдено в сети', style: t.textTheme.titleLarge),
                  const Spacer(),
                  _searching
                      ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))
                      : IconButton.filledTonal(onPressed: _search, icon: const Icon(Icons.refresh_rounded)),
                ],
              ),
              const SizedBox(height: 8),
              if (_found.isEmpty && !_searching)
                Text(
                  'Лампы не найдены. Введите адрес вручную - его можно узнать 5 нажатиями кнопки на лампе.',
                  style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              for (final l in _found)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    color: t.colorScheme.secondaryContainer,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                      leading: const Icon(Icons.light_rounded, size: 32),
                      title: Text(l.name, style: t.textTheme.titleMedium),
                      subtitle: Text(l.host),
                      trailing: const Icon(Icons.arrow_forward_rounded),
                      onTap: () => client.connect(l.host),
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              TextField(
                controller: _ip,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'IP-адрес лампы', hintText: '192.168.1.50', prefixIcon: Icon(Icons.lan_rounded)),
                onSubmitted: (v) => client.connect(v.trim()),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: client.status == LampStatus.connecting ? null : () => client.connect(_ip.text.trim()),
                icon: client.status == LampStatus.connecting
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.link_rounded),
                label: const Text('Подключиться'),
              ),
            ] else
              Text(
                'В браузере нельзя подключиться к лампе: нужен UDP. Установите приложение на Android или откройте демо.',
                style: t.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => client.connect(LampClient.demoHost),
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('Демо без лампы'),
            ),
          ],
        ),
      ),
    );
  }
}
