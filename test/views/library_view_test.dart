import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/native.dart';
import 'package:openshelf/theme/app_theme.dart';
import 'package:openshelf/views/library/library_view.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/controllers/database_provider.dart';
import 'package:openshelf/controllers/shared_prefs_provider.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:openshelf/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;

void main() {
  testWidgets('Simplified LibraryView smoke test', (WidgetTester tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: AppTheme.light(const Color(0xFFF57C00)),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          home: const LibraryView(),
        ),
      ),
    );
    
    // Use pump instead of pumpAndSettle to avoid timing out on animations
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(NavigationBar), findsOneWidget);
    
    await db.close();
  });

  testWidgets('LibraryView displays books from database', (WidgetTester tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    // Insert a book
    await db.bookDao.insertBook(const BooksCompanion(
      title: Value('UI Test Book'),
      author: Value('Author'),
      status: Value(ReadingStatus.wantToRead),
    ));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: AppTheme.light(const Color(0xFFF57C00)),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          home: const LibraryView(),
        ),
      ),
    );
    
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); 

    expect(find.text('UI Test Book'), findsOneWidget);
    
    await db.close();
  });

  testWidgets('LibraryView search panel toggle', (WidgetTester tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: AppTheme.light(const Color(0xFFF57C00)),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          home: const LibraryView(),
        ),
      ),
    );
    
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Find search icon
    final searchIcon = find.byIcon(Icons.search);
    expect(searchIcon, findsOneWidget);

    await tester.tap(searchIcon);
    await tester.pump(const Duration(milliseconds: 200));

    // SearchPanel should be visible (contains TextFields)
    expect(find.byType(TextField), findsWidgets);
    
    await db.close();
  });

  testWidgets('One tap changes the house of the phone', (WidgetTester tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: AppTheme.light(const Color(0xFFF57C00)),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          home: const LibraryView(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Chez papa'), findsOneWidget);
    await tester.tap(find.text('Chez papa'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Chez maman'), findsOneWidget);
    expect(prefs.getString('family_here'), 'Chez maman');

    await db.close();
  });

  testWidgets('One search finds books and games, by author and without accents', (WidgetTester tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    for (final (title, game) in [('Comic', false), ('Board', true), ('Other', false)]) {
      final id = await db.bookDao.insertBook(BooksCompanion.insert(
          title: title, author: title == 'Other' ? 'X' : 'René Goscinny', status: ReadingStatus.wantToRead));
      if (!game) continue;
      final tag = await db.tagDao.getOrCreateCategory('Jeux de société');
      await db.customStatement('INSERT INTO book_tags (book_id, tag_id) VALUES (?, ?)', [id, tag]);
    }
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: AppTheme.light(const Color(0xFFF57C00)),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: const LibraryView(),
      ),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    await settle();
    expect(find.text('Comic'), findsOneWidget);
    expect(find.text('Board'), findsNothing);
    await tester.tap(find.byIcon(Icons.search));
    await settle();
    await tester.enterText(find.byType(TextField).first, 'goscinny rene ');
    await settle();
    expect(find.text('Comic'), findsOneWidget);
    expect(find.text('Board'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    await db.close();
  });

  testWidgets('The library can be limited to a type', (WidgetTester tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    for (final title in ['Sorted Book', 'Other Book']) {
      final id = await db.bookDao.insertBook(
          BooksCompanion.insert(title: title, author: 'A', status: ReadingStatus.wantToRead));
      if (title != 'Sorted Book') continue;
      // Without any live query: those never end under the fake clock.
      final tag = await db.tagDao.getOrCreateCategory('BD');
      await db.customStatement('INSERT INTO book_tags (book_id, tag_id) VALUES (?, ?)', [id, tag]);
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: AppTheme.light(const Color(0xFFF57C00)),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          home: const LibraryView(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Other Book'), findsOneWidget);
    // The menu opens over several frames, and only applies the choice in the
    // one after it was made.
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    expect(find.byIcon(Icons.qr_code_scanner), findsOneWidget);
    await tester.tap(find.text('Filters'));
    await settle();
    await tester.tap(find.widgetWithText(FilterChip, 'BD'));
    await settle();
    await tester.tap(find.text('Show'));
    await settle();
    expect(find.text('Filters (1)'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'BD'), findsOneWidget);
    expect(find.text('Sorted Book'), findsOneWidget);
    expect(find.text('Other Book'), findsNothing);

    await db.close();
  });
}
