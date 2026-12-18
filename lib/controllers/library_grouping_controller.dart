import 'package:flutter_riverpod/flutter_riverpod.dart';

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
