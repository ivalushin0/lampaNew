import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth.dart';
import 'effect_catalog.dart';
import 'effect_info.dart';
import 'lamp_wifi.dart';
import 'protocol.dart';
import 'transport.dart';
import 'transport_demo.dart';
import 'transport_factory.dart';

enum LampStatus { disconnected, connecting, needPassword, ready, offline }

/// Состояние подключения к лампе и все команды управления.
class LampClient extends ChangeNotifier {
  LampClient({LampTransport Function(String host)? transportFactory, Future<List<DiscoveredLamp>> Function()? discover})
      : _factory = transportFactory ?? createUdpTransport,
        _discover = discover ?? discoverLamps;

  static const demoHost = 'demo';

  final LampTransport Function(String host) _factory;
  final Future<List<DiscoveredLamp>> Function() _discover;
  LampTransport? _transport;
  Timer? _poll;
  SharedPreferences? _prefs;

  LampStatus status = LampStatus.disconnected;
  String? host;
  String? error;
  LampState? state;
  AlarmsState? alarms;
  TimerState? timer;
  CycleState? cycle;
  bool passwordSet = false;
  bool passwordSupported = true;

  /// Открыт мастер настройки Wi-Fi (главный экран не показывается, пока он не закрыт).
  bool wizard = false;

  /// С какого шага открыть мастер: 0 - с начала (новая лампа), 2 - сразу выбор сети (лампа уже на связи).
  int wizardStartStep = 0;

  void startWizard({int fromStep = 0}) {
    wizard = true;
    wizardStartStep = fromStep;
    notifyListeners();
  }

  void closeWizard() {
    wizard = false;
    notifyListeners();
  }

  /// Версия прошивки лампы (команда VER); null - старая прошивка без этой команды.
  String? firmwareVersion;

  /// Поворот картинки вокруг лампы в столбцах матрицы (0..[rotationColumns]-1); null - прошивка не умеет.
  int? rotation;
  int rotationColumns = 16;
  int _missed = 0;

  bool get isDemo => host == demoHost;
  EffectInfo get effect => effectCatalog[(state?.effect ?? 0).clamp(0, effectCatalog.length - 1)];

  Future<SharedPreferences> get _p async => _prefs ??= await SharedPreferences.getInstance();

  Future<String?> lastHost() async => (await _p).getString('host');

  // ---------------------------------------------------------------- подключение

  /// [name] - имя лампы из ответа DISCOVER: по нему лампа находится снова, если у неё сменился адрес.
  Future<void> connect(String newHost, {LampTransport? transport, String? name}) async {
    disconnect();
    host = newHost;
    status = LampStatus.connecting;
    error = null;
    notifyListeners();
    try {
      _transport = transport ?? (newHost == demoHost ? DemoTransport() : _factory(newHost));
    } catch (e) {
      status = LampStatus.offline;
      error = 'Не удалось открыть соединение: $e';
      notifyListeners();
      return;
    }
    final p = await _p;
    if (name != null) {
      p.setString('lampName', name);
    } else if (p.getString('host') != newHost) {
      p.remove('lampName'); // другой адрес введён вручную - прежнее имя к нему не относится
    }
    p.setString('host', newHost);
    await _authenticate();
    if (status == LampStatus.offline) unawaited(_rediscover());
  }

  /// «Повторить»: сначала прежний адрес, если он молчит - поиск лампы в сети.
  Future<void> retry() async {
    final h = host;
    if (h == null) return;
    await connect(h);
  }

  bool _discovering = false;

  /// Лампа не отвечает по прежнему адресу: роутер мог выдать ей новый. Ищем её в сети и переподключаемся.
  Future<void> _rediscover() async {
    final h = host;
    if (_discovering || h == null || isDemo || h == LampWifi.apHost) return;
    _discovering = true;
    try {
      final found = await _discover();
      if (host != h || status == LampStatus.ready) return; // пока искали, связь вернулась или выбрана другая лампа
      final lamp = pickLamp(found, oldHost: h, name: (await _p).getString('lampName'));
      if (lamp == null) return;
      if (lamp.host == h) {
        _reopen(); // лампа на месте, но наш сокет мог умереть
      } else {
        await connect(lamp.host, name: lamp.name);
      }
    } catch (_) {
      // поиск не сработал (нет Wi-Fi) - останемся на прежнем адресе
    } finally {
      _discovering = false;
    }
  }

