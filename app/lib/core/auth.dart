import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Ключ лампы: sha256("GyverLamp:" + пароль) в hex. Сам пароль в сеть не уходит.
String deriveKey(String password) => sha256.convert(utf8.encode('GyverLamp:$password')).toString();

/// Ответ на запрос AUTH_NONCE: sha256(nonceHex + keyHex), обе строки склеиваются как ASCII.
String authResponse(String nonceHex, String keyHex) => sha256.convert(utf8.encode(nonceHex + keyHex)).toString();
