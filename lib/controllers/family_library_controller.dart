import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';

import '../models/book_search_result.dart';
import '../services/family_library.dart';
import '../services/family_parcels.dart';
import '../services/family_sync_service.dart';
import '../utils/book_classes.dart';
import 'database_provider.dart';
import 'family_sync_controller.dart';
import 'library_grouping_controller.dart';

final familyLibraryProvider = Provider<FamilyLibrary>((ref) => FamilyLibrary(ref.watch(databaseProvider)));

/// Loans, wish list and series, recomputed after each change or sync.
final familyDataProvider = StreamProvider<FamilyData>((ref) {
  final db = ref.watch(databaseProvider);
  final library = ref.watch(familyLibraryProvider);
  ref.watch(familySyncProvider.select((s) => s.lastSuccess));
  return db
      .tableUpdates(TableUpdateQuery.onAllTables([db.books, db.bookTags, db.tags, db.ownershipLog]))
      .debounceTime(const Duration(milliseconds: 200))
      .startWith(const <TableUpdate>{})
      .switchMap((_) => Stream.fromFuture(library.load()));
});

/// Presents of the others that wait on this phone, refreshed after each sync.
final parcelsProvider = FutureProvider<List<FamilyParcel>>((ref) {
  ref.watch(familySyncProvider.select((s) => s.lastSuccess));
  return FamilyParcels.waiting(ref.watch(databaseProvider), DateTime.now());
});

/// When the other phones last synced, as seen in the last sync of this one.
final lastSeenProvider = FutureProvider<Map<String, DateTime>>((ref) {
  ref.watch(familySyncProvider.select((s) => s.lastSuccess));
  return FamilySyncService.lastSeen(ref.watch(databaseProvider));
});

/// Things to give back within two days, or already late. A light query: the
/// bar at the bottom always shows it.
final dueSoonProvider = StreamProvider<int>((ref) {
  final db = ref.watch(databaseProvider);
  return db
      .customSelect(
          "SELECT l.notes AS notes FROM books b JOIN ownership_log l ON l.id = (SELECT id FROM ownership_log "
          "WHERE book_id = b.id ORDER BY date DESC, id DESC LIMIT 1) WHERE b.ownership_status = 'borrowed'",
          readsFrom: {db.books, db.ownershipLog})
      .watch()
      .map((rows) {
    final now = DateTime.now();
    final limit = DateTime(now.year, now.month, now.day + 2);
    return rows.where((r) {
      final due = FamilyLibrary.parseDue(r.data['notes'] as String?);
      return due != null && !due.isAfter(limit);
    }).length;
  });
});

/// The last times a game was played, the latest first.
final gamePlaysProvider = StreamProvider.autoDispose.family<List<GamePlay>, int>((ref, bookId) async* {
  final db = ref.watch(databaseProvider);
  final library = ref.watch(familyLibraryProvider);
  await FamilyLibrary.createTables(db);
  yield* db
      .customSelect('SELECT COUNT(*) AS n FROM family_plays', readsFrom: {db.books})
      .watch()
      .asyncMap((_) => library.plays(bookId));
});

/// Every play of every game, the latest first.
final allPlaysProvider = StreamProvider.autoDispose<List<GamePlay>>((ref) async* {
  final db = ref.watch(databaseProvider);
  final library = ref.watch(familyLibraryProvider);
  await FamilyLibrary.createTables(db);
  yield* db
      .customSelect('SELECT COUNT(*) AS n FROM family_plays', readsFrom: {db.books})
      .watch()
      .asyncMap((_) => library.plays());
});

/// Books marked as read together, here or on another phone.
final readTogetherProvider = StreamProvider.autoDispose<Set<int>>((ref) async* {
  final db = ref.watch(databaseProvider);
  await FamilyLibrary.createTables(db);
  yield* db
      .customSelect('SELECT book_id FROM family_together WHERE active = 1', readsFrom: {db.books})
      .watch()
      .map((rows) => {for (final row in rows) row.data['book_id'] as int});
});

enum AddTarget { library, borrowed, wish }

/// Who has already read, or played, what is being added.
enum ReadChoice { none, me, together }

/// What to do with the next book or game saved from the form.
class PendingAdd {
  final AddTarget target;
  final String? person;
  final DateTime? due;
  final bool game;

  /// Chosen after the scan; null when nothing was asked.
  final BookClass? classes;

  /// For a game, whose form does not ask it.
  final ReadChoice reading;
  const PendingAdd(this.target,
      {this.person, this.due, this.game = false, this.classes, this.reading = ReadChoice.none});
}

class PendingAddController extends Notifier<PendingAdd?> {
  @override
  PendingAdd? build() => null;

  void set(PendingAdd? value) => state = value;

  /// The last record made by a form, to open it once the form is closed.
  int? savedId;

  /// [found] is the online record the book was made from.
  Future<void> applyTo(int bookId, {BookSearchResult? found}) async {
    savedId = bookId;
    final pending = state;
    final library = ref.read(familyLibraryProvider);
    if (pending?.classes case final chosen?) {
      await library.fillClasses(bookId, chosen);
    } else {
      final book = await ref.read(databaseProvider).bookDao.getBook(bookId);
      final series = await library.seriesClasses(book?.collectionName);
      await library.fillClasses(
          bookId, found == null ? series : series.completedBy(BookClass.guess(found)));
    }
    // A loan or a wish is in no house yet.
    final here = ref.read(hereProvider);
    if ((pending == null || pending.target == AddTarget.library) &&
        !FamilyLibrary.sameLabel(here, FamilyLibrary.mainHome)) {
      await library.setHome(bookId, here);
    }
    if (pending == null) return;
    // Only the first book saved is concerned.
    state = null;
    if (pending.game) await library.addCategory(bookId, FamilyLibrary.gameCategory);
    switch (pending.reading) {
      case ReadChoice.none:
        break;
      case ReadChoice.me:
        await library.setRead(bookId, true, dated: false);
      case ReadChoice.together:
        await library.setReadTogether(bookId, dated: false);
    }
    switch (pending.target) {
      case AddTarget.library:
        break;
      case AddTarget.borrowed:
        await library.borrow(bookId, person: pending.person ?? '', due: pending.due);
      case AddTarget.wish:
        await library.addWish(bookId, member: ref.read(familySyncProvider).config?.name);
    }
  }
}

final pendingAddProvider = NotifierProvider<PendingAddController, PendingAdd?>(PendingAddController.new);
