/// Команды лампы (текст по UDP, порт 8888). См. firmware/gunner47_v2.87in1/parsing.ino.
const int lampPort = 8888;

class LampState {
  const LampState({
    required this.effect,
    required this.brightness,
    required this.speed,
    required this.scale,
    required this.on,
    required this.espMode,
    required this.timerRunning,
    required this.buttonEnabled,
    required this.time,
  });

  final int effect;
  final int brightness;
  final int speed;
  final int scale;
  final bool on;
  final int espMode; // 0 - точка доступа, 1 - клиент Wi-Fi
  final bool timerRunning;
  final bool buttonEnabled;
  final String time;

  LampState copyWith({int? effect, int? brightness, int? speed, int? scale, bool? on, bool? timerRunning}) => LampState(
    effect: effect ?? this.effect,
    brightness: brightness ?? this.brightness,
    speed: speed ?? this.speed,
    scale: scale ?? this.scale,
    on: on ?? this.on,
    espMode: espMode,
    timerRunning: timerRunning ?? this.timerRunning,
    buttonEnabled: buttonEnabled,
    time: time,
  );

  /// `CURR <эффект> <яркость> <скорость> <масштаб> <вкл> <espMode> <ntp> <таймер> <кнопка> <время>`
  static LampState? parse(String reply) {
    final p = reply.trim().split(RegExp(r'\s+'));
    if (p.length < 10 || p[0] != 'CURR') return null;
    final n = [for (var i = 1; i <= 9; i++) int.tryParse(p[i])];
    if (n.contains(null)) return null;
    return LampState(
      effect: n[0]!,
      brightness: n[1]!,
      speed: n[2]!,
      scale: n[3]!,
      on: n[4]! != 0,
      espMode: n[5]!,
      timerRunning: n[7]! != 0,
      buttonEnabled: n[8]! != 0,
      time: p.length > 10 ? p[10] : '',
    );
  }
}

/// Будильники: 7 дней (пн-вс), время в минутах от начала суток, длительность рассвета.
class AlarmsState {
  const AlarmsState(this.enabled, this.minutes, this.dawnIndex);
  final List<bool> enabled;
  final List<int> minutes;
  final int dawnIndex; // 1..9, индекс в [5, 10, 15, 20, 25, 30, 40, 50, 60] минут

  static const dawnMinutes = [5, 10, 15, 20, 25, 30, 40, 50, 60];

  int get dawnDuration => dawnMinutes[(dawnIndex - 1).clamp(0, dawnMinutes.length - 1)];

  /// `ALMS <7 флагов> <7 времён> <рассвет>`
  static AlarmsState? parse(String reply) {
    final p = reply.trim().split(RegExp(r'\s+'));
    if (p.length < 16 || p[0] != 'ALMS') return null;
    final n = [for (var i = 1; i < 16; i++) int.tryParse(p[i])];
    if (n.contains(null)) return null;
    return AlarmsState([for (var i = 0; i < 7; i++) n[i] != 0], [for (var i = 7; i < 14; i++) n[i]!], n[14]!);
  }
}

/// Таймер сна: "TMR <идёт> <вариант> <осталось секунд>"
class TimerState {
  const TimerState(this.running, this.option, this.secondsLeft);
  final bool running;
  final int option;
  final int secondsLeft;

  static TimerState? parse(String reply) {
    final p = reply.trim().split(RegExp(r'\s+'));
    if (p.length < 4 || p[0] != 'TMR') return null;
    final n = [for (var i = 1; i <= 3; i++) int.tryParse(p[i])];
    if (n.contains(null)) return null;
    return TimerState(n[0]! != 0, n[1]!, n[2]!);
  }
}

/// Режим "Цикл": "FAV <вкл> <интервал> <разброс> <сохранять> <флаги по числу эффектов>"
class CycleState {
  const CycleState(this.running, this.interval, this.dispersion, this.keepRunning, this.included);
  final bool running;
  final int interval;
  final int dispersion;
  final bool keepRunning;
  final List<bool> included;

  static CycleState? parse(String reply) {
    final p = reply.trim().split(RegExp(r'\s+'));
    if (p.length < 6 || p[0] != 'FAV') return null;
    final head = [for (var i = 1; i <= 4; i++) int.tryParse(p[i])];
    if (head.contains(null)) return null;
    return CycleState(head[0]! != 0, head[1]!, head[2]!, head[3]! != 0, [for (var i = 5; i < p.length; i++) p[i] == '1']);
  }

  String command() => 'FAV_SET ${running ? 1 : 0} $interval $dispersion ${keepRunning ? 1 : 0} ${included.map((e) => e ? 1 : 0).join(' ')}';
}

