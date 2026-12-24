import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/controllers/app_settings_controller.dart';
import 'package:openshelf/controllers/shared_prefs_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> open(Map<String, Object> saved) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    return container;
  }

  test('the app is orange until a colour is picked', () async {
    final container = await open({});
    expect(container.read(appSettingsProvider).seedColor, isSameColorAs(const Color(0xFFF57C00)));
  });

  test('a colour picked before the orange came stays', () async {
    // The last one was the default of the earlier versions.
    for (final picked in [0xFF1E88E5, 0xFF43A047, 0xFF6750A4]) {
      final container = await open({'app_seed_color': picked});
      expect(container.read(appSettingsProvider).seedColor, isSameColorAs(Color(picked)));
    }
  });
}
