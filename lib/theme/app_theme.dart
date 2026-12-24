import 'package:flutter/material.dart';

/// Centralized theme configuration for the application.
///
/// The look is the one of the family's calendar app: a plain background,
/// Roboto only, no frames, and the chosen colour kept for the main action, the
/// selection and the section titles. Screens should not set their own fonts,
/// corners or button shapes, so that they all stay alike.
class AppTheme {
  /// Corners of covers and small pictures.
  static const double coverRadius = 8;

  /// Named, because a phone may have another font of its own.
  static const _font = 'Roboto';

  static ThemeData light(Color seedColor) => _build(
        seedColor,
        brightness: Brightness.light,
        background: Colors.white,
        text: const Color(0xFF2C2C2C),
      );

  static ThemeData dark(Color seedColor) => _build(
        seedColor,
        brightness: Brightness.dark,
        background: const Color(0xFF1A1B20),
        text: const Color(0xFFF2F2F4),
      );

  static double contrast(Color a, Color b) {
    final (x, y) = (a.computeLuminance() + 0.05, b.computeLuminance() + 0.05);
    return x > y ? x / y : y / x;
  }

  /// [color], made darker or lighter until it can be told from [background].
  static Color readable(Color color, Color background, double ratio) {
    var hsl = HSLColor.fromColor(color);
    final step = background.computeLuminance() > 0.4 ? -0.01 : 0.01;
    while (contrast(hsl.toColor(), background) < ratio) {
      final next = (hsl.lightness + step).clamp(0.0, 1.0);
      if (next == hsl.lightness) break;
      hsl = hsl.withLightness(next);
    }
    return hsl.toColor();
  }

  static ThemeData _build(Color seed,
      {required Brightness brightness, required Color background, required Color text}) {
    Color over(Color color, double alpha) => Color.alphaBlend(color.withValues(alpha: alpha), background);

    // The chosen colour itself, not the muted shade Material makes of it. White
    // is written on it, and it has to stand out from the page.
    final accent = readable(readable(seed, Colors.white, 2.6), background, 2.6);
    final onAccent = contrast(accent, Colors.white) >= 2.6 ? Colors.white : const Color(0xFF1A1B20);
    final tint = over(accent, 0.18);
    // Small coloured text: the accent alone would be too pale to read.
    final accentText = readable(accent, background, 4.5);
    final quiet = over(text, 0.7);
    final grey = over(text, 0.25);

    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness).copyWith(
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: tint,
      onPrimaryContainer: accentText,
      secondary: accentText,
      onSecondary: background,
      // The grey of the second button.
      secondaryContainer: grey,
      onSecondaryContainer: text,
      surface: background,
      onSurface: text,
      onSurfaceVariant: quiet,
      surfaceContainerLowest: background,
      surfaceContainerLow: over(text, 0.04),
      surfaceContainer: over(text, 0.05),
      surfaceContainerHigh: over(text, 0.06),
      surfaceContainerHighest: over(text, 0.10),
      outline: over(text, 0.6),
      outlineVariant: over(text, 0.16),
      surfaceTint: Colors.transparent,
    );

    const medium = FontWeight.w500;
    // Lines sit a little apart by default in Material, the calendar's do not.
    const texts = TextTheme(
      headlineLarge: TextStyle(fontWeight: medium),
      headlineMedium: TextStyle(fontWeight: medium),
      headlineSmall: TextStyle(fontWeight: medium),
      titleLarge: TextStyle(fontSize: 22, fontWeight: medium),
      titleMedium: TextStyle(fontSize: 16, fontWeight: medium, letterSpacing: 0),
      titleSmall: TextStyle(fontSize: 14, fontWeight: medium, letterSpacing: 0),
      bodyLarge: TextStyle(letterSpacing: 0),
      bodyMedium: TextStyle(letterSpacing: 0),
      bodySmall: TextStyle(letterSpacing: 0),
      labelLarge: TextStyle(letterSpacing: 0),
      labelMedium: TextStyle(letterSpacing: 0),
      labelSmall: TextStyle(letterSpacing: 0),
    );

