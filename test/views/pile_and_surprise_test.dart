import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/theme/app_theme.dart';
import 'package:openshelf/controllers/database_provider.dart';
import 'package:openshelf/controllers/family_sync_controller.dart';
import 'package:openshelf/controllers/shared_prefs_provider.dart';
import 'package:openshelf/l10n/app_localizations.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/family_library.dart';
import 'package:openshelf/services/family_parcels.dart';
import 'package:openshelf/services/family_sync_service.dart';
import 'package:openshelf/views/book_detail/book_detail_view.dart';
import 'package:openshelf/views/family/add_scan_view.dart';
import 'package:openshelf/views/family/games_view.dart';
import 'package:openshelf/views/family/library_browser.dart';
import 'package:openshelf/views/family/more_view.dart';
import 'package:openshelf/views/family/parcel_view.dart';
import 'package:openshelf/views/family/pile_shelf.dart';
import 'package:openshelf/views/library/library_view.dart';
import 'package:openshelf/widgets/book_cover.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sharing is on, and nothing goes out.
class _Shared extends FamilySyncController {
  int syncs = 0;
  @override
  FamilySyncState build() => FamilySyncState(
      config: const FamilySyncConfig(name: 'Papa', folder: 'https://a.ch/', user: 'u', password: 'p', deviceId: 'd'),
      lastSuccess: DateTime.now());
  @override
  Future<void> sync({bool acceptDeletions = false}) async => syncs++;
}

