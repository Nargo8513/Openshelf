import 'package:flutter/services.dart';

/// The "Scan" shortcut shown by a long press on the icon of the app.
class ScanShortcut {
  static const _channel = MethodChannel('org.ftena.openshelf/shortcut');

  /// Calls [onScan] if the shortcut opened the app, then each time it is used.
  static void listen(void Function() onScan) {
    Future<void> check() async {
      try {
        if (await _channel.invokeMethod<bool>('takeScan') ?? false) onScan();
      } on MissingPluginException {
        // Only Android has it.
      }
    }

    _channel.setMethodCallHandler((_) => check());
    check();
  }
}