    const pill = StadiumBorder();
    const buttonText = TextStyle(fontFamily: _font, fontSize: 15, fontWeight: medium, letterSpacing: 0);
    const buttonSize = Size(64, 48);
    final field = BorderRadius.circular(12);
    UnderlineInputBorder line(BorderSide side) => UnderlineInputBorder(borderRadius: field, borderSide: side);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      textTheme: texts,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: _font, fontSize: 22, fontWeight: medium, color: text),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: background,
        elevation: 0,
        indicatorColor: tint,
        iconTheme: WidgetStateProperty.resolveWith(
            (states) => IconThemeData(color: states.contains(WidgetState.selected) ? accent : quiet)),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(fontFamily: _font, 
            fontSize: 12, fontWeight: medium, color: states.contains(WidgetState.selected) ? accentText : quiet)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: onAccent,
        elevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: buttonSize, shape: pill, textStyle: buttonText)),
      // The second button is grey, without an outline.
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              minimumSize: buttonSize,
              shape: pill,
              side: BorderSide.none,
              backgroundColor: grey,
              foregroundColor: text,
              disabledBackgroundColor: over(text, 0.08),
              textStyle: buttonText)),
      textButtonTheme:
          TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: accentText, shape: pill, textStyle: buttonText)),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          side: const WidgetStatePropertyAll(BorderSide.none),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: _font, fontSize: 14, fontWeight: medium, letterSpacing: 0)),
          backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected) ? accent : scheme.surfaceContainerHigh),
          foregroundColor:
              WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? onAccent : text),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: pill,
        side: BorderSide.none,
        showCheckmark: false,
        backgroundColor: scheme.surfaceContainerHigh,
        selectedColor: accent,
        deleteIconColor: quiet,
        iconTheme: IconThemeData(size: 18, color: quiet),
        labelStyle: TextStyle(fontFamily: _font, 
            fontSize: 14,
            fontWeight: medium,
            letterSpacing: 0,
            color: WidgetStateColor.resolveWith((states) => states.contains(WidgetState.selected) ? onAccent : text)),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: quiet,
        titleTextStyle: TextStyle(fontFamily: _font, fontSize: 16, fontWeight: medium, height: 1.35, color: text),
        subtitleTextStyle: TextStyle(fontFamily: _font, fontSize: 14, height: 1.35, color: quiet),
      ),
      expansionTileTheme: ExpansionTileThemeData(
          iconColor: quiet, collapsedIconColor: quiet, textColor: text, shape: const Border(), collapsedShape: const Border()),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: line(BorderSide.none),
        enabledBorder: line(BorderSide.none),
        disabledBorder: line(BorderSide.none),
        focusedBorder: line(BorderSide(color: accent, width: 2)),
        errorBorder: line(BorderSide(color: scheme.error)),
        focusedErrorBorder: line(BorderSide(color: scheme.error, width: 2)),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) => TextStyle(fontFamily: _font, 
            color: states.contains(WidgetState.error)
                ? scheme.error
                : states.contains(WidgetState.focused)
                    ? accentText
                    : quiet)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: background,
        modalBackgroundColor: background,
        elevation: 0,
        dragHandleColor: grey,
        dragHandleSize: const Size(36, 4),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: TextStyle(fontFamily: _font, fontSize: 22, fontWeight: medium, color: text),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: brightness == Brightness.light ? background : scheme.surfaceContainerHighest,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: DividerThemeData(color: scheme.surfaceContainerHighest),
      tabBarTheme: TabBarThemeData(labelColor: accentText, indicatorColor: accent, dividerColor: Colors.transparent),
      progressIndicatorTheme: ProgressIndicatorThemeData(
          color: accent, linearTrackColor: scheme.surfaceContainerHighest, circularTrackColor: Colors.transparent),
    );
  }
}
