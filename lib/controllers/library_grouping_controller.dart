import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/family_library.dart';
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