/// On a narrow phone, in French: nothing may overflow.
void main() {
  late AppDatabase db;
  late _Shared shared;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(NativeDatabase.memory());
  });

  Future<int> add(String title, {String? cover}) => db.bookDao.insertBook(BooksCompanion.insert(
      title: title, author: 'Autrice au nom plutôt long', status: ReadingStatus.wantToRead, coverPath: Value(cover)));
  // Written directly: live queries never end under the fake clock.
  Future<void> pile(int id, int day) async {
    await FamilyLibrary.createTables(db);
    await db.customStatement('INSERT INTO family_pile (book_id, added, origin, mark, active) VALUES (?, ?, ?, -1, 1)',
        [id, DateTime(2026, 1, day).millisecondsSinceEpoch, '']);
  }

  Future<void> parcel(DateTime at, {bool teaser = true}) async {
    await FamilyParcels.createTables(db);
    final content = FamilyParcels.pack({
      'uid': 'u1',
      'shared': {
        'title': 'Le Grand Jeu',
        'author': 'Ann Dupont',
        'tags': [
          {'name': FamilyLibrary.gameCategory}
        ],
        'game': {'min_players': 2, 'max_players': 5, 'minutes': 45, 'age': 10},
      },
    }, null);
    await db.customStatement('INSERT INTO family_parcels (uid, sender, opens, teaser, sum, data) VALUES (?, ?, ?, ?, ?, ?)',
        ['u1', 'Ann', at.millisecondsSinceEpoch, teaser ? 1 : 0, content.sum, Uint8List.fromList(content.bytes)]);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> open(WidgetTester tester, Widget page, {double text = 1}) async {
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
        familySyncProvider.overrideWith(() => shared = _Shared()),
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
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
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

  testWidgets('my pile heads the library, the next book first', (tester) async {
    await pile(await add('Deuxième'), 2);
    await pile(await add('Le premier de la pile, au titre vraiment très long pour un petit écran'), 1);
    for (var i = 3; i < 9; i++) {
      await pile(await add('Livre $i'), i);
    }
    await open(tester, const LibraryView());
    final shelf = find.byType(PileShelf);
    expect(shelf, findsOneWidget);
    expect(find.text('Tout voir (8)'), findsOneWidget);
    expect(find.descendant(of: shelf, matching: find.textContaining('Le premier de la pile')), findsOneWidget);
    expect(tester.getSize(shelf).height, PileShelf.heightOf(tester.element(shelf)));
    await tester.tap(find.text('Ma pile'));
    await settle(tester);
    expect(find.textContaining('1. Le premier'), findsOneWidget);
    expect(find.text('2. Deuxième'), findsOneWidget);
    await close(tester);
  });

  testWidgets('starting the next book takes it off the pile', (tester) async {
    final id = await add('Seul');
    await pile(id, 1);
    await open(tester, const LibraryView());
    await tester.runAsync(() async {
      await tester.tap(find.text('Commencer à lire'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await settle(tester);
    expect((await tester.runAsync(() => db.bookDao.getBook(id)))!.status, ReadingStatus.reading);
    await close(tester);
  });

  testWidgets('without a pile, nothing is added; with large letters, it still fits', (tester) async {
    final id = await add('Un titre assez long pour tenir sur deux lignes');
    await open(tester, const LibraryView());
    expect(find.byType(PileShelf), findsNothing);
    await pile(id, 1);
    await open(tester, const LibraryView(), text: 1.8);
    expect(find.byType(PileShelf), findsOneWidget);
    await close(tester);
  });

  testWidgets('the letters still lead to the right place under the pile', (tester) async {
    for (final letter in 'ABCDEFGHIJKLMNOPQRST'.split('')) {
      await add('$letter livre');
    }
    await pile(await add('Zoé'), 1);
    await open(tester, const LibraryView());
    final rail = tester.getRect(find.byType(LetterRail));
    await tester.tapAt(Offset(rail.center.dx, rail.top + rail.height * 11.5 / 27));
    await settle(tester);
    expect(tester.getTopLeft(find.text('K livre')).dy, greaterThan(0));
    final list = tester.getRect(find.byType(LibraryBrowser));
    expect(tester.getTopLeft(find.text('K').first).dy - list.top, lessThan(40));
    await close(tester);
  });

  testWidgets('a cover is decoded at the size it is shown', (tester) async {
    ImageProvider shown() => tester.widget<AdaptiveCoverImage>(find.byType(AdaptiveCoverImage)).image;
    final path = '${Directory.systemTemp.path}/absent.jpg';
    await open(tester, Center(child: BookCover(coverPath: path, width: 100, height: 150)));
    expect((shown() as ResizeImage).width, 128);
    await open(tester, Center(child: SizedBox(width: 60, height: 90, child: BookCover(coverPath: path))));
    expect((shown() as ResizeImage).width, 128);
    await open(tester, Center(child: SizedBox(width: 40, height: 60, child: BookCover(coverPath: path))));
    expect((shown() as ResizeImage).width, 64);
    await close(tester);
  });

  testWidgets('More says when each phone synced', (tester) async {
    await FamilySyncService.createTables(db);
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1, 9, 30);
    await db.customStatement('INSERT INTO family_seen (name, at) VALUES (?, ?)', ['Ann', yesterday.millisecondsSinceEpoch]);
    await open(tester, const MoreView());
    expect(find.textContaining('Ann : hier à 09:30'), findsOneWidget);
    expect(find.textContaining('Ici : aujourd\'hui à'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a closed parcel: a countdown, and it only shakes', (tester) async {
    await parcel(DateTime.now().add(const Duration(days: 2, hours: 3)));
    await open(tester, const GamesView());
    expect(find.text('Un paquet t\'attend'), findsOneWidget);
    expect(find.text('Le Grand Jeu'), findsNothing);
    await tester.tap(find.byType(ParcelBanner));
    await settle(tester);
    expect(find.textContaining('2 j 0'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.bySemanticsLabel('Le paquet'));
      await settle(tester);
    }
    expect(find.text('Doucement !'), findsOneWidget);
    expect(find.text('Le Grand Jeu'), findsNothing);
    await close(tester);
  });

  testWidgets('on its day: three tears, three clues, then the game', (tester) async {
    await parcel(DateTime.now().subtract(const Duration(minutes: 1)), teaser: false);
    await open(tester, const GamesView());
    await tester.tap(find.text('Un paquet à ouvrir !'));
    await settle(tester);
    final box = find.bySemanticsLabel('Le paquet');
    await tester.tap(box);
    await settle(tester);
    expect(find.text('Ça se joue de 2 à 5.'), findsOneWidget);
    await tester.tap(box);
    await settle(tester);
    expect(find.text('Une partie dure environ 45 minutes.'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(box);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(tester);
    expect(find.text('Le Grand Jeu'), findsOneWidget);
    expect(shared.syncs, 1);
    await tester.ensureVisible(find.text('Super !'));
    await tester.tap(find.text('Super !'));
    await settle(tester);
    expect(find.byType(GamesView), findsOneWidget);
    expect(find.text('Un paquet à ouvrir !'), findsNothing);
    await close(tester);
  });

  testWidgets('wrapping from the record', (tester) async {
    final id = await add('Le Grand Jeu');
    final book = (await db.bookDao.getBook(id))!;
    await open(tester, BookDetailView(book: book));
    await tester.tap(find.byIcon(Icons.more_vert));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Cadeau surprise'), 80, scrollable: find.byType(Scrollable).last);
    await tester.runAsync(() async {
      await tester.tap(find.text('Cadeau surprise'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 150));
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    });
    await settle(tester);
    expect(find.text('Montrer le paquet avant'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Emballer'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await settle(tester);
    final item = (await tester.runAsync(() => FamilyLibrary(db).load()))!.items.single;
    expect((item.isPrivate, item.surprise?.teaser, item.surprise?.at.hour), (true, true, 10));
    expect(find.textContaining('Surprise jusqu\'au'), findsOneWidget);
    await close(tester);
  });

  testWidgets('wrapping while adding: never shared in between', (tester) async {
    await open(tester, AddItemView(code: '3558380000000', lookup: (_) async => (book: null, game: null, failed: false)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Le Grand Jeu');
    await tester.ensureVisible(find.text('Cadeau surprise'));
    await tester.tap(find.text('Cadeau surprise'));
    await settle(tester);
    await tester.tap(find.text('Emballer'));
    await settle(tester);
    expect(find.textContaining('Surprise : '), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Enregistrer'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await settle(tester);
    final item = (await tester.runAsync(() => FamilyLibrary(db).load()))!.items.single;
    expect((item.book.title, item.isGame, item.isPrivate, item.surprise != null), ('Le Grand Jeu', true, true, true));
    await close(tester);
  });
}
