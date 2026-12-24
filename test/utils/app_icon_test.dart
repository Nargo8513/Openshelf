import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/models/app_icon_config.dart';
import 'package:openshelf/theme/app_palette.dart';

void main() {
  test('every colour has its own icon on Android, in the same colour', () {
    const main = 'android/app/src/main';
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();
    final activity = File('$main/kotlin/org/ftena/openshelf/MainActivity.kt').readAsStringSync();
    final colors = File('$main/res/values/ic_launcher_colors.xml').readAsStringSync();

    for (final color in [AppPalette.defaultColor, ...AppPalette.colors]) {
      final name = AppIconConfig.getByColor(color)!.name;
      final hex = color.toARGB32().toRadixString(16).substring(2).toUpperCase();
      expect(manifest, contains('android:name=".$name"'));
      expect(activity, contains('"$name"'), reason: 'an alias left out would never be switched off');
      expect(colors, contains('<color name="ic_launcher_$name">#$hex</color>'));
      expect(File('$main/res/mipmap-anydpi-v26/ic_launcher_$name.xml').readAsStringSync(),
          contains('@color/ic_launcher_$name"'));
      expect(File('$main/res/mipmap-xxxhdpi/ic_launcher_$name.png').existsSync(), isTrue);
    }
    expect(AppIconConfig.variants.map((v) => v.name).toSet(), hasLength(AppPalette.colors.length + 1));
  });

  test('a colour that left the list has no icon to apply', () {
    expect(AppIconConfig.getByColor(const Color(0xFF6750A4)), isNull);
  });
}