/// Облако для Google Home: `CLOUD <настроено> <код ответа облака> <адрес>`
class CloudState {
  const CloudState(this.configured, this.lastCode, this.url);
  final bool configured;
  final int lastCode;
  final String url;

  static CloudState? parse(String reply) {
    final p = reply.trim().split(RegExp(r'\s+'));
    if (p.length < 3 || p[0] != 'CLOUD') return null;
    return CloudState(p[1] == '1', int.tryParse(p[2]) ?? 0, p.length > 3 ? p[3] : '');
  }
}

/// Сеть Wi-Fi, которую видит лампа.
class WifiNet {
  const WifiNet(this.ssid, this.rssi, this.secured);
  final String ssid;
  final int rssi;
  final bool secured;

  /// `WIFI_ITEM <n> <rssi> <0/1> <имя сети>`
  static WifiNet? parse(String reply) {
    final m = RegExp(r'^WIFI_ITEM (\d+) (-?\d+) ([01]) (.+)$').firstMatch(reply);
    if (m == null) return null;
    return WifiNet(m.group(4)!, int.parse(m.group(2)!), m.group(3) == '1');
  }

  /// Уровень сигнала 0..3 для значка.
  int get bars => rssi >= -55 ? 3 : (rssi >= -67 ? 2 : (rssi >= -78 ? 1 : 0));
}

/// Состояние подключения лампы к Wi-Fi: `WIFI_STATUS <espMode> <настройка> <этап> <ip> <сеть>`
class WifiStatus {
  const WifiStatus(this.espMode, this.setupMode, this.stage, this.ip, this.ssid);
  final int espMode;
  final bool setupMode;

  /// 0 - сеть не задана, 1 - подключение, 2 - подключено, 3 - неверный пароль, 4 - сеть не найдена
  final int stage;
  final String ip;
  final String ssid;

  static WifiStatus? parse(String reply) {
    final m = RegExp(r'^WIFI_STATUS (\d+) ([01]) (\d+) (\S+) ?(.*)$').firstMatch(reply.trim());
    if (m == null) return null;
    return WifiStatus(int.parse(m.group(1)!), m.group(2) == '1', int.parse(m.group(3)!), m.group(4)!, m.group(5) ?? '');
  }
}

/// Построители команд
class Cmd {
  static const get = 'GET';
  static const powerOn = 'P_ON';
  static const powerOff = 'P_OFF';
  static String effect(int id) => 'EFF$id';
  static String brightness(int v) => 'BRI$v';
  static String speed(int v) => 'SPD$v';
  static String scale(int v) => 'SCA$v';
  static const alarmsGet = 'ALM_GET';
  static String alarmTime(int day, int minutes) => 'ALM_SET${day + 1} $minutes'; // day: 0..6
  static String alarmOn(int day, bool on) => 'ALM_SET${day + 1} ${on ? 'ON' : 'OFF'}';
  static String dawn(int index) => 'DAWN$index';
  static const timerGet = 'TMR_GET';
  static String timerSet(bool running, int seconds) => 'TMR_SET ${running ? 1 : 0} 0 $seconds';
  static const cycleGet = 'FAV_GET';

  /// Поворот картинки вокруг цилиндра на [columns] столбцов матрицы. Ответ: "ROT <столбцы> <всего столбцов>".
  static String rotation(int columns) => 'ROT $columns';
  static const rotationGet = 'ROT';

  /// Ручная установка времени: день недели 1 (пн) .. 7 (вс). Работает, если в прошивке включён USE_MANUAL_TIME_SETTING.
  static String setTime(DateTime t) => 'TXT-time=${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} ${t.weekday}';
  static String networkMode(int mode) => 'TXT-esp_mode=$mode';
  static const resetWifi = 'TXT-reset=wifi';
  static const resetEffects = 'TXT-reset=effects';
  static String cloudSet(String url, String token) => 'CLOUD_SET $url $token';
  static const cloudOff = 'CLOUD_OFF';
  static const cloudGet = 'CLOUD_GET';
  static const wifiScan = 'WIFI_SCAN';
  static String wifiItem(int i) => 'WIFI_ITEM $i';
  static String wifiSet(String ssid, String password) => 'WIFI_SET $ssid\t$password';
  static const wifiStatus = 'WIFI_STATUS';
  static const factoryReset = 'FACTORY_RESET';
  static String runningText(String text) => 'TXT-$text';
  static String randomInCycle(bool on) => 'TXT-random=${on ? 'on' : 'off'}';
  static const randomSettings = 'RND_1';
  static const defaultSettings = 'RND_0';
}
