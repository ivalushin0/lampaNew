import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lamp_app/core/lamp_client.dart';
import 'package:lamp_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('демо: главный экран, эффекты, будильник, инструкция', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(420, 900));
    final client = LampClient();
    await tester.pumpWidget(LampApp(client: client, autoConnect: false));
    expect(find.text('Подключите лампу'), findsOneWidget);

    await tester.tap(find.text('Демо без лампы'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Закат'), findsOneWidget);
    expect(find.text('Яркость'), findsOneWidget);

    await tester.tap(find.text('Эффекты'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Белый свет'), findsOneWidget);
    await tester.enterText(find.byType(SearchBar), 'свеч');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Свеча'), findsOneWidget);
    expect(find.text('Белый свет'), findsNothing);

    await tester.tap(find.text('Будильник').last);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Понедельник'), findsOneWidget);

    await tester.tap(find.text('Ещё'));
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Кнопка лампы'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Кнопка лампы'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Сброс забытого пароля'), findsOneWidget);

    client.disconnect();
    await tester.pumpWidget(const SizedBox());
  });
}
