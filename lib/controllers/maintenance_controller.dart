import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/backup_keeper.dart';
import '../services/data_migration_service.dart';
import '../services/family_library.dart';
import '../services/family_trash.dart';
import '../services/reminder_service.dart';
import '../services/series_check_service.dart';
import '../services/series_watch_service.dart';
import 'app_settings_controller.dart';
import 'database_provider.dart';
import 'family_library_controller.dart';
import 'family_sync_controller.dart';
import 'shared_prefs_provider.dart';

Future<BackupKeeper> openBackupKeeper(Ref ref) async => BackupKeeper(
    DataMigrationService(ref.read(databaseProvider)),
    Directory(p.join((await getApplicationSupportDirectory()).path, 'sauvegardes')));

final backupKeeperProvider = FutureProvider<BackupKeeper>(openBackupKeeper);

/// Whether the phone reminds of the books to give back.
class RemindersController extends Notifier<bool> {
  static const _key = 'family_reminders';

  @override
  bool build() => ref.watch(sharedPrefsProvider).getBool(_key) ?? true;

  void set(bool value) {
    state = value;
    ref.read(sharedPrefsProvider).setBool(_key, value);
  }
}

final remindersProvider = NotifierProvider<RemindersController, bool>(RemindersController.new);

/// Small jobs nobody has to think about: old trash, empty series, weekly
/// copies and reminders. Started once, a little after the app opens.
final maintenanceProvider = Provider<void>((ref) {
  Timer? start, soon;
  StreamSubscription<Set<TableUpdate>>? changes;
  var ready = false;

  Future<void> step(String name, Future<void> Function() work) async {
    try {
      await work();
    } catch (e) {
      debugPrint('Maintenance, $name: $e');
    }
  }

  var copying = false;
  DateTime? asked;
  Future<void> shareCopy() async {
    final config = ref.read(familySyncProvider).config;
    if (!ready || copying || config == null) return;
    // Every sync comes here: the folder is only read twice a day for this.
    if (asked case final last? when DateTime.now().difference(last) < const Duration(hours: 12)) return;
    final store = config.openStore();
    if (store == null) return;
    copying = true;
    await step('shared copy', () async {
      final keeper = await ref.read(backupKeeperProvider.future);
      await keeper.directory.create(recursive: true);
      await keeper.keepShared(store, config.name);
      asked = DateTime.now();
    });
    store.close();
    copying = false;
  }

  Future<void> remind() => step('reminders', () async {
        if (!ready) return;
        final on = ref.read(remindersProvider);
        final items = on ? (await ref.read(familyLibraryProvider).load()).items : const <FamilyItem>[];
        final locale = ref.read(appSettingsProvider).locale ?? PlatformDispatcher.instance.locale;
        await ReminderService.schedule(LoanReminder.of(items, DateTime.now()), french: locale.languageCode == 'fr');
      });

  Future<void> begin() async {
    ready = true;
    final db = ref.read(databaseProvider);
    await step('publishers', () => ref.read(familyLibraryProvider).adoptImprints());
    await step('surprises', () => ref.read(familyLibraryProvider).liftSurprises());
    await step('empty series', () => db.tagDao.pruneEmptyGroups());
    await step('paused', () => ref.read(familyLibraryProvider).dropPaused());
    await step('trash', () => FamilyTrash.empty(db, before: DateTime.now().subtract(FamilyTrash.keep)));
    await step('copy', () async {
      await (await ref.read(backupKeeperProvider.future)).keepHere();
    });
    if (!ref.mounted) return;
    await remind();
    if (ref.mounted) await shareCopy();
    if (!ref.mounted) return;
    unawaited(step('series', () async {
      // The other phone may just have done it: its answer comes with the sync.
      for (var i = 0; i < 60 && ref.mounted && ref.read(familySyncProvider).running; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!ref.mounted) return;
      await SeriesWatchService(ref.read(familyLibraryProvider), SeriesCheckService()).run(active: () => ref.mounted);
    }));
    if (!ref.mounted) return;
    changes = db.tableUpdates(TableUpdateQuery.onAllTables([db.books, db.ownershipLog])).listen((_) {
      soon?.cancel();
      soon = Timer(const Duration(seconds: 3), () => unawaited(remind()));
    });
  }

  ref.listen(remindersProvider, (_, _) => unawaited(remind()));
  // At most one copy a week: this only asks whether it is time.
  ref.listen(familySyncProvider.select((s) => s.lastSuccess), (_, _) => unawaited(shareCopy()));
  start = Timer(const Duration(seconds: 8), () => unawaited(begin()));
  ref.onDispose(() {
    start?.cancel();
    soon?.cancel();
    changes?.cancel();
  });
});
