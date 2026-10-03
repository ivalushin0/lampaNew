import 'package:flutter/material.dart';

import 'lamp_scope.dart';

/// Экран входа, если на лампе задан пароль.
class PasswordScreen extends StatefulWidget {
  const PasswordScreen({super.key});

  @override
  State<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<PasswordScreen> {
  final _pw = TextEditingController();
  bool _busy = false;
  bool _hidden = true;

  Future<void> _submit() async {
    setState(() => _busy = true);
    await LampScope.read(context).unlock(_pw.text);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final client = LampScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 32),
            Center(
              child: Container(
                width: 112,
                height: 112,
                decoration: ShapeDecoration(
                  color: t.colorScheme.primaryContainer,
                  shape: const StarBorder(points: 8, innerRadiusRatio: 0.82, pointRounding: 0.6, valleyRounding: 0.4),
                ),
                child: Icon(Icons.lock_rounded, size: 48, color: t.colorScheme.onPrimaryContainer),
              ),
            ),
            const SizedBox(height: 24),
            Text('Лампа защищена паролем', style: t.textTheme.headlineMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'Адрес: ${client.host}',
              style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 28),
            TextField(
              controller: _pw,
              obscureText: _hidden,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Пароль',
                prefixIcon: const Icon(Icons.key_rounded),
                errorText: client.error,
                suffixIcon: IconButton(
                  icon: Icon(_hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                  onPressed: () => setState(() => _hidden = !_hidden),
                ),
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _busy ? null : _submit, child: _busy ? const CircularProgressIndicator() : const Text('Войти')),
            const SizedBox(height: 12),
            TextButton(onPressed: () => client.forget(), child: const Text('Другая лампа')),
            const SizedBox(height: 24),
            Card(
              color: t.colorScheme.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.help_rounded, color: t.colorScheme.onTertiaryContainer),
                        const SizedBox(width: 8),
                        Text('Забыли пароль?', style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.onTertiaryContainer)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Три раза коротко нажмите кнопку на лампе, на третьем нажатии держите её 5 секунд. '
                      'Лампа мигнёт белым три раза - пароль снят.',
                      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onTertiaryContainer),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
