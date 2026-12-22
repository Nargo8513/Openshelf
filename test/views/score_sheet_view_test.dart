import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/controllers/shared_prefs_provider.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/views/family/score_sheet_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Counts points on a narrow phone, in French: nothing may overflow.
void main() {
  late AppDatabase db;
  CountedPlay? saved;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(NativeDatabase.memory());
    saved = null;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => db.close());

  Future<void> open(WidgetTester tester, String title, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final prefs = await SharedPreferences.getInstance();
    final id = await db.bookDao.insertBook(
        BooksCompanion.insert(title: title, author: 'Auteur', status: ReadingStatus.wantToRead));
    final book = (await db.bookDao.getBook(id))!;
    await tester.pumpWidget(ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('fr')],
        home: Builder(
          builder: (context) => TextButton(
              onPressed: () async => saved = await Navigator.push(
                  context,
                  MaterialPageRoute<CountedPlay>(
                      builder: (_) => ScoreSheetView(
                          book: book, names: const ['Ann', 'Bob', 'Cid'], usual: const {'Ann', 'Bob'}))),
              child: const Text('ouvrir')),
        ),
      ),
    ));
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final title in ['Akropolis', 'Carcassonne', 'Les Aventuriers du Rail : Europe', 'Faraway', 'Naishi', 'Catane']) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('$title: a game from the players to the result, text x$scale', (tester) async {
        await open(tester, title, textScale: scale);
        await tap(tester, find.text('Commencer'));
        await tap(tester, find.text('Suivant'));
        await tap(tester, find.text('Résultat'));
        expect(find.text('Égalité !'), findsOneWidget);
        await tap(tester, find.text('Bob l\'emporte'));
        await tap(tester, find.text('Enregistrer'));
        expect(saved!.players, ['Ann', 'Bob']);
        expect(saved!.winners, ['Bob']);
        expect(saved!.note, 'Ann 0, Bob 0');
      });
    }
  }

  testWidgets('rounds, a negative one, and going back to the sheet after leaving', (tester) async {
    await open(tester, 'Skyjo');
    await tap(tester, find.text('Le plus bas gagne'));
    await tap(tester, find.text('Commencer'));
    await tester.enterText(find.byType(TextField), '12');
    await tap(tester, find.text('Suivant'));
    // Nothing of the first player is left in the field of the second one.
    expect(find.widgetWithText(TextField, '12'), findsNothing);
    await tester.enterText(find.byType(TextField), '5');
    await tap(tester, find.byTooltip('Changer le signe'));
    expect(find.text('-5'), findsWidgets);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(saved, isNull);

    await tap(tester, find.text('ouvrir'));
    expect(find.text('Commencer'), findsNothing);
    expect(find.widgetWithText(TextField, '12'), findsOneWidget);
    await tap(tester, find.text('Résultat'));
    expect(find.text('Bob gagne'), findsOneWidget);
    // Back shows the sheet again, not the record of the game.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Résultat'));
    await tap(tester, find.text('Enregistrer'));
    expect((saved!.winners.single, saved!.note), ('Bob', 'Bob -5, Ann 12'));
  });

  testWidgets('Carcassonne: a city for one player, taken back', (tester) async {
    await open(tester, 'Carcassonne');
    await tap(tester, find.text('Commencer'));
    await tap(tester, find.text('Villes'));
    await tap(tester, find.byTooltip('Plus, nombre'));
    await tap(tester, find.text('Ajouter 4 à Ann'));
    expect(find.text('Ann : +4 (Villes)'), findsOneWidget);
    await tap(tester, find.text('Annuler'));
    expect(find.text('Ann : +4 (Villes)'), findsNothing);
  });

  testWidgets('Naishi: only two players, and the ninja copies somebody', (tester) async {
    await open(tester, 'Naishi');
    await tap(tester, find.text('Cid'));
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Commencer')).onPressed, isNull);
    await tap(tester, find.text('3. Cid'));
    await tap(tester, find.text('Commencer'));
    await tap(tester, find.text('3').first);
    await tap(tester, find.text('Ninja'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Naishi'));
    expect(find.text('12'), findsWidgets);
  });
}
