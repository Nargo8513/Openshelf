import '../utils/text_fold.dart';
import 'database.dart';

/// An electronic book nobody wants in the library.
class IgnoredBook {
  final int id;
  final String title;
  final String author;
  final String? isbn;
  const IgnoredBook(this.id, this.title, this.author, this.isbn);
}

/// Books that an import from an e-reader must not offer again: those refused
/// on the import screen, and the electronic ones deleted from the library.
/// Stays on this phone.
class IgnoredBooks {
  static Future<void> _create(AppDatabase db) => db.customStatement('CREATE TABLE IF NOT EXISTS family_ignored '
      '(id INTEGER PRIMARY KEY, title TEXT NOT NULL, author TEXT NOT NULL, isbn TEXT, key TEXT NOT NULL UNIQUE)');

  static Future<void> add(AppDatabase db, {required String title, required String author, String? isbn}) async {
    await _create(db);
    await db.customStatement('INSERT OR IGNORE INTO family_ignored (title, author, isbn, key) VALUES (?, ?, ?, ?)',
        [title, author, isbn, '${foldText(title)}|${foldText(author)}|${isbn ?? ''}']);
  }

  /// Called before a book is deleted.
  static Future<void> addDeleted(AppDatabase db, Iterable<int> bookIds) async {
    for (final id in bookIds) {
      final book = await db.bookDao.getBook(id);
      if (book == null || book.bookFormat != BookFormat.digital) continue;
      await add(db, title: book.title, author: book.author, isbn: book.isbn);
    }
  }

  static Future<List<IgnoredBook>> all(AppDatabase db) async {
    await _create(db);
    return [
      for (final row in await db.customSelect('SELECT * FROM family_ignored').get())
        IgnoredBook(row.data['id'] as int, row.data['title'] as String, row.data['author'] as String,
            row.data['isbn'] as String?),
    ];
  }

  /// The book is back in the library.
  static Future<void> forget(AppDatabase db, {required String title, required String author, String? isbn}) async {
    await _create(db);
    await db.customStatement('DELETE FROM family_ignored WHERE key = ?',
        ['${foldText(title)}|${foldText(author)}|${isbn ?? ''}']);
  }

  static Future<void> remove(AppDatabase db, Iterable<int> ids) async {
    await _create(db);
    for (final id in ids) {
      await db.customStatement('DELETE FROM family_ignored WHERE id = ?', [id]);
    }
  }
}
