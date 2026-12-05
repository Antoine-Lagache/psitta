import 'package:flutter/material.dart';
import 'package:psitta/domain/srs/grade.dart';

enum AppThemeVariant { light, dark, psitta }

/// Pale grade colours, tuned for each theme while keeping one hue per grade.
@immutable
final class GradeColors extends ThemeExtension<GradeColors> {
  final Map<Grade, (Color background, Color foreground)> colors;

  const GradeColors(this.colors);

  static const light = GradeColors({
    Grade.again: (Color(0xFFF7DAD7), Color(0xFF8C1D18)),
    Grade.hard: (Color(0xFFF8EAC7), Color(0xFF6B4E00)),
    Grade.good: (Color(0xFFD9EDDA), Color(0xFF1F5E27)),
    Grade.easy: (Color(0xFFD8E5F6), Color(0xFF194A86)),
  });

  static const dark = GradeColors({
    Grade.again: (Color(0xFF452624), Color(0xFFF2B8B4)),
    Grade.hard: (Color(0xFF433A21), Color(0xFFEFD58E)),
    Grade.good: (Color(0xFF243B27), Color(0xFFAFD8B3)),
    Grade.easy: (Color(0xFF233349), Color(0xFFADC8EC)),
  });

  static const psitta = GradeColors({
    Grade.again: (Color(0xFFF3DBD2), Color(0xFF8A2E1C)),
    Grade.hard: (Color(0xFFF2E6C6), Color(0xFF66500F)),
    Grade.good: (Color(0xFFDFE8D3), Color(0xFF3B5A2B)),
    Grade.easy: (Color(0xFFDAE3E9), Color(0xFF2D4A63)),
  });

  Color background(Grade grade) => colors[grade]!.$1;

  Color foreground(Grade grade) => colors[grade]!.$2;

  @override
  GradeColors copyWith({Map<Grade, (Color, Color)>? colors}) =>
      GradeColors(colors ?? this.colors);

  @override
  GradeColors lerp(GradeColors? other, double t) {
    if (other == null) return this;
    return GradeColors({
      for (final grade in Grade.values)
        grade: (
          Color.lerp(background(grade), other.background(grade), t)!,
          Color.lerp(foreground(grade), other.foreground(grade), t)!,
        ),
    });
  }
}

/// Builds one of the application colour themes.
ThemeData buildAppTheme({AppThemeVariant variant = AppThemeVariant.light}) {
  final brightness = variant == AppThemeVariant.dark ? Brightness.dark : Brightness.light;
  final seedColor = variant == AppThemeVariant.psitta
      ? const Color(0xFFAD422D)
      : Colors.black;
  final colorScheme = _buildColorScheme(seedColor, brightness);
  final background = switch (variant) {
    AppThemeVariant.light => const Color(0xFFF7F7F7),
    AppThemeVariant.dark => const Color(0xFF121212),
    AppThemeVariant.psitta => const Color(0xFFF6F5F0),
  };
  final cardColor = switch (variant) {
    AppThemeVariant.light => Colors.white,
    AppThemeVariant.dark => const Color(0xFF1E1E1E),
    AppThemeVariant.psitta => Colors.white,
  };
  final borderColor = switch (variant) {
    AppThemeVariant.light => const Color(0xFFD6D6D6),
    AppThemeVariant.dark => const Color(0xFF424242),
    AppThemeVariant.psitta => const Color(0xFFDEDFD5),
  };
  final filledButtonTheme = switch (variant) {
    AppThemeVariant.psitta => FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFF262820),
        foregroundColor: const Color(0xFFF6F5F0),
      ),
    ),
    AppThemeVariant.dark => FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFFC7C7C7),
        foregroundColor: const Color(0xFF171717),
        disabledBackgroundColor: const Color(0xFF343434),
        disabledForegroundColor: const Color(0xFF8A8A8A),
      ),
    ),
    AppThemeVariant.light => const FilledButtonThemeData(),
  };
  return ThemeData(
    colorScheme: colorScheme,
    scaffoldBackgroundColor: background,
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: colorScheme.onSurface,
      elevation: 0,
    ),
    cardTheme: CardThemeData(
      color: cardColor,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: borderColor),
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colorScheme.surfaceContainer,
    ),
    sliderTheme: variant == AppThemeVariant.dark
        ? const SliderThemeData(
            activeTrackColor: Color(0xFFBDBDBD),
            inactiveTrackColor: Color(0xFF484848),
            thumbColor: Color(0xFFC7C7C7),
            overlayColor: Color(0x29C7C7C7),
            valueIndicatorColor: Color(0xFFBDBDBD),
            valueIndicatorTextStyle: TextStyle(color: Color(0xFF171717)),
          )
        : null,
    filledButtonTheme: filledButtonTheme,
    extensions: [
      switch (variant) {
        AppThemeVariant.light => GradeColors.light,
        AppThemeVariant.dark => GradeColors.dark,
        AppThemeVariant.psitta => GradeColors.psitta,
      },
    ],
    useMaterial3: true,
  );
}

ColorScheme _buildColorScheme(Color seedColor, Brightness brightness) {
  return ColorScheme.fromSeed(
    seedColor: seedColor,
    brightness: brightness,
    dynamicSchemeVariant: seedColor == Colors.black
        ? DynamicSchemeVariant.monochrome
        : DynamicSchemeVariant.tonalSpot,
  ).copyWith(
    surfaceContainerHighest: brightness == Brightness.dark
        ? const Color(0xFF303030)
        : null,
    error: const Color(0xFF424242),
    onError: Colors.white,
    errorContainer: const Color(0xFFE0E0E0),
    onErrorContainer: Colors.black,
  );
}
