import 'package:flutter/widgets.dart';

import '../core/lamp_client.dart';

/// Доступ к LampClient из любого виджета: LampScope.of(context).
class LampScope extends InheritedNotifier<LampClient> {
  const LampScope({super.key, required LampClient client, required super.child}) : super(notifier: client);

  static LampClient of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<LampScope>()!.notifier!;

  static LampClient read(BuildContext context) => context.getInheritedWidgetOfExactType<LampScope>()!.notifier!;
}
