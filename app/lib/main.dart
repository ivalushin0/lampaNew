import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/lamp_client.dart';
import 'ui/connect_screen.dart';
import 'ui/home_shell.dart';
import 'ui/lamp_scope.dart';
import 'ui/password_screen.dart';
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
  @override
  void initState() {
    super.initState();
    if (widget.autoConnect) _restore();
  }

  Future<void> _restore() async {
    final host = await widget.client.lastHost();
    if (host != null) await widget.client.connect(host);
  }

  @override
  Widget build(BuildContext context) {
    return LampScope(
      client: widget.client,
      child: ListenableBuilder(
        listenable: widget.client,
        builder: (context, _) {
          final c = widget.client;
          final seed = seedColorFor(c.effect, c.state?.scale ?? 50);
          return TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: seed),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, color, _) => MaterialApp(
              title: 'Лампа',
              debugShowCheckedModeBanner: false,
              locale: const Locale('ru'),
              supportedLocales: const [Locale('ru')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              theme: buildTheme(color ?? seed, Brightness.light),
              darkTheme: buildTheme(color ?? seed, Brightness.dark),
              themeMode: ThemeMode.dark,
              home: AnimatedSwitcher(
                duration: const Duration(milliseconds: 450),
                switchInCurve: Curves.easeOutBack,
                child: switch (c.status) {
                  LampStatus.disconnected => const ConnectScreen(key: ValueKey('connect')),
                  LampStatus.needPassword => const PasswordScreen(key: ValueKey('password')),
                  _ when c.host == null => const ConnectScreen(key: ValueKey('connect')),
                  _ => const HomeShell(key: ValueKey('home')),
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
