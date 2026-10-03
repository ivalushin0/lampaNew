import 'package:flutter/material.dart';

import '../core/lamp_client.dart';
import 'alarms_tab.dart';
import 'effects_tab.dart';
import 'lamp_scope.dart';
import 'lamp_tab.dart';
import 'settings_tab.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) LampScope.read(context).resume();
  }

  @override
  Widget build(BuildContext context) {
    final client = LampScope.of(context);
    final t = Theme.of(context);
    final pages = [const LampTab(), EffectsTab(onPicked: () => setState(() => _tab = 0)), const AlarmsTab(), const SettingsTab()];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 300),
              child: client.status == LampStatus.ready || client.status == LampStatus.connecting && client.state != null
                  ? const SizedBox(width: double.infinity)
                  : MaterialBanner(
                      backgroundColor: t.colorScheme.errorContainer,
                      leading: Icon(Icons.wifi_off_rounded, color: t.colorScheme.onErrorContainer),
                      content: Text(client.error ?? 'Подключение...', style: TextStyle(color: t.colorScheme.onErrorContainer)),
                      actions: [TextButton(onPressed: () => client.connect(client.host!), child: const Text('Повторить'))],
                    ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(a),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(key: ValueKey(_tab), child: pages[_tab]),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.light_outlined), selectedIcon: Icon(Icons.light_rounded), label: 'Лампа'),
          NavigationDestination(icon: Icon(Icons.auto_awesome_outlined), selectedIcon: Icon(Icons.auto_awesome_rounded), label: 'Эффекты'),
          NavigationDestination(icon: Icon(Icons.alarm_outlined), selectedIcon: Icon(Icons.alarm_rounded), label: 'Будильник'),
          NavigationDestination(icon: Icon(Icons.tune_outlined), selectedIcon: Icon(Icons.tune_rounded), label: 'Ещё'),
        ],
      ),
    );
  }
}