  /// Какую из найденных ламп считать нашей: по прежнему адресу, по имени или единственную в сети.
  static DiscoveredLamp? pickLamp(List<DiscoveredLamp> found, {required String oldHost, String? name}) {
    for (final l in found) {
      if (l.host == oldHost) return l;
    }
    if (name != null) {
      final same = found.where((l) => l.name == name).toList();
      if (same.length == 1) return same.first;
    }
    return found.length == 1 ? found.first : null;
  }

  Future<void> _authenticate() async {
    final t = _transport;
    if (t == null) return;
    final reply = await t.request('AUTH_REQ', expect: 'AUTH');
    if (reply == null) {
      // прошивка без поддержки пароля не отвечает на AUTH_REQ - проверяем обычным запросом состояния
      if (await t.request(Cmd.get, expect: 'CURR') != null) {
        passwordSupported = false;
        passwordSet = false;
        await _onReady();
        return;
      }
      status = LampStatus.offline;
      error = 'Лампа не отвечает. Проверьте, что телефон и лампа в одной сети Wi-Fi.';
      notifyListeners();
      return;
    }
    passwordSupported = true;
    if (reply.startsWith('AUTH_LOCKED')) {
      status = LampStatus.needPassword;
      error = 'Слишком много попыток. Подождите ${reply.split(' ').last} с.';
      notifyListeners();
      return;
    }
    if (reply.startsWith('AUTH_NONCE')) {
      passwordSet = true;
      final key = (await _p).getString('key:$host');
      if (key == null || !await _answer(reply.substring(11), key)) {
        status = LampStatus.needPassword;
        notifyListeners();
        return;
      }
    } else {
      passwordSet = false; // AUTH_OPEN или прошивка без поддержки пароля
    }
    await _onReady();
  }

  Future<bool> _answer(String nonce, String key) async {
    final r = await _transport?.request('AUTH ${authResponse(nonce, key)}', expect: 'AUTH');
    if (r != null && r.startsWith('AUTH_LOCKED')) error = 'Слишком много попыток. Подождите ${r.split(' ').last} с.';
    return r == 'AUTH_OK';
  }

  /// Ввод пароля на экране блокировки.
  Future<bool> unlock(String password) async {
    final t = _transport;
    if (t == null) return false;
    error = null;
    final reply = await t.request('AUTH_REQ', expect: 'AUTH');
    if (reply == null || !reply.startsWith('AUTH_NONCE')) {
      if (reply == 'AUTH_OPEN') {
        await _onReady();
        return true;
      }
      error = reply?.startsWith('AUTH_LOCKED') == true ? 'Слишком много попыток. Подождите ${reply!.split(' ').last} с.' : 'Лампа не отвечает';
      notifyListeners();
      return false;
    }
    final key = deriveKey(password);
    if (!await _answer(reply.substring(11), key)) {
      error ??= 'Неверный пароль';
      notifyListeners();
      return false;
    }
    (await _p).setString('key:$host', key);
    await _onReady();
    return true;
  }

