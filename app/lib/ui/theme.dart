import 'package:flutter/material.dart';

import '../core/effect_info.dart';

/// Основной цвет темы подстраивается под выбранный эффект.
Color seedColorFor(EffectInfo e, int scale) {
  if (e.scaleIsColor) return HSVColor.fromAHSV(1, scale * 3.6 % 360, 0.75, 0.9).toColor();
  switch (e.id) {
    case 85:
      return const Color(0xFFE0A060);
    case 86:
      return const Color(0xFFFF9A3C);
    case 87:
      return const Color(0xFFE0507A);
    case 88:
      return const Color(0xFFB06CFF);
    case 0:
      return const Color(0xFFFFD9A8);
  }
  return switch (e.category) {
    EffectCategory.calm => const Color(0xFF9B8CFF),
    EffectCategory.smooth => const Color(0xFF7C4DFF),
    EffectCategory.fire => const Color(0xFFFF6D3A),
    EffectCategory.weather => const Color(0xFF3FA9F5),
    EffectCategory.motion => const Color(0xFFEC4FB0),
    EffectCategory.pulse => const Color(0xFF00C2A8),
    EffectCategory.color => const Color(0xFFFFB74D),
    EffectCategory.other => const Color(0xFF8E9AAF),
  };
}

/// Тема в духе Material 3 Expressive: крупные скругления, жирная типографика, толстые ползунки.
ThemeData buildTheme(Color seed, Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness, dynamicSchemeVariant: DynamicSchemeVariant.vibrant);
  final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: brightness, fontFamily: 'Manrope');
  final text = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: text.copyWith(
      displaySmall: text.displaySmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      headlineLarge: text.headlineLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      margin: EdgeInsets.zero,
    ),
    sliderTheme: SliderThemeData(
      // ignore: deprecated_member_use
      year2023: false,
      trackHeight: 16,
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.primaryContainer.withValues(alpha: 0.6),
      thumbColor: scheme.primary,
      showValueIndicator: ShowValueIndicator.onDrag,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 56),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(64, 56), shape: const StadiumBorder()),
    ),
    chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    navigationBarTheme: NavigationBarThemeData(
      height: 76,
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.secondaryContainer,
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest,
      // заливка без рамки: подпись остаётся внутри поля (с OutlineInputBorder она всплывала над ним)
      border: UnderlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()}),
  );
}
