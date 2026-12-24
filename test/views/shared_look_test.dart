import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/theme/app_palette.dart';
import 'package:openshelf/theme/app_theme.dart';

void main() {
  test('every colour of the palette can be read, in light and in dark', () {
    for (final seed in [AppPalette.defaultColor, ...AppPalette.colors]) {
      for (final theme in [AppTheme.light(seed), AppTheme.dark(seed)]) {
        final colors = theme.colorScheme;
        final reason = '$seed ${colors.brightness}';
        expect(AppTheme.contrast(colors.primary, colors.onPrimary), greaterThanOrEqualTo(2.6), reason: reason);
        expect(AppTheme.contrast(colors.primary, colors.surface), greaterThanOrEqualTo(2.6), reason: reason);
        expect(AppTheme.contrast(colors.onPrimaryContainer, colors.surface), greaterThanOrEqualTo(4.5), reason: reason);
        expect(AppTheme.contrast(colors.onSurfaceVariant, colors.surface), greaterThanOrEqualTo(4.5), reason: reason);
      }
    }
  });

  test('the orange of the calendar is kept as it is', () {
    const orange = Color(0xFFF57C00);
    expect(AppTheme.light(orange).colorScheme.primary, isSameColorAs(orange));
    expect(AppTheme.dark(orange).colorScheme.primary, isSameColorAs(orange));
    expect(AppTheme.light(orange).colorScheme.onPrimary, Colors.white);
  });
}
