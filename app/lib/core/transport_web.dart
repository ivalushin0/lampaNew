import 'transport.dart';

/// В браузере UDP недоступен: доступен только демо-режим.
LampTransport createUdpTransport(String host) => throw UnsupportedError('UDP недоступен в браузере');

bool get udpSupported => false;

Future<List<DiscoveredLamp>> discoverLamps({Duration wait = const Duration(milliseconds: 1800)}) async => [];
