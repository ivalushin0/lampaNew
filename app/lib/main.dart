import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/lamp_client.dart';
import 'ui/home_shell.dart';
import 'ui/lamp_scope.dart';
import 'ui/onboarding_screen.dart';
import 'ui/password_screen.dart';
import 'ui/wifi_setup_screen.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final client = LampClient();
  runApp(LampApp(client: client));
}

class LampApp extends StatefulWidget {
  const LampApp({super.key, required this.client, this.autoConnect = true});

  final LampClient client;
  final bool autoConnect;

  @override
  State<LampApp> createState() => _LampAppState();
}

class _LampAppState extends State<LampApp> {
  /// Цвет темы меняется только при смене эффекта или масштаба, а не на каждый ответ лампы (раз в 2 с)
  /// и не на каждое движение ползунка - иначе всё приложение перестраивалось бы постоянно.
  late final ValueNotifier<Color> _seed = ValueNotifier(_currentSeed());
  final Map<(int, Brightness), ThemeData> _themes = {};

  Color _currentSeed() => seedColorFor(widget.client.effect, widget.client.state?.scale ?? 50);

  void _onClient() => _seed.value = _currentSeed();

  ThemeData _theme(Color seed, Brightness b) {
    if (_themes.length > 64) _themes.clear(); // промежуточные цвета анимации не копим
    return _themes.putIfAbsent((seed.toARGB32(), b), () => buildTheme(seed, b));
  }

  @override
  void initState() {
    super.initState();
    widget.client.addListener(_onClient);
    if (widget.autoConnect) _restore();
  }

  @override
  void dispose() {
    widget.client.removeListener(_onClient);
    _seed.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final host = await widget.client.lastHost();
    if (host != null) await widget.client.connect(host);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.client;
    return LampScope(
      client: c,
      child: ValueListenableBuilder<Color>(
        valueListenable: _seed,
        builder: (context, seed, _) => TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: seed),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (context, color, home) => MaterialApp(
            title: 'Лампа',
            debugShowCheckedModeBanner: false,
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: _theme(color ?? seed, Brightness.light),
            darkTheme: _theme(color ?? seed, Brightness.dark),
            themeMode: ThemeMode.dark,
            home: home,
          ),
          // экран выбирается отдельно: смена состояния лампы не пересобирает MaterialApp и тему
          child: ListenableBuilder(
            listenable: c,
            builder: (context, _) => AnimatedSwitcher(
              duration: const Duration(milliseconds: 450),
              switchInCurve: Curves.easeOutBack,
              child: switch (c.status) {
                _ when c.wizard => const WifiSetupScreen(key: ValueKey('wizard')),
                LampStatus.disconnected => const OnboardingScreen(key: ValueKey('onboarding')),
                LampStatus.needPassword => const PasswordScreen(key: ValueKey('password')),
                _ when c.host == null => const OnboardingScreen(key: ValueKey('onboarding')),
                _ => const HomeShell(key: ValueKey('home')),
              },
            ),
          ),
        ),
      ),
    );
  }
}
