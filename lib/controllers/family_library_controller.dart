import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';

import '../services/family_library.dart';
import 'database_provider.dart';
import 'family_sync_controller.dart';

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

enum AddTarget { library, borrowed, wish }

/// What to do with the next book or game saved from the form.
class PendingAdd {
  final AddTarget target;
  final String? person;
  final DateTime? due;
  final bool game;
  const PendingAdd(this.target, {this.person, this.due, this.game = false});
}

class PendingAddController extends Notifier<PendingAdd?> {
  @override
  PendingAdd? build() => null;

  void set(PendingAdd? value) => state = value;

  Future<void> applyTo(int bookId) async {
    final pending = state;
    if (pending == null) return;
    // Only the first book saved is concerned.
    state = null;
    final library = ref.read(familyLibraryProvider);
    if (pending.game) await library.addCategory(bookId, FamilyLibrary.gameCategory);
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
