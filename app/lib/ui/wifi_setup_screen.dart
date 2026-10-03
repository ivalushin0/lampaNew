import 'dart:async';

import 'package:flutter/material.dart';

import '../core/lamp_client.dart';
import '../core/lamp_wifi.dart';
import '../core/protocol.dart';
import 'lamp_scope.dart';

/// Мастер настройки: подключение к сети лампы, выбор домашнего Wi-Fi, ожидание подключения.
class WifiSetupScreen extends StatefulWidget {
  const WifiSetupScreen({super.key});

  @override
  State<WifiSetupScreen> createState() => _WifiSetupScreenState();
}

enum _Step { power, joinLamp, pickNetwork, connecting, done }

class _WifiSetupScreenState extends State<WifiSetupScreen> {
  _Step _step = _Step.power;
  bool _busy = false;
  String? _error;
  bool _manualJoin = false;
  List<WifiNet>? _nets;
  String _ssid = '';
  String _ip = '';
  int _countdown = 0;
  Timer? _timer;

  LampClient get _client => LampScope.read(context);

  @override
  void initState() {
    super.initState();
    if (LampScope.read(context).wizardStartStep >= 2) {
      _step = _Step.pickNetwork;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _cancel() async {
    _timer?.cancel();
    final c = _client;
    final hadLamp = c.wizardStartStep >= 2;
    c.closeWizard();
    if (!hadLamp) {
      await LampWifi.release();
      c.disconnect();
      await c.forget();
    }
  }

  // ---------------------------------------------------------------- шаг 2: сеть лампы

  Future<void> _joinLamp() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = _manualJoin ? (await LampWifi.bindCurrentWifi() ? 'bound' : 'manual') : await LampWifi.connect();
    if (!mounted) return;
    if (r == 'manual') {
      setState(() {
        _busy = false;
        _manualJoin = true;
      });
      return;
    }
    if (r == 'unavailable') {
      setState(() {
        _busy = false;
        _error = 'Сеть лампы не найдена. Проверьте, что лампа включена и мигнула жёлтым, и попробуйте ещё раз.';
      });
      return;
    }
    await _client.connect(LampWifi.apHost);
    if (!mounted) return;
    final c = _client;
    if (c.status == LampStatus.ready) {
      setState(() {
        _busy = false;
        _step = _Step.pickNetwork;
      });
      _scan();
    } else {
      setState(() {
        _busy = false;
        _error = c.status == LampStatus.needPassword
            ? 'На лампе стоит пароль. Сбросьте его: 3 нажатия кнопки и удержание 5 секунд, затем попробуйте снова.'
            : 'Телефон подключился к сети лампы, но лампа не отвечает. Попробуйте ещё раз.';
      });
    }
  }

  // ---------------------------------------------------------------- шаг 3: выбор сети

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _error = null;
      _nets = null;
    });
    final nets = await _client.wifiScan();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _nets = nets ?? [];
      if (nets == null) _error = 'Лампа не ответила. Нужна прошивка с настройкой Wi-Fi из приложения.';
    });
  }

  Future<void> _pick(WifiNet? net) async {
    final ssidCtl = TextEditingController(text: net?.ssid ?? '');
    final passCtl = TextEditingController();
    var hidden = true;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          final t = Theme.of(context);
          void submit() => Navigator.pop(context, true);
          return Padding(
            // панель поднимается над клавиатурой
            padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(net == null || net.secured ? Icons.wifi_password_rounded : Icons.wifi_rounded, color: t.colorScheme.primary, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(net?.ssid ?? 'Другая сеть', style: t.textTheme.headlineSmall, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (net == null) ...[
                  TextField(
                    controller: ssidCtl,
                    autofocus: true,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'Имя сети', prefixIcon: Icon(Icons.router_rounded)),
                  ),
                  const SizedBox(height: 12),
                ],
                if (net == null || net.secured)
                  TextField(
                    controller: passCtl,
                    obscureText: hidden,
                    autofocus: net != null,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => submit(),
                    decoration: InputDecoration(
                      labelText: 'Пароль Wi-Fi',
                      prefixIcon: const Icon(Icons.key_rounded),
                      suffixIcon: IconButton(
                        icon: Icon(hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                        onPressed: () => setSheet(() => hidden = !hidden),
                      ),
                    ),
                  )
                else
                  Text('Открытая сеть, пароль не нужен', style: t.textTheme.bodyLarge),
                const SizedBox(height: 20),
                FilledButton.icon(onPressed: submit, icon: const Icon(Icons.link_rounded), label: const Text('Подключить лампу')),
              ],
            ),
          );
        },
      ),
    );
    if (ok != true || !mounted) return;
    final ssid = ssidCtl.text.trim();
    final err = await _client.wifiJoin(ssid, passCtl.text);
    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _ssid = ssid;
      _error = null;
      _step = _Step.connecting;
    });
    _waitConnected();
  }

  // ---------------------------------------------------------------- шаг 4: ожидание подключения

  Future<void> _waitConnected() async {
    final started = DateTime.now();
    while (mounted && _step == _Step.connecting) {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      if (!mounted) return;
      final s = await _client.wifiStatus();
      if (!mounted) return;
      if (s != null && s.stage == 2 && s.ip != LampWifi.apHost) {
        setState(() {
          _ip = s.ip;
          _step = _Step.done;
        });
        _finish();
        return;
      }
      if (s != null && s.stage == 3) {
        setState(() {
          _error = 'Неверный пароль от «$_ssid». Выберите сеть и введите пароль ещё раз.';
          _step = _Step.pickNetwork;
        });
        return;
      }
      if (DateTime.now().difference(started) > const Duration(seconds: 45)) {
        setState(() {
          _error = s?.stage == 4
              ? 'Лампа не нашла сеть «$_ssid». Возможно, сеть на 5 ГГц: лампа работает только с 2,4 ГГц.'
              : 'Лампа не смогла подключиться к «$_ssid». Проверьте пароль и попробуйте ещё раз.';
          _step = _Step.pickNetwork;
        });
        return;
      }
    }
  }

  // ---------------------------------------------------------------- шаг 5: переход в домашнюю сеть

  Future<void> _finish() async {
    await LampWifi.release(); // телефон возвращается в домашний Wi-Fi
    setState(() => _countdown = 20); // лампа перезагрузится через 15 секунд после подключения
    _timer = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (!mounted) return t.cancel();
      setState(() => _countdown--);
      if (_countdown <= 0) {
        t.cancel();
        final c = _client;
        c.closeWizard();
        await c.connect(_ip);
      }
    });
  }

  // ---------------------------------------------------------------- интерфейс

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final steps = [_Step.power, _Step.joinLamp, _Step.pickNetwork, _Step.connecting, _Step.done];
    final index = steps.indexOf(_step);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Подключение лампы'),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: _step == _Step.done ? null : _cancel),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  for (var i = 0; i < steps.length; i++)
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        height: 8,
                        decoration: BoxDecoration(
                          color: i <= index ? t.colorScheme.primary : t.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: KeyedSubtree(key: ValueKey(_step), child: _body(t)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _page({required IconData icon, required String title, required List<Widget> children}) {
    final t = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
      children: [
        Icon(icon, size: 56, color: t.colorScheme.primary),
        const SizedBox(height: 16),
        Text(title, style: t.textTheme.headlineMedium),
        const SizedBox(height: 12),
        ...children,
        if (_error != null) ...[
          const SizedBox(height: 16),
          Card(
            color: t.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_error!, style: TextStyle(color: t.colorScheme.onErrorContainer)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _text(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(s, style: Theme.of(context).textTheme.bodyLarge),
  );

  Widget _body(ThemeData t) {
    switch (_step) {
      case _Step.power:
        return _page(
          icon: Icons.power_rounded,
          title: 'Включите лампу',
          children: [
            _text('Новая лампа (или после полного сброса) мигает жёлтым и создаёт свою сеть Wi-Fi «${LampWifi.apName}».'),
            _text(
              'Если лампа раньше была подключена к другой сети, сделайте полный сброс: 4 коротких нажатия кнопки, на четвёртом держите 10 секунд. Лампа мигнёт красным 5 раз.',
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => setState(() => _step = _Step.joinLamp), child: const Text('Лампа мигнула жёлтым')),
          ],
        );
      case _Step.joinLamp:
        return _page(
          icon: Icons.wifi_tethering_rounded,
          title: 'Подключитесь к лампе',
          children: [
            if (!_manualJoin) ...[
              _text('Телефон временно подключится к сети лампы «${LampWifi.apName}». Android спросит разрешение - нажмите «Подключить».'),
              _text('Мобильный интернет и домашний Wi-Fi вернутся сами после настройки.'),
            ] else ...[
              _text(
                'На этой версии Android приложение не может подключиться само. Откройте настройки Wi-Fi телефона и подключитесь к сети «${LampWifi.apName}», пароль ${LampWifi.apPassword}.',
              ),
              _text('Если Android предупредит, что в сети нет интернета, выберите «Оставаться на связи». Затем вернитесь сюда.'),
            ],
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _joinLamp,
              icon: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.link_rounded),
              label: Text(_manualJoin ? 'Я подключился' : 'Подключиться к лампе'),
            ),
          ],
        );
      case _Step.pickNetwork:
        return _page(
          icon: Icons.router_rounded,
          title: 'Выберите домашний Wi-Fi',
          children: [
            _text('Лампа работает только с сетями 2,4 ГГц.'),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Column(children: [CircularProgressIndicator(), SizedBox(height: 12), Text('Лампа ищет сети...')]),
              )
            else ...[
              for (final n in _nets ?? const <WifiNet>[])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      leading: Icon(
                        [
                          Icons.network_wifi_1_bar_rounded,
                          Icons.network_wifi_2_bar_rounded,
                          Icons.network_wifi_3_bar_rounded,
                          Icons.signal_wifi_4_bar_rounded,
                        ][n.bars],
                        color: t.colorScheme.primary,
                      ),
                      title: Text(n.ssid, style: t.textTheme.titleMedium),
                      trailing: n.secured ? const Icon(Icons.lock_rounded, size: 18) : null,
                      onTap: () => _pick(n),
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(onPressed: _scan, icon: const Icon(Icons.refresh_rounded), label: const Text('Искать снова')),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(onPressed: () => _pick(null), icon: const Icon(Icons.edit_rounded), label: const Text('Ввести имя')),
                  ),
                ],
              ),
            ],
          ],
        );
      case _Step.connecting:
        return _page(
          icon: Icons.sync_rounded,
          title: 'Лампа подключается',
          children: [
            _text('Лампа подключается к сети «$_ssid». Обычно это занимает 5-15 секунд.'),
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ],
        );
      case _Step.done:
        return _page(
          icon: Icons.check_circle_rounded,
          title: 'Готово!',
          children: [
            _text('Лампа подключилась к «$_ssid», её адрес $_ip.'),
            _text(_countdown > 0 ? 'Лампа перезагружается, телефон возвращается в домашнюю сеть. Подключимся через $_countdown с.' : 'Подключаемся к лампе...'),
            const SizedBox(height: 16),
            LinearProgressIndicator(value: _countdown > 0 ? 1 - _countdown / 20 : null),
          ],
        );
    }
  }
}
