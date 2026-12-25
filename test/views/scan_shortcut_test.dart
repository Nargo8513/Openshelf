import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/controllers/database_provider.dart';
import 'package:openshelf/controllers/shared_prefs_provider.dart';
import 'package:openshelf/l10n/app_localizations.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/theme/app_theme.dart';
import 'package:openshelf/views/barcode_scanner/barcode_scanner_view.dart';
import 'package:openshelf/views/library/library_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel('org.ftena.openshelf/shortcut');
  late AppDatabase db;
  late bool requested;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> open(WidgetTester tester) async {
    db = AppDatabase(NativeDatabase.memory());
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      final asked = requested;
      requested = false;
      return asked;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: AppTheme.light(const Color(0xFFF57C00)),
        locale: const Locale('fr'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('fr')],
        home: const LibraryView(),
      ),
    ));
    await settle(tester);
  }

  /// What Android does when the shortcut is used while the app is open.
  Future<void> useShortcut(WidgetTester tester) async {
    requested = true;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name, channel.codec.encodeMethodCall(const MethodCall('requested')), (_) {});
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  }

  final scanner = find.byType(BarcodeScannerView, skipOffstage: false);

  testWidgets('the shortcut opens the app on the scan', (tester) async {
    requested = true;
    await open(tester);
    expect(scanner, findsOneWidget);
    await close(tester);
  });

  testWidgets('the icon alone opens the library, and the shortcut then scans', (tester) async {
    requested = false;
    await open(tester);
    expect(scanner, findsNothing);
    await useShortcut(tester);
    expect(scanner, findsOneWidget);
    // Used again on the scan itself, it does not pile up a second one.
    await useShortcut(tester);
    expect(scanner, findsOneWidget);
    await close(tester);
  });

  test('every icon of the app has the shortcut', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final icons = 'android.intent.category.LAUNCHER'.allMatches(manifest).length;
    expect(icons, greaterThan(1));
    expect('android:name="android.app.shortcuts"'.allMatches(manifest).length, icons);
    // The shortcut names the app by its identifier, which cannot be a variable there.
    final id = RegExp('applicationId = "(.+)"')
        .firstMatch(File('android/app/build.gradle.kts').readAsStringSync())!
        .group(1);
    expect(File('android/app/src/main/res/xml/shortcuts.xml').readAsStringSync(),
        contains('android:targetPackage="$id"'));
  });
}
