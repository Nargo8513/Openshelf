import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'family_library.dart';

/// Hands the reminders to Android, which shows them even when the app is
/// closed. Nothing leaves the phone.
class ReminderService {
  static const _channel = MethodChannel('org.ftena.openshelf/reminders');
  static String? _last;

  static String _day(DateTime day, {required bool french}) {
    const fr = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
    const en = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    return (french ? fr : en)[day.weekday - 1];
  }

  static String title(LoanReminder r, {required bool french}) {
    final today = r.at.year == r.due.year && r.at.month == r.due.month && r.at.day == r.due.day;
    final when = today ? (french ? 'aujourd\'hui' : 'today') : _day(r.due, french: french);
    if (french) return r.count == 1 ? '1 livre ou jeu à rendre $when' : '${r.count} livres ou jeux à rendre $when';
    return r.count == 1 ? '1 item to return $when' : '${r.count} items to return $when';
  }

  /// Replaces every reminder.
  static Future<void> schedule(List<LoanReminder> reminders, {required bool french}) async {
    if (!Platform.isAndroid) return;
    final list = [
      for (final r in reminders.take(50))
        {
          'at': r.at.millisecondsSinceEpoch,
          'title': title(r, french: french),
          'text': r.person,
        },
    ];
    // Called after each change of the library: most of them change nothing.
    if ('$list' == _last) return;
    await _channel.invokeMethod<void>('set', {
      'reminders': list,
      'channelName': french ? 'Livres à rendre' : 'Books to return',
    });
    _last = '$list';
  }

  /// Android asks once; a refusal is respected.
  static Future<bool> askPermission() async {
    if (!Platform.isAndroid) return false;
    return (await Permission.notification.request()).isGranted;
  }
}
