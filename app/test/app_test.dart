import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lamp_app/core/lamp_client.dart';
import 'package:lamp_app/core/scale_labels.dart';
import 'package:lamp_app/core/effect_catalog.dart';
import 'package:lamp_app/main.dart';
import 'package:lamp_app/preview/effect_preview.dart';
import 'package:lamp_app/ui/lamp_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('демо: главный экран, эффекты, будильник, инструкция', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(420, 900));
    final client = LampClient();
    await tester.pumpWidget(LampApp(client: client, autoConnect: false));
    expect(find.text('Привет! Подключим лампу'), findsOneWidget);

    await tester.tap(find.text('Посмотреть без лампы'));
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
    await tester.dragUntilVisible(find.text('Кнопка лампы'), find.byType(ListView).last, const Offset(0, -300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Кнопка лампы'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Включить или выключить'), findsOneWidget);
    await tester.dragUntilVisible(find.text('Полный сброс'), find.byType(ListView).last, const Offset(0, -300));
    expect(find.text('Сбросить пароль'), findsOneWidget);

    client.disconnect();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('мастер Wi-Fi: выбор сети, пароль, подключение', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(420, 900));
    final client = LampClient();
    await tester.pumpWidget(LampApp(client: client, autoConnect: false));
    await tester.runAsync(() => client.connect(LampClient.demoHost));
    client.startWizard(fromStep: 2);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Выберите домашний Wi-Fi'), findsOneWidget);
    expect(find.text('Домашний Wi-Fi'), findsOneWidget); // две точки доступа одной сети - одна строка
    expect(find.text('Кафе у дома'), findsOneWidget);

    await tester.tap(find.text('Домашний Wi-Fi'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField), 'secret123');
    await tester.testTextInput.receiveAction(TextInputAction.done); // «Готово» на клавиатуре отправляет пароль
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300)); // панель уезжает вниз
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    }
    expect(find.text('Лампа подключается'), findsOneWidget);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2500))); // демо-лампа подключается за 2 с
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 800));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    expect(find.text('Готово!'), findsOneWidget);
    expect(find.textContaining('192.168.1.77'), findsOneWidget);

    client.disconnect();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('горизонтально: лампа слева, управление справа', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(915, 412));
    final client = LampClient();
    await tester.pumpWidget(LampApp(client: client, autoConnect: false));
    await tester.runAsync(() => client.connect(LampClient.demoHost));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100)); // переход с приветствия на главный экран
    }
    final lamp = tester.getCenter(find.descendant(of: find.byType(LampTab), matching: find.byType(EffectPreview)));
    final slider = tester.getCenter(find.text('Яркость'));
    expect(lamp.dx, lessThan(915 / 2));
    expect(slider.dx, greaterThan(lamp.dx));
    expect(tester.takeException(), isNull); // ничего не вылезло за край
    client.disconnect();
  });

  testWidgets('кнопки не прыгают при смене эффекта', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(420, 900));
    final client = LampClient();
    await tester.pumpWidget(LampApp(client: client, autoConnect: false));
    await tester.runAsync(() => client.connect(LampClient.demoHost));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // эффекты с длинной подсказкой, без подсказки, без третьей настройки и с цветом
    final kinds = <int>{};
    final picked = <int>[];
    for (final e in effectCatalog.where((e) => !e.isUtility)) {
      final l = scaleLabelFor(e.id);
      final kind = l.unused ? 0 : e.scaleIsColor ? 1 : l.hint == null ? 2 : 3;
      if (kinds.add(kind)) picked.add(e.id);
    }
    expect(picked.length, 4);
    double? y;
    for (final id in picked) {
      await tester.runAsync(() => client.selectEffect(id));
      await tester.pump(const Duration(milliseconds: 400));
      final now = tester.getCenter(find.text('Случайно')).dy;
      y ??= now;
      expect(now, closeTo(y, 0.5), reason: 'эффект $id');
    }
    client.disconnect();
  });

  testWidgets('фильтр каталога сохраняется при переходе между вкладками', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(420, 900));
    final client = LampClient();
    await tester.pumpWidget(LampApp(client: client, autoConnect: false));
    await tester.runAsync(() => client.connect(LampClient.demoHost));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('Эффекты'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Спокойные'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Лампа').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Эффекты'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Спокойные')).selected, isTrue);
    client.disconnect();
  });
}
