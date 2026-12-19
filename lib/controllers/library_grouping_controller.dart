import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/family_library.dart';
import '../utils/book_classes.dart';
import 'shared_prefs_provider.dart';

enum LibraryGrouping { books, authors, collections }

class LibraryGroupingController extends Notifier<LibraryGrouping> {
  static const _key = 'family_library_grouping';

  @override
  LibraryGrouping build() {
    final saved = ref.watch(sharedPrefsProvider).getString(_key);
    return LibraryGrouping.values.where((g) => g.name == saved).firstOrNull ?? LibraryGrouping.books;
  }

  void set(LibraryGrouping value) {
    state = value;
    ref.read(sharedPrefsProvider).setString(_key, value.name);
  }
}

final libraryGroupingProvider =
    NotifierProvider<LibraryGroupingController, LibraryGrouping>(LibraryGroupingController.new);

/// House shown in the library; null for every house.
class HomeFilterController extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? value) => state = value;
}

final homeFilterProvider = NotifierProvider<HomeFilterController, String?>(HomeFilterController.new);

/// Type and genre shown in the library; null for all of them.
typedef ClassFilter = ({String? kind, String? genre});

class ClassFilterController extends Notifier<ClassFilter> {
  /// Books without any type yet.
  static const unsorted = '';

  @override
  ClassFilter build() => (kind: null, genre: null);
  void setKind(String? kind) => state = (kind: kind, genre: state.genre);
  void setGenre(String? genre) => state = (kind: state.kind, genre: genre);

  static bool matches(ClassFilter filter, BookClass classes) =>
      (filter.kind == null || (filter.kind == unsorted ? classes.kind == null : classes.kind == filter.kind)) &&
      (filter.genre == null || classes.genres.contains(filter.genre));
}

final classFilterProvider = NotifierProvider<ClassFilterController, ClassFilter>(ClassFilterController.new);

/// House where this phone usually is: new books are put there.
class HereController extends Notifier<String> {
  static const _key = 'family_here';

  @override
  String build() => ref.watch(sharedPrefsProvider).getString(_key) ?? FamilyLibrary.mainHome;

  void set(String value) {
    state = value;
    ref.read(sharedPrefsProvider).setString(_key, value);
  }
}

final hereProvider = NotifierProvider<HereController, String>(HereController.new);
