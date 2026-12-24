import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import 'database.dart';
import 'family_library.dart';

/// A present from another member, still wrapped on this phone.
class FamilyParcel {
  final String uid;
  final String sender;
  final DateTime opensAt;

  /// Shown, closed, before its day.
  final bool teaser;

  /// The entry of the shared file: a book as [FamilySyncService] writes it.
  final Map<String, Object?> book;
  final Uint8List? cover;
  const FamilyParcel(this.uid, this.sender, this.opensAt, {required this.teaser, required this.book, this.cover});

  Map<String, Object?> get _shared => book['shared'] as Map<String, Object?>;
  String get title => _shared['title'] as String;
  String get author => _shared['author'] as String;
  bool get isGame => (_shared['tags'] as List? ?? const [])
      .any((t) => FamilyLibrary.sameLabel('${(t as Map)['name']}', FamilyLibrary.gameCategory));

  GameDetails get game {
    final box = _shared['game'] as Map<String, Object?>? ?? const {};
    return GameDetails(
        minPlayers: box['min_players'] as int?,
        maxPlayers: box['max_players'] as int?,
        minutes: box['minutes'] as int?,
        age: box['age'] as int?);
  }

  bool canOpen(DateTime now) => !now.isBefore(opensAt);
}

/// Presents received, kept apart from the library until they are opened.
/// Nothing in the shared list names them: their content is a file of its own.
class FamilyParcels {
  /// How long a parcel nobody opens holds back its record.
  static const keep = Duration(days: 30);

  static Future<void> createTables(AppDatabase db) => db.customStatement('CREATE TABLE IF NOT EXISTS family_parcels '
      '(uid TEXT PRIMARY KEY, sender TEXT NOT NULL, opens INTEGER NOT NULL, teaser INTEGER NOT NULL, '
      'sum TEXT NOT NULL, data BLOB, opened INTEGER NOT NULL DEFAULT 0)');

  // -------------------------------------------------------- Shared files

  /// `openshelf-anna.json` sends `paquet-anna-<sum>.bin`.
  static String fileName(String memberFile, String sum) => 'paquet-${_slug(memberFile)}-$sum.bin';

  static bool isFileOf(String memberFile, String name) =>
      RegExp('^paquet-${RegExp.escape(_slug(memberFile))}-[0-9a-f]{40}\\.bin\$').hasMatch(name);

  static String _slug(String memberFile) => memberFile.replaceFirst('openshelf-', '').replaceFirst('.json', '');

  /// Compressed, so that opening the shared folder does not tell the title.
  static ({String sum, List<int> bytes}) pack(Map<String, Object?> book, List<int>? cover) {
    final json = utf8.encode(jsonEncode({'book': book, 'cover': cover == null ? null : base64Encode(cover)}));
    return (sum: sha1.convert(json).toString(), bytes: gzip.encode(json));
  }

  /// Null when it cannot be understood.
  static ({Map<String, Object?> book, Uint8List? cover})? unpack(List<int> bytes) {
    try {
      final root = jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, Object?>;
      final cover = root['cover'] as String?;
      return (book: root['book'] as Map<String, Object?>, cover: cover == null ? null : base64Decode(cover));
    } catch (_) {
      return null;
    }
  }

  // --------------------------------------------------------- This phone

  /// Those to show at [now], the first to open first.
  static Future<List<FamilyParcel>> waiting(AppDatabase db, DateTime now) async {
    await createTables(db);
    final rows = await db
        .customSelect('SELECT uid, sender, opens, teaser, data FROM family_parcels '
            'WHERE opened = 0 AND data IS NOT NULL ORDER BY opens, uid')
        .get();
    final result = <FamilyParcel>[];
    for (final row in rows) {
      final content = unpack(row.data['data'] as List<int>);
      if (content == null) continue;
      final parcel = FamilyParcel(row.data['uid'] as String, row.data['sender'] as String,
          DateTime.fromMillisecondsSinceEpoch(row.data['opens'] as int),
          teaser: row.data['teaser'] == 1, book: content.book, cover: content.cover);
      if (parcel.teaser || parcel.canOpen(now)) result.add(parcel);
    }
    return result;
  }

  /// The record joins the library at the next sync.
  static Future<void> open(AppDatabase db, String uid) =>
      db.customStatement('UPDATE family_parcels SET opened = 1 WHERE uid = ?', [uid]);
}
