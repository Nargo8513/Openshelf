import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openshelf/theme/app_theme.dart';
import 'package:openshelf/controllers/database_provider.dart';
import 'package:openshelf/controllers/family_library_controller.dart';
import 'package:openshelf/controllers/shared_prefs_provider.dart';
import 'package:openshelf/l10n/app_localizations.dart';
import 'package:openshelf/services/bgg_service.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/family_library.dart';
import 'package:openshelf/views/book_detail/book_detail_view.dart';
import 'package:openshelf/models/book_search_result.dart';
import 'package:openshelf/views/family/add_scan_view.dart';
import 'package:openshelf/views/family/bgg_widgets.dart' show bggServiceProvider;
import 'package:openshelf/views/family/expansions_view.dart';
import 'package:openshelf/views/family/family_add_flow.dart' show addVolumes, openAfterAdd, volumeSourceKey;
import 'package:openshelf/views/family/more_view.dart';
import 'package:openshelf/views/book_form/add_book_modal.dart';
import 'package:openshelf/views/family/family_view.dart';
import 'package:openshelf/views/family/games_view.dart';
import 'package:openshelf/views/family/group_books_view.dart';
import 'package:openshelf/views/family/group_series_dialog.dart';
import 'package:openshelf/views/family/library_browser.dart';
import 'package:openshelf/views/family/publishers_list.dart';
import 'package:openshelf/views/family/score_table.dart';
import 'package:openshelf/views/family/series_check.dart';
import 'package:openshelf/views/family/tracking_done.dart';
import 'package:openshelf/views/family/trash_view.dart';
import 'package:openshelf/views/stats/widgets/chart_tiles.dart';
import 'package:openshelf/models/stats_widget.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:openshelf/views/library/library_view.dart';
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

  Future<void> open(WidgetTester tester, Widget page, {BggService? bgg}) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        if (bgg != null) bggServiceProvider.overrideWithValue(bgg),
      ],
      child: MaterialApp(
        theme: AppTheme.light(const Color(0xFFF57C00)),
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

  Future<void> close(WidgetTester tester, {bool keep = false}) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    if (!keep) await db.close();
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

  testWidgets('tracking shows what the other member is reading, and how far', (tester) async {
    Future<void> theirs(int id, {int? page, int? total}) async {
      await db.customStatement(
          'INSERT INTO family_books (book_id, uid, modified, hash) VALUES (?, ?, 1, ?)', [id, 'u$id', '']);
      await db.customStatement(
          "INSERT INTO family_opinions (uid, name, status) VALUES (?, 'Camille', 'reading')", ['u$id']);
      if (page != null) {
        await db.customStatement("INSERT INTO family_pages (uid, name, page) VALUES (?, 'Camille', ?)", ['u$id', page]);
      }
      await (db.update(db.books)..where((b) => b.id.equals(id))).write(BooksCompanion(totalPages: Value(total)));
    }

    await FamilyLibrary.createTables(db);
    final mine = await add('Le mien');
    await (db.update(db.books)..where((b) => b.id.equals(mine))).write(const BooksCompanion(
        status: Value(ReadingStatus.reading), currentPage: Value(10), totalPages: Value(40)));
    await theirs(await add('Un roman au titre vraiment très long pour un petit écran'), page: 120, total: 300);
    await theirs(await add('Autre édition'), page: 310, total: 300);
    await theirs(await add('Sans total'), page: 12);
    await theirs(await add('Sans page'), total: 200);
    await open(tester, const FamilyView());
    for (final text in [
      'En cours · page 10 sur 40 · 25\u00a0%',
      'Camille · page 120 sur 300 · 40\u00a0%',
      'Camille · page 310 sur 300 · 100\u00a0%',
      'Camille · page 12',
      'Camille · En cours',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await close(tester);
  });

  testWidgets('loans: extend, return all, and what was returned before', (tester) async {
    await loan(await add('En cours'), 'Bibliothèque', DateTime(2099, 1, 1));
    await loan(await add('Ancien'), 'Marc', null, back: true);
    await open(tester, const FamilyView());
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

  testWidgets('tracking: given back, got back and bought are coloured buttons that can be undone', (tester) async {
    // The change reads live queries, which need the real clock.
    Future<void> tapLive(Finder target) async {
      await tester.runAsync(() async {
        await tester.tap(target);
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await settle(tester);
      // Lets the message finish closing before the page goes away.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }

    final wish = await add('Une envie au titre vraiment très long pour un petit écran');
    await tag(wish, FamilyLibrary.wishCategory);
    await tag(wish, FamilyLibrary.newVolumeCategory);
    await loan(await add('Emprunté'), 'Bibliothèque', DateTime(2099, 1, 1));
    final lent = await add('Prêté');
    await db.ownershipDao.insertEvent(OwnershipLogCompanion.insert(
        bookId: lent, eventType: OwnershipStatus.other, personName: const Value('Marc'), date: DateTime(2026, 11, 1)));
    await (db.update(db.books)..where((b) => b.id.equals(lent)))
        .write(const BooksCompanion(ownershipStatus: Value(OwnershipStatus.other)));
    await open(tester, const FamilyView());
    for (final (list, label) in [('À acheter', 'Acheté'), ('À rendre', 'Rendu'), ('Prêtés', 'Récupéré')]) {
      await tester.tap(find.text(list));
      await settle(tester);
      final button = find.widgetWithText(TrackingButton, label);
      expect(button, findsOneWidget, reason: label);
      await tapLive(button);
      expect(find.textContaining('$label : '), findsOneWidget);
      expect(button, findsNothing, reason: label);
      await tapLive(find.text('Annuler'));
      expect(button, findsOneWidget, reason: '$label undone');
      await tester.tap(find.byType(BackButton));
      await settle(tester);
    }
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

  testWidgets('a record is one page: few buttons, the others in the menu', (tester) async {
    final id = await add('Livre');
    final book = (await db.bookDao.getBook(id))!;
    await open(tester, BookDetailView(book: book));
    for (final text in ['Commencer à lire', 'Lu', 'Ma pile', 'Prêter', 'Informations', 'Ajouter une note']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // Said once, and nothing empty.
    expect(find.text('Auteur'), findsOneWidget);
    expect(find.text('—'), findsNothing);
    expect(find.text('Garder pour moi'), findsNothing);
    await tester.tap(find.byTooltip('Autres actions'));
    await settle(tester);
    for (final text in ['Rangement', 'Garder pour moi', 'C\'est un emprunt', 'Départ', 'Mettre à vendre']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);
    await tester.ensureVisible(find.text('Informations'));
    await tester.tap(find.text('Informations'));
    await settle(tester);
    expect(find.text('C\'est un jeu'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the history of reads is for books, not for games', (tester) async {
    final book = await add('Livre');
    final game = await add('Jeu');
    await tag(game, FamilyLibrary.gameCategory);
    for (final id in [book, game]) {
      await db.readHistoryDao.insertRead(ReadHistoryCompanion.insert(bookId: id, readNumber: 1));
    }
    for (final (id, shown) in [(book, findsOneWidget), (game, findsNothing)]) {
      await open(tester, BookDetailView(book: (await db.bookDao.getBook(id))!));
      await tester.ensureVisible(find.text('Informations'));
      await tester.tap(find.text('Informations'));
      await settle(tester);
      expect(find.text('Ajouté'), findsOneWidget);
      expect(find.text('Lecture 1'), shown);
      expect(find.textContaining('Appuie longtemps sur une ligne'), shown);
    }
    await close(tester);
  });

  testWidgets('the record of a game has its plays', (tester) async {
    final id = await add('Akropolis');
    await tag(id, FamilyLibrary.gameCategory);
    await FamilyLibrary.createTables(db);
    await db.customStatement("INSERT INTO family_plays (id, book_id, at, players, winners, note, modified, active) "
        "VALUES ('x', ?, 0, 'Ann\nBob', 'Bob', '', 0, 1)", [id]);
    await open(tester, BookDetailView(book: (await db.bookDao.getBook(id))!));
    expect(find.text('Joué'), findsOneWidget);
    expect(find.text('Commencer à lire'), findsNothing);
    expect(find.text('Parties (1)'), findsOneWidget);
    expect(find.text('Ann, Bob\nGagné par Bob'), findsOneWidget);
    await tester.ensureVisible(find.text('Noter une partie'));
    await tester.tap(find.text('Noter une partie'));
    await settle(tester);
    expect(find.text('Qui a joué ?'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await settle(tester);
    // Counting offers those who already played this game.
    await tester.ensureVisible(find.text('Compter les points'));
    await tester.tap(find.text('Compter les points'));
    await settle(tester);
    await tester.tap(find.text('Bob'));
    await tester.tap(find.text('Ann'));
    await settle(tester);
    await tester.tap(find.text('Commencer'));
    await settle(tester);
    expect(find.byType(ScoreTable), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    expect(find.text('Reprendre le comptage'), findsOneWidget);
    await close(tester);
  });

  testWidgets('games: filters, what is known of one, records and the form', (tester) async {
    await FamilyLibrary.createTables(db);
    Future<int> game(String title, {String? modes, double? weight}) async {
      final id = await add(title);
      await tag(id, FamilyLibrary.gameCategory);
      await db.customStatement(
          'INSERT INTO family_game_info (book_id, modes, weight, best, kinds, bgg_id, modified) VALUES (?, ?, ?, ?, ?, 1, 0)',
          [id, modes, weight, '3,4', 'cards,dice']);
      return id;
    }

    await game('Pandemic', modes: 'coop', weight: 2.4);
    final duel = await game('Duel', weight: 1.5);
    await db.customStatement("INSERT INTO family_plays (id, book_id, at, players, winners, note, modified, active) "
        "VALUES ('x', ?, ?, 'Ann\nBob', 'Bob', 'Bob 12, Ann 7', 0, 1)", [duel, DateTime.now().millisecondsSinceEpoch]);
    await open(tester, const GamesView());
    await tester.tap(find.text('Filtres'));
    await settle(tester);
    await tester.tap(find.text('Collaboratif'));
    await tester.tap(find.text('Voir'));
    await settle(tester);
    expect(find.text('Pandemic'), findsOneWidget);
    expect(find.text('Duel'), findsNothing);
    expect(find.text('Filtres (1)'), findsOneWidget);
    // The draw starts with the same filters.
    await tester.tap(find.byTooltip('On joue à quoi ?'));
    await settle(tester);
    await tester.tap(find.text('Tirer un jeu'));
    await settle(tester);
    expect(find.textContaining('Collaboratif · Difficulté 2,4 sur 5 · Idéal à 3 ou 4'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await tester.tap(find.byTooltip('Enlever'));
    await settle(tester);
    await tester.tap(find.byTooltip('Chercher'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'des');
    await settle(tester);
    expect(find.text('Duel'), findsOneWidget);
    await tester.tap(find.byTooltip('Palmarès'));
    await settle(tester);
    expect(find.text('Meilleur score : 12, Bob'), findsOneWidget);
    await tester.tap(find.text('Duel'));
    await settle(tester);
    expect(find.text('Cartes, Dés'), findsOneWidget);
    await tester.tap(find.byTooltip('Éditer'));
    await settle(tester);
    expect(find.widgetWithText(TextField, '1,5'), findsOneWidget);
    await tester.ensureVisible(find.text('En équipe'));
    await tester.tap(find.text('En équipe'));
    await settle(tester);
    await close(tester);
  });

  testWidgets('what do we read: a type, a book, and nothing when none fits', (tester) async {
    await tag(await add('Une BD'), 'BD');
    await tag(await add('Un roman au titre vraiment très long pour un petit écran'), 'Roman');
    await open(tester, const LibraryView());
    await tester.tap(find.byTooltip('On lit quoi ?'));
    await settle(tester);
    expect(find.text('Manga'), findsNothing);
    await tester.tap(find.text('BD'));
    await settle(tester);
    await tester.tap(find.text('Tirer un livre'));
    await settle(tester);
    expect(find.text('Une BD'), findsOneWidget);
    expect(find.text('Commencer à lire'), findsOneWidget);
    await close(tester);
  });

  testWidgets('expansions: ours are recognised, the others can be linked', (tester) async {
    final base = await add('Carcassonne');
    await tag(base, FamilyLibrary.gameCategory);
    for (final title in ['La Tour', 'La Rivière']) {
      final id = await add(title);
      await tag(id, FamilyLibrary.gameCategory);
      await tag(id, '${FamilyLibrary.extensionPrefix}Carcassonne');
    }
    await FamilyLibrary.createTables(db);
    await db.customStatement('INSERT INTO family_game_info (book_id, bgg_id, modified) VALUES (?, 822, 0)', [base]);
    final service = BggService('x', pause: Duration.zero, client: MockClient((request) async {
      final list = request.url.queryParameters['id'] == '822';
      return http.Response(
          list
              ? '<items><item id="822"><name type="primary" value="Carcassonne" />'
                  '<link type="boardgameexpansion" id="1" value="The Tower" />'
                  '<link type="boardgameexpansion" id="2" value="The River" />'
                  '<link type="boardgameexpansion" id="3" value="Abbey and Mayor" /></item></items>'
              : '<items><item id="1"><name type="primary" value="The Tower" />'
                  '<name type="alternate" value="La Tour" /></item></items>',
          200);
    }));
    await open(tester, ExpansionsView(bookId: base, service: service));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await settle(tester);
    expect(find.text('Dans ta liste (1)'), findsOneWidget);
    expect(find.text('Il vous manque (2)'), findsOneWidget);
    expect(find.textContaining('Pas reconnue(s) : La Rivière'), findsOneWidget);
    await tester.tap(find.text('The River'));
    await settle(tester);
    await tester.tap(find.text('C\'est « La Rivière »'));
    await settle(tester);
    expect(find.text('Il vous manque (1)'), findsOneWidget);
    expect(find.textContaining('Pas reconnue(s)'), findsNothing);
    await close(tester);
  });

  testWidgets('scanning: options never close the page, and are all kept', (tester) async {
    AddOutcome? outcome;
    await open(
        tester,
        Builder(
            builder: (context) => TextButton(
                onPressed: () async => outcome = await Navigator.push<AddOutcome>(
                    context,
                    MaterialPageRoute(
                        builder: (_) => AddItemView(
                            code: '9782070612758',
                            lookup: (code) async => (
                                  book: BookSearchResult(
                                      title: 'Le phare du nord',
                                      authors: const ['Anna Morel'],
                                      isbn: code,
                                      source: 'BnF',
                                      series: 'Les îles perdues',
                                      seriesNumber: 2),
                                  game: null,
                                  failed: false
                                )))),
                child: const Text('scan'))));
    await tester.tap(find.text('scan'));
    await settle(tester);
    expect(find.text('Le phare du nord'), findsOneWidget);
    expect(find.textContaining('Les îles perdues, tome 2'), findsOneWidget);
    for (final text in ['Emprunté', 'À nous', 'Je l\'ai lu', 'Je le commence', 'Dans ma pile', 'À acheter']) {
      await tester.ensureVisible(find.text(text));
      await tester.pump();
      await tester.tap(find.text(text));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Enregistrer'), findsOneWidget, reason: text);
    }
    // Nothing is started, or put in the pile, before it is bought.
    expect(find.text('Je le commence'), findsNothing);
    await tester.ensureVisible(find.text('Emprunté'));
    await tester.tap(find.text('Emprunté'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Retour le'), findsOneWidget);
    await tester.tap(find.text('Enregistrer'));
    await settle(tester);
    expect(find.text('Indique à qui il est.'), findsOneWidget);
    expect(outcome, isNull);
    await close(tester);
  });

  testWidgets('scanning: what was chosen is saved, ready for the next scan', (tester) async {
    AddOutcome? outcome;
    await open(
        tester,
        Builder(
            builder: (context) => TextButton(
                onPressed: () async => outcome = await Navigator.push<AddOutcome>(
                    context,
                    MaterialPageRoute(
                        builder: (_) => AddItemView(
                            code: '9782070612758',
                            defaults: const AddDefaults(added: 2),
                            lookup: (code) async => (
                                  book: BookSearchResult(
                                      title: 'Trouvé', authors: const ['Anna Morel'], isbn: code, source: 'BnF'),
                                  game: null,
                                  failed: false
                                )))),
                child: const Text('scan'))));
    await tester.tap(find.text('scan'));
    await settle(tester);
    expect(find.text('2 ajouté(s)'), findsOneWidget);
    await tester.ensureVisible(find.text('Dans ma pile'));
    await tester.tap(find.text('Dans ma pile'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      await tester.tap(find.text('Enregistrer et scanner le suivant'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await settle(tester);
    expect((outcome!.next, outcome!.keep.added, outcome!.keep.target), (true, 3, AddTarget.library));
    final rows = await tester.runAsync(() => db.customSelect(
        'SELECT b.title, b.author, b.isbn, p.active FROM books b JOIN family_pile p ON p.book_id = b.id').get());
    expect(rows!.single.data, {'title': 'Trouvé', 'author': 'Anna Morel', 'isbn': '9782070612758', 'active': 1});
    await close(tester);
  });

  testWidgets('four tabs, and the way to the shelves and back', (tester) async {
    await loan(await add('En retard'), 'Bibliothèque', DateTime(2020, 1, 1));
    await open(tester, const LibraryView());
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    // One loan is late.
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsWidgets);
    for (final tab in ['Ludothèque', 'Suivi', 'Plus']) {
      await tester.tap(find.text(tab).last);
      await settle(tester);
    }
    await tester.tap(find.text('Étagères'));
    await settle(tester);
    expect(find.text('Synchroniser'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    expect(find.text('Synchroniser'), findsOneWidget);
    await close(tester);
  });

  testWidgets('scanning: an unknown book asks its title, one we have says so', (tester) async {
    Future<AddLookup> nothing(String code) async => (book: null, game: null, failed: false);
    await open(tester, AddItemView(code: '9782070612758', lookup: nothing));
    expect(find.textContaining('Livre introuvable'), findsOneWidget);
    await tester.tap(find.text('Enregistrer'));
    await settle(tester);
    expect(find.text('Écris d\'abord le titre.'), findsOneWidget);
    final id = await add('Déjà là');
    await db.customStatement("UPDATE books SET isbn = '9782070612758' WHERE id = ?", [id]);
    await open(tester, AddItemView(code: '9782070612758', lookup: nothing));
    expect(find.text('Vous l\'avez déjà'), findsOneWidget);
    expect(find.text('Prêter'), findsOneWidget);
    expect(find.text('Scanner le suivant'), findsOneWidget);
    await close(tester);
  });

  testWidgets('tracking: one line per list, and the volumes of a series together', (tester) async {
    for (final n in [3, 10]) {
      final id = await add('Cycle $n');
      await tag(id, 'Cycle', type: TagType.collection, number: n);
      await tag(id, FamilyLibrary.wishCategory);
      await tag(id, FamilyLibrary.newVolumeCategory);
    }
    await library.setFollow('Cycle', seen: 10, published: 10, source: 'BnF');
    await loan(await add('En retard'), 'Bibliothèque', DateTime(2020, 1, 1));
    await open(tester, const FamilyView());
    for (final text in ['À rendre', 'Ma pile', 'Mes séries', 'À acheter', 'Prêtés', 'À vendre']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('1 en retard'), findsOneWidget);
    expect(find.text('2 nouveau(x) tome(s)'), findsOneWidget);
    await tester.tap(find.text('À acheter'));
    await settle(tester);
    await tester.tap(find.text('Cycle'));
    await settle(tester);
    expect(find.text('Cycle 3'), findsOneWidget);
    expect(find.text('On ne suit plus cette série'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await tester.tap(find.text('Mes séries'));
    await settle(tester);
    expect(find.text('Série terminée'), findsOneWidget);
    await tester.tap(find.byTooltip('Que faire avec cette série'));
    await settle(tester);
    expect(find.text('Vérifier maintenant'), findsOneWidget);
    await close(tester);
  });

  testWidgets('series only borrowed: said on the card, and the wish list is in the menu', (tester) async {
    final read = await add('Atelier 1');
    await tag(read, 'Atelier', type: TagType.collection, number: 1);
    await loan(read, 'Bibliothèque', null, back: true);
    await db.customStatement("UPDATE books SET status = 'read' WHERE id = ?", [read]);
    await open(tester, const FamilyView());
    await tester.tap(find.text('Mes séries'));
    await settle(tester);
    expect(find.text('Emprunté'), findsOneWidget);
    expect(find.text('Prochain : tome 2, à trouver'), findsOneWidget);
    expect(find.text('Mettre dans À acheter'), findsNothing);
    await tester.tap(find.byTooltip('Que faire avec cette série'));
    await settle(tester);
    expect(find.text('Mettre dans À acheter'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a series of ours keeps its button on the card', (tester) async {
    final read = await add('Cycle 1');
    await tag(read, 'Cycle', type: TagType.collection, number: 1);
    await db.customStatement("UPDATE books SET status = 'read' WHERE id = ?", [read]);
    await open(tester, const FamilyView());
    await tester.tap(find.text('Mes séries'));
    await settle(tester);
    expect(find.text('Emprunté'), findsNothing);
    expect(find.text('Mettre dans À acheter'), findsOneWidget);
    await close(tester);
  });

  testWidgets('volumes missing in the middle are not called new', (tester) async {
    for (final n in [2, 3, 4]) {
      final id = await add('Cycle $n');
      await tag(id, 'Cycle', type: TagType.collection, number: n);
      if (n == 4) continue;
      await tag(id, FamilyLibrary.wishCategory);
      await tag(id, FamilyLibrary.newVolumeCategory);
    }
    await library.setFollow('Cycle', seen: 4, published: 4, source: 'BnF');
    await open(tester, const FamilyView());
    expect(find.textContaining('nouveau(x) tome(s)'), findsNothing);
    await tester.tap(find.text('À acheter'));
    await settle(tester);
    expect(find.text('Tomes 2, 3\nManque à la série'), findsOneWidget);
    await close(tester);
  });

  testWidgets('each author of a record opens their books', (tester) async {
    Future<int> by(String title, String author) => db.bookDao
        .insertBook(BooksCompanion.insert(title: title, author: author, status: ReadingStatus.wantToRead));
    final id = await by('Premier', 'Jean Dupont, Ève Martin');
    await by('Deuxième', 'Eve Martin');
    await by('Troisième', 'Jean Dupont');
    await open(tester, BookDetailView(book: (await db.bookDao.getBook(id))!));
    expect(find.text('Jean Dupont'), findsWidgets);
    await tester.tap(find.text('Ève Martin').first);
    await settle(tester);
    expect(find.byType(AuthorBooksView), findsOneWidget);
    expect(find.text('Premier'), findsOneWidget);
    expect(find.text('Deuxième'), findsOneWidget);
    expect(find.text('Troisième'), findsNothing);
    await close(tester);
  });

  testWidgets('the series of a book is among its details', (tester) async {
    final id = await add('Le premier');
    await tag(id, 'Les îles perdues', type: TagType.collection, number: 1);
    await tag(id, 'Poche', type: TagType.collection);
    await open(tester, BookDetailView(book: (await db.bookDao.getBook(id))!));
    await tester.ensureVisible(find.text('Informations'));
    await tester.tap(find.text('Informations'));
    await settle(tester);
    expect(find.text('Collection / Série'), findsOneWidget);
    expect(find.textContaining('Les îles perdues, tome 1'), findsWidgets);
    expect(find.textContaining('Poche'), findsWidgets);
    await close(tester);
  });

  testWidgets('a series read to the end has the mark of a book that was read', (tester) async {
    for (final (series, read) in [('Finie', 2), ('Entamée', 1)]) {
      for (final n in [1, 2]) {
        final id = await add('$series $n');
        await tag(id, series, type: TagType.collection, number: n);
        if (n <= read) {
          await (db.update(db.books)..where((b) => b.id.equals(id)))
              .write(const BooksCompanion(status: Value(ReadingStatus.read)));
        }
      }
    }
    await open(tester, const LibraryView());
    expect(find.text('2 tomes, tous lus'), findsOneWidget);
    expect(find.text('2 tomes, 1 lus'), findsOneWidget);
    expect(find.descendant(of: find.byType(LibraryBrowser), matching: find.byIcon(Icons.check)), findsOneWidget);
    await close(tester);
  });

  testWidgets('a universe has one card, that opens its series and its other books', (tester) async {
    for (final series in ['Le Triangle secret', 'Le Triangle secret, une série dérivée au nom vraiment très long']) {
      for (var n = 1; n < 3; n++) {
        await tag(await add('$series $n'), series, type: TagType.collection, number: n);
      }
    }
    final alone = await add('Hertz');
    await add('Ailleurs');
    await open(tester, const LibraryView());
    expect(find.text('2 tomes'), findsNWidgets(2));
    await close(tester, keep: true);

    final data = await library.load();
    await library.setUniverse('Le Triangle secret', [for (final s in data.series) s.volumes[1]!.single.book.id, alone]);
    await open(tester, const LibraryView());
    expect(find.text('2 séries, 1 livre'), findsOneWidget);
    expect(find.text('2 tomes'), findsNothing);
    expect(find.text('Hertz'), findsNothing);
    expect(find.text('Ailleurs'), findsOneWidget);
    await tester.tap(find.text('2 séries, 1 livre'));
    await settle(tester);
    expect(find.text('2 tomes'), findsNWidgets(2));
    expect(find.text('Hertz'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await settle(tester);
    expect(find.text('Modifier l\'univers'), findsOneWidget);
    await tester.tap(find.text('Défaire'));
    await settle(tester);
    expect(find.byType(UniverseBooksView), findsNothing);
    expect(find.text('2 séries, 1 livre'), findsNothing);
    expect(find.text('Hertz'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await settle(tester);
    expect(find.text('2 séries, 1 livre'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a series is put in a universe from its menu, a book from its record', (tester) async {
    for (var n = 1; n < 3; n++) {
      await tag(await add('Tome $n'), 'INRI', type: TagType.collection, number: n);
    }
    final alone = (await db.bookDao.getBook(await add('Hertz')))!;
    await open(tester, const SeriesBooksView(name: 'INRI'));
    await tester.tap(find.byType(SeriesMenu));
    await settle(tester);
    await tester.tap(find.text('Ranger dans un univers'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Le Triangle secret');
    await tester.pump();
    await tester.tap(find.text('Ranger'));
    await settle(tester);
    expect(find.textContaining('dès qu\'il y a une deuxième série'), findsOneWidget);
    await close(tester, keep: true);

    await open(tester, BookDetailView(book: alone));
    await tester.tap(find.byIcon(Icons.more_vert));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Ranger dans un univers'), 100, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Ranger dans un univers'));
    await settle(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Le Triangle secret'));
    await tester.pump();
    await tester.tap(find.text('Ranger'));
    await settle(tester);
    expect(find.text('Rangé dans Le Triangle secret'), findsOneWidget);
    expect((await library.load()).universes.length, 3);
    await close(tester);
  });

  testWidgets('books read by year: undated ones do not crush the years', (tester) async {
    Future<void> read(String title, DateTime? at) async {
      final id = await add(title);
      await (db.update(db.books)..where((b) => b.id.equals(id)))
          .write(BooksCompanion(status: const Value(ReadingStatus.read), finishedAt: Value(at)));
    }

    for (var i = 0; i < 40; i++) {
      await read('Ancien $i', null);
    }
    const tile = Scaffold(body: SizedBox(height: 300, child: ReadByYearTile(size: StatWidgetSize.s2x2)));
    await open(tester, tile);
    expect(find.byType(BarChart), findsNothing);
    await read('Un', DateTime(2025, 3, 1));
    for (var i = 0; i < 7; i++) {
      await read('Récent $i', DateTime(2026, 3, 1));
    }
    await open(tester, tile);
    final data = tester.widget<BarChart>(find.byType(BarChart)).data;
    expect([for (final g in data.barGroups) g.barRods.single.toY], [1, 7]);
    expect(data.maxY, 8);
    expect(find.text('sans date'), findsNothing);
    expect(find.text('2026'), findsOneWidget);
    await close(tester);
  });

  BggService catalogue() => BggService('x', pause: Duration.zero, client: MockClient((request) async => http.Response(
      request.url.path.endsWith('search')
          ? '<items><item type="boardgame" id="13"><name type="alternate" value="Les Colons"/></item>'
              '<item type="boardgame" id="14"><name type="primary" value="Les Colons de la Lune"/></item></items>'
          : '<items><item type="boardgame" id="13"><name type="primary" value="Settlers"/>'
              '<name type="alternate" value="Les Colons"/><yearpublished value="1995"/><minplayers value="3"/><maxplayers value="4"/>'
              '<link type="boardgamedesigner" id="1" value="Klaus Exemple"/></item></items>',
      200, headers: {'content-type': 'text/xml; charset=utf-8'})));

  Future<void> answer(WidgetTester tester) async {
    // One turn for each request that follows another.
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await settle(tester);
    }
  }

  testWidgets('a game is searched by its name, then added', (tester) async {
    await open(tester,
        Builder(builder: (context) => TextButton(onPressed: () => AddBookModal.show(context), child: const Text('menu'))),
        bgg: catalogue());
    await tester.tap(find.text('menu'));
    await settle(tester);
    await tester.ensureVisible(find.text('Autres façons d\'ajouter'));
    await tester.tap(find.text('Autres façons d\'ajouter'));
    await settle(tester);
    await tester.ensureVisible(find.text('Rechercher un jeu'));
    await tester.tap(find.text('Rechercher un jeu'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'colons');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await answer(tester);
    expect(find.text('Les Colons de la Lune'), findsOneWidget);
    await tester.tap(find.text('Les Colons (1995)'));
    await answer(tester);
    expect(find.text('Nouveau jeu'), findsOneWidget);
    expect(find.text('Les Colons'), findsOneWidget);
    expect(find.text('Klaus Exemple'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Enregistrer'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await settle(tester);
    final item = (await tester.runAsync(library.load))!.items.single;
    expect((item.isGame, item.book.title, item.game.bggId, item.game.maxPlayers), (true, 'Les Colons', 13, 4));
    await close(tester);
  });

  testWidgets('a game we have, found by its name in the game library, says so', (tester) async {
    // Kept under another of its names.
    final id = await add('Settlers');
    await tag(id, FamilyLibrary.gameCategory);
    await open(tester, const GamesView(), bgg: catalogue());
    await tester.tap(find.byTooltip('Chercher'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Les Colons');
    await settle(tester);
    await tester.tap(find.text('Chercher ce jeu pour l\'ajouter'));
    await settle(tester);
    await answer(tester);
    await tester.tap(find.text('Les Colons (1995)'));
    await answer(tester);
    expect(find.text('Vous l\'avez déjà'), findsOneWidget);
    await close(tester);
  });

  testWidgets('without a token, the name typed is still added by hand', (tester) async {
    await open(tester, Builder(
        builder: (context) =>
            TextButton(onPressed: () => addGameByName(Navigator.of(context)), child: const Text('go'))));
    await tester.tap(find.text('go'));
    await settle(tester);
    expect(find.textContaining('token BoardGameGeek'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Jeu maison');
    await settle(tester);
    await tester.tap(find.text('Ajouter à la main'));
    await answer(tester);
    expect(find.text('Nouveau jeu'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Jeu maison'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the More page opens', (tester) async {
    await open(tester, const MoreView());
    for (final text in ['Je l\'ai déjà ?', 'Étagères', 'Statistiques', 'Réglages', 'Corbeille']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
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
    for (final text in ['Ajouter un livre ou un jeu', 'Ajouter', 'Emprunter', 'Prêter', 'Rendre']) {
      expect(find.text(text), findsOneWidget);
    }
    await tester.ensureVisible(find.text('Autres façons d\'ajouter'));
    await tester.tap(find.text('Autres façons d\'ajouter'));
    await settle(tester);
    expect(find.text('Ajouter des tomes'), findsOneWidget);
    expect(find.text('Plusieurs à la suite'), findsNothing);
    await open(tester, const SettingsView());
    expect(find.text('Corbeille'), findsOneWidget);
    expect(find.text('Feuilles de scores'), findsNothing);
    await tester.ensureVisible(find.text('Avancé'));
    await tester.tap(find.text('Avancé'));
    await settle(tester);
    expect(find.text('Goodreads'), findsOneWidget);
    expect(find.text('Accès à tous les fichiers'), findsNothing);
    expect(find.byIcon(Icons.bug_report_outlined), findsNothing);
    await close(tester);
  });

  group('several volumes from one scan', () {
    AddOutcome? outcome;
    Future<void> scan(WidgetTester tester, {String? series, int? number, String code = '9782723425674', bool found = true, List<String> cycles = const ['Cycle']}) async {
      outcome = null;
      await open(
          tester,
          Builder(
              builder: (context) => TextButton(
                  onPressed: () async => outcome = await Navigator.push<AddOutcome>(
                      context,
                      MaterialPageRoute(
                          builder: (_) => AddItemView(
                              code: code,
                              volumes: (_, {publisher, author}) async => {
                                    for (final name in cycles)
                                      name: {
                                        for (var n = 1; n <= 7; n++)
                                          n: [BookSearchResult(title: '$name $n', authors: const [], source: 'BnF', seriesNumber: n)]
                                      }
                                  },
                              lookup: (code) async => (
                                    book: !found
                                        ? null
                                        : BookSearchResult(
                                            title: 'Le mensonge',
                                            authors: const ['Anna Morel'],
                                            isbn: code,
                                            source: 'BnF',
                                            series: series,
                                            seriesNumber: number),
                                    game: null,
                                    failed: false
                                  )))),
                  child: const Text('scan'))));
      await tester.tap(find.text('scan'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await settle(tester);
    }

    Finder field(String label) => find.widgetWithText(TextField, label);
    Future<void> type(WidgetTester tester, String label, String text) async {
      await tester.ensureVisible(field(label));
      await tester.enterText(field(label), text);
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> press(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() async {
        await tester.tap(find.text(text));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settle(tester);
    }

    Future<SeriesInfo> stored(WidgetTester tester) async =>
        (await tester.runAsync(() => library.load()))!.series.single;

    testWidgets('the series is asked at once when the catalogues do not know it', (tester) async {
      await tester.runAsync(() => library.addVolumes('Le Triangle', author: 'B', from: 2, to: 2, read: false, wish: true));
      await scan(tester);
      expect(field('Série (facultatif)'), findsOneWidget);
      expect(field('Du tome'), findsOneWidget);
      await type(tester, 'Série (facultatif)', 'triangle');
      await press(tester, 'Le Triangle');
      await type(tester, 'Du tome', '1');
      expect(find.text('Enregistrer'), findsOneWidget);
      await type(tester, 'au tome', '4');
      await press(tester, 'Enregistrer 4 livre(s)');
      expect(find.text('Indique quel tome tu as scanné.'), findsOneWidget);
      await type(tester, 'Tome que tu as scanné', '2');
      await press(tester, 'Enregistrer 4 livre(s)');
      expect((outcome!.several!.series, outcome!.several!.count), ('Le Triangle', 4));
      final series = await stored(tester);
      expect(series.owned, {1, 2, 3, 4});
      // The one on the wish list was used again.
      expect(series.volumes[2]!.single.book.isbn, '9782723425674');
      await close(tester);
    });

    testWidgets('alone, a typed number finds the volume of the wish list', (tester) async {
      await tester.runAsync(() => library.addVolumes('Cycle', author: 'B', from: 2, to: 2, read: false, wish: true));
      // What the catalogues say is written later, by live queries.
      await scan(tester, found: false);
      await type(tester, 'Titre', 'Le mensonge');
      await type(tester, 'Série (facultatif)', 'Cycle');
      await type(tester, 'Du tome', '2');
      await press(tester, 'Enregistrer');
      final series = await stored(tester);
      expect(outcome!.several, isNull);
      expect(series.owned, {2});
      expect(series.volumes[2]!.single.book.title, 'Le mensonge');
      await close(tester);
    });

    testWidgets('the whole series, or volumes ticked one by one', (tester) async {
      await scan(tester, series: 'Cycle', number: 2);
      await press(tester, 'Toute la série');
      expect(find.text('Enregistrer 7 livre(s)'), findsOneWidget);
      expect(find.text('Cadeau surprise'), findsNothing);
      await press(tester, 'Choisir un par un');
      await press(tester, 'Tout décocher');
      for (final n in [1, 2, 5]) {
        await press(tester, 'Tome $n');
      }
      await press(tester, 'Choisir 3 tome(s)');
      expect(find.text('Tomes 1, 2, 5'), findsOneWidget);
      await press(tester, 'Enregistrer 3 livre(s)');
      expect((await stored(tester)).owned, {1, 2, 5});
      await close(tester);
    });

    testWidgets('a volume we have still offers the others', (tester) async {
      await tester.runAsync(() => library.addVolumes('Cycle', author: 'B', from: 2, to: 2, read: false));
      await scan(tester, series: 'Cycle', number: 2);
      expect(find.text('Vous l\'avez déjà'), findsOneWidget);
      await press(tester, 'Ajouter d\'autres tomes');
      await type(tester, 'Du tome', '1');
      await type(tester, 'au tome', '3');
      await press(tester, 'Enregistrer 2 livre(s)');
      final series = await stored(tester);
      expect(series.owned, {1, 2, 3});
      expect(series.volumes[2], hasLength(1));
      await close(tester);
    });

    testWidgets('two cycles with the same numbers: asks which one', (tester) async {
      await scan(tester, cycles: ['Paradis', 'Paradis, psaume 2']);
      await press(tester, 'Coffret');
      await type(tester, 'Série (facultatif)', 'Paradis');
      await type(tester, 'Du tome', '1');
      await type(tester, 'au tome', '2');
      await press(tester, 'Enregistrer 2 livre(s)');
      expect(find.text('Quel cycle ?'), findsOneWidget);
      expect(outcome, isNull);
      await press(tester, 'Annuler');
      expect(outcome, isNull);
      await press(tester, 'Enregistrer 2 livre(s)');
      await press(tester, 'Paradis, psaume 2');
      expect(outcome!.several!.series, 'Paradis, psaume 2');
      expect(outcome!.several!.records![1]!.title, 'Paradis, psaume 2 1');
      expect((await stored(tester)).owned, {1, 2});
      await close(tester);
    });

    testWidgets('a box set: its volumes, other books, and its barcode known again', (tester) async {
      await scan(tester, series: 'Cycle', number: 9);
      await press(tester, 'Coffret');
      await press(tester, 'Enregistrer 0 livre(s)');
      expect(find.text('Indique les livres du coffret.'), findsOneWidget);
      await type(tester, 'Du tome', '1');
      await type(tester, 'au tome', '2');
      await press(tester, 'Taper un titre');
      await tester.enterText(field('Titre'), 'Le carnet');
      await tester.pump(const Duration(milliseconds: 100));
      await press(tester, 'Ajouter');
      await press(tester, 'Enregistrer 3 livre(s)');
      final items = (await tester.runAsync(() => library.load()))!.items;
      expect({for (final i in items) i.book.title}, {'Cycle, tome 1', 'Cycle, tome 2', 'Le carnet'});
      expect(items.every((i) => i.book.isbn == null && i.isOwned), isTrue);
      await scan(tester);
      expect(find.text('Vous avez déjà ce coffret'), findsOneWidget);
      expect(find.textContaining('Le carnet'), findsOneWidget);
      await close(tester);
    });
  });

  testWidgets('adding volumes by hand starts from the last choice', (tester) async {
    await open(
        tester, Builder(builder: (context) => TextButton(onPressed: () => addVolumes(Navigator.of(context)), child: const Text('go'))));
    bool selected(String label) => tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label)).selected;
    await tester.tap(find.text('go'));
    await settle(tester);
    expect(selected('Empruntés, rendus'), isTrue);
    await tester.tap(find.text('Annuler'));
    await settle(tester);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(volumeSourceKey, 'home');
    await tester.tap(find.text('go'));
    await settle(tester);
    expect(selected('À la maison'), isTrue);
    await close(tester);
  });

  testWidgets('scanning a game: an expansion says at once of which game', (tester) async {
    for (final title in ['Azul', 'Zoo']) {
      await tag(await add(title), FamilyLibrary.gameCategory);
    }
    await open(tester, AddItemView(code: '3558380000000', lookup: (_) async => (book: null, game: null, failed: false)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Zoo : les pandas');
    await tester.ensureVisible(find.text('Extension'));
    await tester.tap(find.text('Extension'));
    await settle(tester);
    // The one with the same name comes first.
    expect(tester.getTopLeft(find.text('Zoo')).dy, lessThan(tester.getTopLeft(find.text('Azul')).dy));
    await tester.tap(find.text('Zoo'));
    await settle(tester);
    expect(find.text('Extension de Zoo'), findsOneWidget);
    await tester.ensureVisible(find.text('Enregistrer'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Enregistrer'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await settle(tester);
    final items = (await tester.runAsync(() => library.load()))!.items;
    expect(items.firstWhere((i) => i.book.title == 'Zoo : les pandas').extensionOf, 'Zoo');
    await close(tester);
  });
}
