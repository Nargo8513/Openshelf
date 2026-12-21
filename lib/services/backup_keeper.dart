import 'dart:io';

import 'package:path/path.dart' as p;

import 'data_migration_service.dart';
import 'family_sync_service.dart';
import 'webdav_client.dart';

/// One dated copy of the library, here or in the shared folder.
class StoredBackup {
  final String name;
  final DateTime day;

  /// Null when it is in the shared folder.
  final File? file;
  const StoredBackup(this.name, this.day, [this.file]);
}

/// Makes a dated copy of the library every week: a full one on the phone, and
/// one in the shared folder without what is private. Old copies go away.
class BackupKeeper {
  static const every = Duration(days: 7);
  static const keptHere = 4;
  static const keptShared = 8;
  static final _name = RegExp(r'^sauvegarde-([a-z0-9-]+)-(\d{4}-\d{2}-\d{2})\.zip$');

  final DataMigrationService migration;
  final Directory directory;
  final DateTime Function() now;
  BackupKeeper(this.migration, this.directory, {this.now = DateTime.now});

  static String _slug(String member) =>
      FamilySyncService.fileNameFor(member).replaceFirst('openshelf-', '').replaceFirst('.json', '');

  static String nameFor(String member, DateTime day) =>
      'sauvegarde-${_slug(member)}-${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}.zip';

  /// The copies of one member among [names], the most recent first.
  static List<StoredBackup> sorted(Iterable<String> names, {String? member}) {
    final wanted = member == null ? null : _slug(member);
    final result = <StoredBackup>[];
    for (final name in names) {
      final match = _name.firstMatch(name);
      final day = match == null ? null : DateTime.tryParse(match.group(2)!);
      if (day != null && (wanted == null || match!.group(1) == wanted)) result.add(StoredBackup(name, day));
    }
    return result..sort((a, b) => b.day.compareTo(a.day));
  }

  /// A clock that went back must not stop the copies.
  bool _due(List<StoredBackup> copies) {
    if (copies.isEmpty) return true;
    final age = now().difference(copies.first.day);
    return age >= every || age < const Duration(days: -1);
  }

  Future<List<StoredBackup>> here() async {
    if (!await directory.exists()) return const [];
    final names = [await for (final f in directory.list()) if (f is File) p.basename(f.path)];
    return [for (final b in sorted(names)) StoredBackup(b.name, b.day, File(p.join(directory.path, b.name)))];
  }

  /// Returns whether a copy was made.
  Future<bool> keepHere({bool force = false}) async {
    if (!force && !_due(await here())) return false;
    await directory.create(recursive: true);
    final target = File(p.join(directory.path, nameFor('telephone', now())));
    // Renamed once complete: a copy cut short never replaces a good one.
    final partial = File('${target.path}.part');
    await migration.createBackupFile(includeCovers: false, target: partial);
    await partial.rename(target.path);
    for (final old in (await here()).skip(keptHere)) {
      await old.file!.delete();
    }
    return true;
  }

  Future<bool> keepShared(FamilyStore store, String member, {bool force = false}) async {
    final copies = sorted(await store.list(), member: member);
    if (!force && !_due(copies)) return false;
    final file = await migration.createBackupFile(
        includeCovers: false, forFamily: true, target: File(p.join(directory.path, 'envoi.part')));
    final name = nameFor(member, now());
    try {
      await store.put(name, await file.readAsBytes(), contentType: 'application/zip');
    } finally {
      if (await file.exists()) await file.delete();
    }
    // Only files with the name of our own copies are ever erased.
    for (final old in [for (final c in copies) if (c.name != name) c].skip(keptShared - 1)) {
      await store.delete(old.name);
    }
    return true;
  }

  /// Brings back a copy of the shared folder, to restore it.
  Future<File?> fetch(FamilyStore store, StoredBackup backup) async {
    final bytes = await store.get(backup.name);
    if (bytes == null) return null;
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, 'recu.zip'));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}
