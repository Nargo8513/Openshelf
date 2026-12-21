import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/controllers/database_provider.dart';
import 'package:openshelf/controllers/family_library_controller.dart';
import 'package:openshelf/controllers/shared_prefs_provider.dart';
import 'package:openshelf/l10n/app_localizations.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/family_library.dart';
import 'package:openshelf/views/book_detail/book_detail_view.dart';
import 'package:openshelf/views/book_detail/widgets/family_card.dart';
import 'package:openshelf/views/family/family_add_flow.dart' show openAfterAdd;
import 'package:openshelf/views/book_form/add_book_modal.dart';
import 'package:openshelf/views/family/family_view.dart';
import 'package:openshelf/views/family/games_view.dart';
import 'package:openshelf/views/family/group_series_dialog.dart';
import 'package:openshelf/views/family/library_browser.dart';
import 'package:openshelf/views/family/publishers_list.dart';
import 'package:openshelf/views/family/series_check.dart';
import 'package:openshelf/views/family/trash_view.dart';
import 'package:openshelf/views/settings/settings_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Opens the new pages on a narrow phone, in French: nothing may overflow.
void main() {
  late AppDatabase db;
  late FamilyLibrary library;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(NativeDatabase.memory());
    library = FamilyLibrary(db);
  });

  Future<int> add(String title, {String? publisher}) => db.bookDao.insertBook(BooksCompanion.insert(
      title: title, author: 'Auteur', status: ReadingStatus.wantToRead, publisher: Value(publisher)));
  // Written directly: live queries never end under the fake clock.
  Future<void> tag(int id, String name, {TagType type = TagType.tag, int? number}) async {
    final t = await db.tagDao.getOrCreateTag(name, type);
    await db.customStatement(
        'INSERT INTO book_tags (book_id, tag_id, collection_number) VALUES (?, ?, ?)', [id, t, number]);
    if (type == TagType.collection) {
      await (db.update(db.books)..where((b) => b.id.equals(id))).write(BooksCompanion(
          collectionId: Value(t), collectionName: Value(name), collectionNumber: Value(number)));
    }
  }

  Future<void> loan(int id, String person, DateTime? due, {bool back = false}) async {
    Future<void> event(OwnershipStatus type, DateTime date) => db.ownershipDao.insertEvent(OwnershipLogCompanion.insert(
        bookId: id, eventType: type, personName: Value(person), date: date, notes: Value(FamilyLibrary.dueNote(due))));
    await event(OwnershipStatus.borrowed, DateTime(2026, 11, 1));
    if (back) await event(OwnershipStatus.returned, DateTime(2026, 11, 20));
    await (db.update(db.books)..where((b) => b.id.equals(id))).write(
        BooksCompanion(ownershipStatus: Value(back ? OwnershipStatus.returned : OwnershipStatus.borrowed)));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('fr')],
        home: page,
      ),
    ));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  }

  testWidgets('games: one card for a collection, expansions under their game, letters', (tester) async {
    for (final letter in 'ABCDEFGHIJKLMNOP'.split('')) {
      await tag(await add('$letter jeu'), FamilyLibrary.gameCategory);
    }
    for (final title in ['Unlock! Un', 'Unlock! Deux']) {
      final id = await add(title);
      await tag(id, FamilyLibrary.gameCategory);
      await tag(id, 'Unlock!', type: TagType.collection);
    }
    final extension = await add('Zéro extension');
    await tag(extension, FamilyLibrary.gameCategory);
    await tag(extension, '${FamilyLibrary.extensionPrefix}A jeu');
    await open(tester, const GamesView());
    expect(find.text('18 jeu(x) à vous · 1 extension(s)'), findsOneWidget);
    expect(find.text('1 extension(s)'), findsOneWidget);
    expect(find.text('Zéro extension'), findsNothing);
    expect(find.byType(LetterRail), findsOneWidget);
    final rail = tester.getRect(find.byType(LetterRail));
    await tester.tapAt(Offset(rail.center.dx, rail.top + rail.height * 21.5 / 27));
    await settle(tester);
    expect(find.text('Collection, 2 jeux'), findsOneWidget);
    await tester.tap(find.text('Unlock!'));
    await settle(tester);
    expect(find.text('Unlock! Deux'), findsOneWidget);
    await close(tester);
  });

  testWidgets('loans: extend, return all, and what was returned before', (tester) async {
    await loan(await add('En cours'), 'Bibliothèque', DateTime(2099, 1, 1));
    await loan(await add('Ancien'), 'Marc', null, back: true);
    await open(tester, const FamilyView());
    await tester.ensureVisible(find.text('À rendre'));
    await settle(tester);
    await tester.tap(find.text('À rendre'));
    await settle(tester);
    expect(find.text('Bibliothèque (1)'), findsOneWidget);
    await tester.tap(find.byTooltip('Tout rendre ou prolonger'));
    await settle(tester);
    expect(find.text('Prolonger'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);
    await tester.tap(find.text('Déjà rendus (1)'));
    await settle(tester);
    expect(find.text('Ancien'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the record opens once a book is added', (tester) async {
    await open(tester, Consumer(
        builder: (context, ref, _) => TextButton(
            onPressed: () => openAfterAdd(
                Navigator.of(context),
                Scaffold(
                    body: TextButton(
                        onPressed: () async {
                          final navigator = Navigator.of(context);
                          final id = await db.bookDao.insertBook(BooksCompanion.insert(
                              title: 'Tout neuf', author: 'Auteur', status: ReadingStatus.wantToRead));
                          await ref.read(pendingAddProvider.notifier).applyTo(id);
                          navigator.pop();
                        },
                        child: const Text('save')))),
            child: const Text('add'))));
    await tester.tap(find.text('add'));
    await settle(tester);
    await tester.tap(find.text('save'));
    await settle(tester);
    expect(find.byType(BookDetailView), findsOneWidget);
    expect(find.text('Tout neuf'), findsWidgets);
    await close(tester);
  });

  testWidgets('a record shows few buttons, the others behind More', (tester) async {
    final id = await add('Livre');
    final book = (await db.bookDao.getBook(id))!;
    await open(tester, Scaffold(body: SingleChildScrollView(child: FamilyCard(book: book))));
    expect(find.text('Prêter'), findsOneWidget);
    expect(find.text('Ma pile'), findsOneWidget);
    expect(find.text('Garder pour moi'), findsNothing);
    await tester.tap(find.text('Plus…'));
    await settle(tester);
    expect(find.text('Garder pour moi'), findsOneWidget);
    expect(find.text('C\'est un emprunt'), findsOneWidget);
    await close(tester);
  });

  testWidgets('missing volumes, series, publishers, menu, trash and settings open', (tester) async {
    for (final n in [1, 4]) {
      await tag(await add('Cycle $n', publisher: 'Glénat'), 'Cycle', type: TagType.collection, number: n);
    }
    await db.bookDao.deleteBook(await add('Supprimé'), pruneEnabled: false);
    final items = (await library.load()).items;
    await open(tester, const MissingVolumesView());
    expect(find.text('2, 3'), findsOneWidget);
    await open(tester, Scaffold(body: PublishersList(scrollController: ScrollController())));
    expect(find.text('Glénat'), findsOneWidget);
    await open(
        tester,
        Builder(
            builder: (context) => TextButton(onPressed: () => askSeriesOf(context, items), child: const Text('go'))));
    await tester.tap(find.text('go'));
    await settle(tester);
    expect(find.text('Regrouper'), findsOneWidget);
    await open(tester, const TrashView());
    expect(find.text('Supprimé'), findsOneWidget);
    await open(tester, Builder(
        builder: (context) => TextButton(onPressed: () => AddBookModal.show(context), child: const Text('menu'))));
    await tester.tap(find.text('menu'));
    await settle(tester);
    for (final text in ['Ajouter', 'Emprunter', 'Prêter', 'Rendre']) {
      expect(find.text(text), findsOneWidget);
    }
    await tester.ensureVisible(find.text('Autres façons d\'ajouter'));
    await tester.tap(find.text('Autres façons d\'ajouter'));
    await settle(tester);
    expect(find.text('Plusieurs à la suite'), findsOneWidget);
    await open(tester, const SettingsView());
    expect(find.text('Corbeille'), findsOneWidget);
    await close(tester);
  });
}