  Future<void> _onReady() async {
    status = LampStatus.ready;
    error = null;
    _missed = 0;
    notifyListeners();
    await refresh();
    if ((await _p).getBool('syncTime') ?? true) await _send(Cmd.setTime(DateTime.now()));
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _heartbeat());
  }

  Future<void> _heartbeat() async {
    final s = await _send(Cmd.get, expect: 'CURR');
    if (s == null) {
      if (++_missed >= 4 && status == LampStatus.ready) {
        status = LampStatus.offline;
        error = 'Связь с лампой потеряна';
        notifyListeners();
      }
      if (status == LampStatus.offline && _missed % 5 == 0) _reopen();
      if (status == LampStatus.offline && _missed % 15 == 5) unawaited(_rediscover()); // ~10 с без связи, затем раз в 30 с
    } else if (status == LampStatus.offline) {
      status = LampStatus.ready;
      error = null;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    await _send(Cmd.get, expect: 'CURR');
    await _send(Cmd.alarmsGet, expect: 'ALMS');
    await _send(Cmd.timerGet, expect: 'TMR');
    await _send(Cmd.cycleGet, expect: 'FAV');
    final v = await _transport?.request('VER', expect: 'VER ');
    if (v != null) {
      firmwareVersion = v.substring(4).trim();
      notifyListeners();
      await _send(Cmd.rotationGet, expect: 'ROT '); // у старой прошивки команды нет - ползунок не покажется
    }
  }

  void disconnect() {
    _poll?.cancel();
    _poll = null;
    for (final t in _throttles.values) {
      t.timer?.cancel();
    }
    _throttles.clear();
    _pending.clear();
    _transport?.close();
    _transport = null;
    status = LampStatus.disconnected;
    state = null;
    alarms = null;
    timer = null;
    cycle = null;
    rotation = null;
  }

  Future<void> forget() async {
    final p = await _p;
    if (host != null) p.remove('key:$host');
    p.remove('host');
    disconnect();
    host = null;
    notifyListeners();
  }

  /// Отправка команды; ответ разбирается и обновляет состояние. Если сессия истекла - повторный вход.
  Future<String?> _send(String command, {String? expect, Duration timeout = const Duration(milliseconds: 900)}) async {
    final t = _transport;
    if (t == null) return null;
    expect ??= _expectFor(command);
    var reply = await t.request(command, expect: expect, timeout: timeout);
    if (reply == 'AUTH_REQUIRED') {
      final key = (await _p).getString('key:$host');
      final n = await t.request('AUTH_REQ', expect: 'AUTH');
      if (key != null && n != null && n.startsWith('AUTH_NONCE') && await _answer(n.substring(11), key)) {
        reply = await t.request(command, expect: expect, timeout: timeout);
      } else {
        _poll?.cancel();
        status = LampStatus.needPassword;
        notifyListeners();
        return null;
      }
    }
    if (reply == null) return null;
    _apply(reply);
    if (expect != null && !reply.startsWith(expect)) return null;
    return reply;
  }

  /// Какой ответ лампа присылает на команду - чтобы не принять запоздавший ответ на другую команду.
  static String? _expectFor(String command) {
    if (RegExp(r'^(GET|EFF|BRI|SPD|SCA|P_ON|P_OFF|RND_)').hasMatch(command)) return 'CURR';
    if (RegExp(r'^(ALM_|DAWN)').hasMatch(command)) return 'ALMS';
    if (command.startsWith('TMR_')) return 'TMR';
    if (command.startsWith('FAV_')) return 'FAV';
    if (command.startsWith('WIFI_SET')) return 'WIFI_';
    if (command.startsWith('WIFI_')) return command.split(' ').first;
    if (command.startsWith('FACTORY_RESET')) return 'RESET_OK';
    if (command.startsWith('ROT')) return 'ROT ';
    return null;
  }

  /// Приложение вернулось на экран: телефон мог усыпить сеть, поэтому сбрасываем счётчик пропусков и обновляем всё.
  Future<void> resume() async {
    if (status != LampStatus.ready && status != LampStatus.offline) return;
    if (status == LampStatus.offline) _reopen();
    _missed = 0;
    await refresh();
  }

  /// Новый сокет вместо старого: Android может закрыть сокет свёрнутого приложения или при смене сети,
  /// и тогда запросы молча пропадают до переподключения.
  void _reopen() {
    final h = host;
    if (h == null || isDemo) return;
    try {
      final fresh = _factory(h);
      _transport?.close();
      _transport = fresh;
    } catch (_) {}
  }

  void _apply(String reply) {
    var changed = true;
    if (reply.startsWith('CURR')) {
      final s = LampState.parse(reply);
      if (s != null) {
        _missed = 0;
        if (_pending.isEmpty) state = s;
      }
    } else if (reply.startsWith('ALMS')) {
      alarms = AlarmsState.parse(reply) ?? alarms;
    } else if (reply.startsWith('TMR')) {
      timer = TimerState.parse(reply) ?? timer;
    } else if (reply.startsWith('FAV')) {
      cycle = CycleState.parse(reply) ?? cycle;
    } else if (reply.startsWith('ROT ')) {
      final p = reply.split(' ');
      final r = p.length > 1 ? int.tryParse(p[1]) : null;
      final n = p.length > 2 ? int.tryParse(p[2]) : null;
      if (n != null && n > 0) rotationColumns = n;
      if (r != null && !_pending.contains('rot')) rotation = r;
    } else {
      changed = false;
    }
    if (changed) notifyListeners();
  }

  // ---------------------------------------------------------------- управление

  final Map<String, _Throttle> _throttles = {};

  /// Пока ползунок двигается, ответы лампы не откатывают его назад.
  final Set<String> _pending = {};

  /// Ползунки: первое значение уходит сразу, дальше не чаще раза в 120 мс, последнее - всегда.
  /// Следующая команда ждёт ответа на предыдущую, чтобы не копить очередь, пока лампа занята.
  void _throttled(String key, String command) {
    _pending.add(key);
    final t = _throttles.putIfAbsent(key, _Throttle.new)..next = command;
    _pump(key, t);
  }

  void _pump(String key, _Throttle t) {
    if (t.busy || t.timer != null) return;
    final command = t.next;
    if (command == null) {
      _throttles.remove(key);
      _pending.remove(key);
      return;
    }
    t
      ..next = null
      ..busy = true
      ..timer = Timer(const Duration(milliseconds: 120), () {
        t.timer = null;
        _pump(key, t);
      });
    _send(command).whenComplete(() {
      t.busy = false;
      _pump(key, t);
    });
  }

  /// Повернуть картинку вокруг лампы (ползунок в настройках: лампа сразу показывает новое положение).
  void setRotation(int columns) {
    rotation = columns % rotationColumns;
    notifyListeners();
    _throttled('rot', Cmd.rotation(rotation!));
  }

  Future<void> setPower(bool on) async {
    state = state?.copyWith(on: on);
    notifyListeners();
    await _send(on ? Cmd.powerOn : Cmd.powerOff);
  }

  Future<void> selectEffect(int id) async {
    state = state?.copyWith(effect: id);
    notifyListeners();
    await _send(Cmd.effect(id));
    if (state?.on == false) await setPower(true);
  }

  void setBrightness(int v) {
    state = state?.copyWith(brightness: v);
    notifyListeners();
    _throttled('bri', Cmd.brightness(v));
  }

  void setSpeed(int v) {
    state = state?.copyWith(speed: v);
    notifyListeners();
    _throttled('spd', Cmd.speed(v));
  }

  void setScale(int v) {
    state = state?.copyWith(scale: v);
    notifyListeners();
    _throttled('sca', Cmd.scale(v));
  }

  Future<void> randomSettings() => _send(Cmd.randomSettings);

  final _random = math.Random();

  /// «Случайно»: другой эффект из списка и случайные, но удачные настройки для него.
  Future<void> randomEffect() async {
    final current = state?.effect;
    final choices = [for (final e in effectCatalog) if (!e.isUtility && e.id != current) e];
    if (choices.isEmpty) return;
    final e = choices[_random.nextInt(choices.length)];
    final brightness = state?.brightness;
    await selectEffect(e.id);
    // у каждого эффекта в лампе своя яркость: возвращаем ту, что выставил хозяин - «Случайно» её не меняет
    if (brightness != null) {
      state = state?.copyWith(brightness: brightness);
      await _send(Cmd.brightness(brightness));
    }
    if (e.id >= 81) {
      // у мягких эффектов (81-86) в прошивке нет своих случайных настроек: RND_1 осталась бы невыполненной
      // и сработала бы на следующем выбранном эффекте - выбираем сами в пределах эффекта
      await _send(Cmd.speed(e.speedMin + _random.nextInt(e.speedMax - e.speedMin + 1)));
      await _send(Cmd.scale(e.scaleMin + _random.nextInt(e.scaleMax - e.scaleMin + 1)));
    } else {
      // прошивка подбирает удачные настройки сама, но на RND_1 не отвечает: не ждём ответа, затем читаем состояние
      await _transport?.request(Cmd.randomSettings, expect: 'CURR', timeout: const Duration(milliseconds: 150));
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await _send(Cmd.get, expect: 'CURR');
    }
  }
  Future<void> defaultSettings() => _send(Cmd.defaultSettings);

  Future<void> setAlarm(int day, {bool? enabled, int? minutes}) async {
    if (minutes != null) await _send(Cmd.alarmTime(day, minutes));
    if (enabled != null) await _send(Cmd.alarmOn(day, enabled));
  }

  Future<void> setDawn(int index) => _send(Cmd.dawn(index));

  Future<void> setTimer(Duration? d) async {
    await _send(Cmd.timerSet(d != null, d?.inSeconds ?? 0));
  }

  Future<void> setCycle(CycleState c) async {
    cycle = c;
    notifyListeners();
    await _send(c.command());
  }

  /// «Смена эффектов»: включить или выключить. Если в смену не выбран ни один эффект, берутся все
  /// (иначе прошивке нечего перебирать и включение ничего не делает).
  Future<void> setCycleRunning(bool on) async {
    final c = cycle;
    if (c == null) return;
    var included = c.included;
    if (on && !included.any((x) => x)) {
      included = [for (var i = 0; i < included.length; i++) i < effectCatalog.length && !effectCatalog[i].isUtility];
    }
    await setCycle(CycleState(on, c.interval, c.dispersion, true, included));
    // Прошивка делает первую смену только через интервал, а на «Белом свете» не из списка не меняет эффекты вовсе.
    // Поэтому переключаем сразу: у горящей лампы - чтобы было видно, что работает, у выключенной - если текущего
    // эффекта нет в списке (лампа загорится уже с эффектом из списка).
    final s = state;
    if (!on || s == null || !(s.on || s.effect >= included.length || !included[s.effect])) return;
    for (var i = 1; i <= included.length; i++) {
      final id = (s.effect + i) % included.length;
      if (!included[id]) continue;
      if (id == s.effect) break;
      if (s.on) {
        await selectEffect(id);
      } else {
        state = s.copyWith(effect: id);
        notifyListeners();
        await _send(Cmd.effect(id));
      }
      break;
    }
  }

  /// Смена эффектов включена, но стоит на месте: прошивка не уходит с «Белого света», если его нет в списке смены.
  bool get cyclePaused {
    final c = cycle, s = state;
    return c != null && s != null && c.running && s.effect == 0 && !(c.included.isNotEmpty && c.included[0]);
  }

  Future<void> setNetworkMode(int mode) => _send(Cmd.networkMode(mode));
  Future<void> resetWifi() => _send(Cmd.resetWifi);

  // ---------------------------------------------------------------- Wi-Fi и сервис

  /// Сети Wi-Fi, которые видит лампа (поиск занимает 2-3 секунды). null - лампа не ответила.
  Future<List<WifiNet>?> wifiScan() async {
    final r = await _send(Cmd.wifiScan, timeout: const Duration(seconds: 8));
    if (r == null) return null;
    final count = int.tryParse(r.split(' ').last) ?? 0;
    final nets = <String, WifiNet>{};
    for (var i = 0; i < count && i < 30; i++) {
      final item = await _send(Cmd.wifiItem(i), timeout: const Duration(milliseconds: 1200));
      final n = item == null ? null : WifiNet.parse(item);
      if (n == null || n.ssid.isEmpty) continue;
      final old = nets[n.ssid];
      if (old == null || old.rssi < n.rssi) nets[n.ssid] = n; // одна сеть - несколько точек доступа: берём лучшую
    }
    return nets.values.toList()..sort((a, b) => b.rssi.compareTo(a.rssi));
  }

  /// Задать лампе сеть Wi-Fi. Возвращает текст ошибки или null.
  Future<String?> wifiJoin(String ssid, String password) async {
    if (ssid.isEmpty || ssid.length > 32) return 'Имя сети - от 1 до 32 символов';
    if (password.isNotEmpty && password.length < 8) return 'Пароль Wi-Fi - не короче 8 символов';
    final r = await _send(Cmd.wifiSet(ssid, password), timeout: const Duration(seconds: 2));
    if (r == 'WIFI_OK') return null;
    return r == null ? 'Лампа не ответила' : 'Лампа не приняла сеть';
  }

  Future<WifiStatus?> wifiStatus() async {
    final r = await _send(Cmd.wifiStatus, timeout: const Duration(milliseconds: 1200));
    return r == null ? null : WifiStatus.parse(r);
  }

  /// Полный сброс лампы: Wi-Fi, пароль, облако, будильники, настройки эффектов. Лампа перезагрузится в режим настройки.
  Future<bool> factoryReset() async {
    final ok = await _send(Cmd.factoryReset, timeout: const Duration(seconds: 2)) == 'RESET_OK';
    if (ok) {
      final p = await _p;
      p.remove('key:$host');
      p.remove('host');
    }
    return ok;
  }

  Future<void> resetEffects() => _send(Cmd.resetEffects);
  Future<void> setRunningText(String text) => _send(Cmd.runningText(text));
  Future<void> setRandomInCycle(bool on) => _send(Cmd.randomInCycle(on));

  // ---------------------------------------------------------------- обновление прошивки

  /// Отправить лампе новую прошивку. Возвращает текст ошибки или null; после успеха лампа перезагрузится.
  Future<String?> updateFirmware(List<int> bytes, String md5hex, void Function(double) onProgress) async {
    final h = host;
    if (h == null || isDemo) return 'В демо-режиме прошивку не обновить';
    final r = await _send('FWUPD_BEGIN $md5hex', expect: 'FWUPD_', timeout: const Duration(seconds: 2));
    if (r == null) return 'Лампа не ответила. Обновление из приложения есть только в новой прошивке - первый раз прошейте по проводу';
    final m = RegExp(r'^FWUPD_READY (\d+) (\w+)').firstMatch(r);
    if (m == null) return 'Лампа отказала: $r';
    _poll?.cancel(); // пока идёт прошивка, лампа не отвечает на запросы состояния
    try {
      final res = await uploadFirmware(h, int.parse(m.group(1)!), m.group(2)!, bytes, onProgress);
      if (res != 'OK') return 'Не удалось: $res';
      return null;
    } catch (e) {
      return 'Связь прервалась: $e';
    }
  }

  // ---------------------------------------------------------------- Google Home

  /// Состояние облака на лампе; null - лампа не ответила (прошивка без поддержки облака).
  Future<CloudState?> cloudStatus() async {
    final r = await _transport?.request(Cmd.cloudGet, expect: 'CLOUD', timeout: const Duration(milliseconds: 1500));
    return r == null ? null : CloudState.parse(r);
  }

  /// Сохранить адрес облака и токен лампы. Возвращает текст ошибки или null.
  Future<String?> setCloud(String url, String token) async {
    final u = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (!u.startsWith('https://') && !u.startsWith('http://')) {
      return 'Адрес должен начинаться с http:// или https://';
    }
    if (token.length < 8 || token.contains(' ')) return 'Токен - не короче 8 символов, без пробелов';
    final r = await _transport?.request(Cmd.cloudSet(u, token), expect: 'CLOUD');
    if (r == 'CLOUD_OK') return null;
    return r == null ? 'Лампа не ответила. Нужна новая прошивка с поддержкой Google Home' : 'Лампа не приняла настройки';
  }

  Future<void> disableCloud() async => _transport?.request(Cmd.cloudOff, expect: 'CLOUD');

  // ---------------------------------------------------------------- пароль

  /// Задать или сменить пароль. Если [password] пустой - снять пароль.
  Future<String?> changePassword(String password) async {
    final t = _transport;
    if (t == null) return 'Нет связи с лампой';
    if (password.isEmpty) {
      final r = await t.request('PWD_CLEAR', expect: 'PWD');
      if (r != 'PWD_OK') return r == null ? 'Лампа не ответила' : 'Лампа отказала: $r';
      (await _p).remove('key:$host');
      passwordSet = false;
      notifyListeners();
      return null;
    }
    final key = deriveKey(password);
    final r = await t.request('PWD_SET $key', expect: 'PWD');
    if (r != 'PWD_OK') {
      return r == null ? 'Лампа не ответила. Возможно, прошивка не поддерживает пароль' : 'Лампа отказала: $r';
    }
    (await _p).setString('key:$host', key);
    passwordSet = true;
    notifyListeners();
    return null;
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }
}

class _Throttle {
  Timer? timer;
  String? next;
  bool busy = false;
}
