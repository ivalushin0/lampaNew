import 'package:flutter/services.dart';

/// Подключение телефона к точке доступа лампы (нативный код в MainActivity.kt).
class LampWifi {
  static const _ch = MethodChannel('lamp/wifi');
  static const apName = 'LedLamp 1';
  static const apPassword = '31415926';
  static const apHost = '192.168.4.1';

  /// connected - телефон подключён к сети лампы; manual - нужно подключиться в настройках Android (до Android 10);
  /// bound - уже подключены, соединения привязаны к Wi-Fi; unavailable - сеть лампы не найдена; unsupported - не Android.
  static Future<String> connect({String ssid = apName, String password = apPassword}) async {
    try {
      return await _ch.invokeMethod<String>('connect', {'ssid': ssid, 'password': password}) ?? 'unavailable';
    } on MissingPluginException {
      return 'unsupported';
    } on PlatformException {
      return 'unavailable';
    }
  }

  /// Привязать соединения приложения к текущей сети Wi-Fi (телефон подключён к лампе вручную).
  static Future<bool> bindCurrentWifi() async {
    try {
      return await _ch.invokeMethod<bool>('bindCurrentWifi') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Вернуть телефон в обычную сеть.
  static Future<void> release() async {
    try {
      await _ch.invokeMethod<bool>('release');
    } on MissingPluginException {
      // не Android
    }
  }
}
