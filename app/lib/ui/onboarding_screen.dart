import 'package:flutter/material.dart';

import '../core/lamp_client.dart';
import '../preview/effect_preview.dart';
import 'connect_screen.dart';
import 'lamp_scope.dart';

/// Стартовый экран: с чего начать подключение.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final client = LampScope.of(context);

    Widget choice({required IconData icon, required String title, required String text, required VoidCallback onTap, bool primary = false}) => Card(
      color: primary ? t.colorScheme.primaryContainer : t.colorScheme.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: ShapeDecoration(
                  color: primary ? t.colorScheme.primary : t.colorScheme.secondaryContainer,
                  shape: const StarBorder(points: 7, innerRadiusRatio: 0.85, pointRounding: 0.6, valleyRounding: 0.4),
                ),
                child: Icon(icon, color: primary ? t.colorScheme.onPrimary : t.colorScheme.onSecondaryContainer, size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.textTheme.titleLarge?.copyWith(color: primary ? t.colorScheme.onPrimaryContainer : null)),
                    const SizedBox(height: 4),
                    Text(text, style: t.textTheme.bodyMedium?.copyWith(color: primary ? t.colorScheme.onPrimaryContainer : t.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            const Center(child: SizedBox(height: 240, child: EffectPreview(effect: 85, scale: 70, speed: 0.4))),
            const SizedBox(height: 16),
            Text('Привет! Подключим лампу', style: t.textTheme.headlineLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'Выберите, что сейчас с лампой',
              style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            if (client.error != null && client.status == LampStatus.offline) ...[
              const SizedBox(height: 16),
              Card(
                color: t.colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(client.error!, style: TextStyle(color: t.colorScheme.onErrorContainer)),
                ),
              ),
            ],
            const SizedBox(height: 24),
            choice(
              icon: Icons.add_rounded,
              title: 'Новая лампа',
              text: 'Или после полного сброса. Подключим её к вашему Wi-Fi по шагам',
              primary: true,
              onTap: () => client.startWizard(),
            ),
            const SizedBox(height: 12),
            choice(
              icon: Icons.wifi_rounded,
              title: 'Лампа уже в моём Wi-Fi',
              text: 'Найдём её в сети или введём адрес вручную',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen())),
            ),
            const SizedBox(height: 12),
            choice(
              icon: Icons.auto_awesome_rounded,
              title: 'Посмотреть без лампы',
              text: 'Демо-режим: все экраны и эффекты',
              onTap: () => client.connect(LampClient.demoHost),
            ),
          ],
        ),
      ),
    );
  }
}
