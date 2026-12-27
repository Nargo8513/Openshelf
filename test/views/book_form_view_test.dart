import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:openshelf/theme/app_theme.dart';
import 'package:openshelf/controllers/database_provider.dart';
import 'package:openshelf/controllers/shared_prefs_provider.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/views/book_form/book_form_view.dart';
import 'package:openshelf/models/book_search_result.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:openshelf/l10n/app_localizations.dart';

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() async {
    await db.close();
  });

  Widget createTestWidget({BookSearchResult? prefill, Book? existingBook}) {
    return ProviderScope(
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
        supportedLocales: const [Locale('en'), Locale('es')],
        home: BookFormView(prefill: prefill, existingBook: existingBook),
      ),
    );
  }

  group('BookFormView Widget Tests', () {
    testWidgets('renders all initial fields', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // Main Tab
      expect(find.byType(TextFormField), findsAtLeastNWidgets(3)); 
      
      // Switch to Details Tab
      // Using a more robust way to find the tab
      await tester.tap(find.byIcon(Icons.label_outline));
      await tester.pumpAndSettle();
      
      expect(find.byType(TextFormField), findsAtLeastNWidgets(3));
      expect(find.byKey(const ValueKey('save_text')), findsOneWidget);
    });

    testWidgets('prefills fields correctly from BookSearchResult', (tester) async {
      const result = BookSearchResult(
        title: 'Prefilled Title',
        authors: ['Jane Doe'],
        isbn: '1234567890',
        publisher: 'Test Publisher',
        source: 'Test',
      );

      await tester.pumpWidget(createTestWidget(prefill: result));
      await tester.pumpAndSettle();

      expect(find.text('Prefilled Title'), findsOneWidget);
      expect(find.text('Jane Doe'), findsOneWidget);
      
      // Ensure Publisher is visible and check it
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(find.text('Test Publisher'), findsOneWidget); 
      
      // ISBN is in Details Tab
      await tester.tap(find.byIcon(Icons.label_outline));
      await tester.pumpAndSettle();
      
      expect(find.text('1234567890'), findsOneWidget);
    });

    testWidgets('validation works for empty title', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('save_text')));
      await tester.pumpAndSettle();

      // Check for error text in Main Tab (default)
      expect(find.textContaining('title'), findsWidgets);
    });

    testWidgets('a collection typed without being confirmed is saved', (tester) async {
      final known = await db.tagDao.getOrCreateCollection('Levain');
      await tester.pumpWidget(createTestWidget(
          prefill: const BookSearchResult(title: 'Le pain', authors: ['Anna'], source: 'Test')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.label_outline));
      await tester.pumpAndSettle();
      final field = find.descendant(
          of: find.byKey(const ValueKey('collection_selector')), matching: find.byType(TextField));
      await tester.ensureVisible(field);
      await tester.enterText(field, 'levain ');
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('save_text')));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump(const Duration(seconds: 1));
      final book = await tester.runAsync(() => db.select(db.books).getSingle());
      expect((book!.collectionId, book.collectionName), (known, 'Levain'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
