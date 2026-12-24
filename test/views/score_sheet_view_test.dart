import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/theme/app_theme.dart';
import 'package:openshelf/controllers/shared_prefs_provider.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/views/family/score_scenery.dart';
import 'package:openshelf/views/family/score_sheet_view.dart';
import 'package:openshelf/views/family/score_table.dart';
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

  Future<void> open(WidgetTester tester, String title, {double textScale = 1, List<String> names = const ['Ann', 'Bob', 'Cid']}) async {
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
        theme: AppTheme.light(const Color(0xFFF57C00)),
        locale: const Locale('fr'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('fr')],
        home: Builder(
          builder: (context) => TextButton(
              onPressed: () async => saved = await Navigator.push(
                  context,
                  MaterialPageRoute<CountedPlay>(
                      builder: (_) => ScoreSheetView(
                          book: book, names: names, usual: names.length > 3 ? names.toSet() : const {'Ann', 'Bob'}))),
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

  Finder cell(String player, String field) => find.byKey(ValueKey('${const ['Ann', 'Bob', 'Cid'].indexOf(player)} $field'));

  Future<void> type(WidgetTester tester, String player, String field, String text) async {
    await tester.ensureVisible(cell(player, field));
    await tester.enterText(find.descendant(of: cell(player, field), matching: find.byType(TextField)), text);
    await tester.pumpAndSettle();
  }

  for (final title in ['Akropolis', 'Carcassonne', 'Les Aventuriers du Rail : Europe', 'Faraway', 'Naishi',
    'Rummikub', 'Skyjo', 'Flip 7', '6 qui Surprend', 'Dékal', 'Catane']) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('$title: a game from the players to the result, text x$scale', (tester) async {
        await open(tester, title, textScale: scale);
        await tap(tester, find.byTooltip('Rappel des règles'));
        expect(find.text('Rappel des règles'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('Chercher les règles sur le Web'), 300,
            scrollable: find.byType(Scrollable).last);
        await tester.tapAt(const Offset(180, 5));
        await tester.pumpAndSettle();
        await tap(tester, find.text('Commencer'));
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
    await open(tester, 'Uno');
    await tap(tester, find.text('Le plus bas gagne'));
    await tap(tester, find.text('Commencer'));
    await type(tester, 'Ann', 'm0', '12');
    await type(tester, 'Bob', 'm0', '5');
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
    await tap(tester, find.text('Suivant'));
    await tap(tester, find.text('Suivant'));
    await tap(tester, find.text('Ajouter 4 à Ann'));
    expect(find.text('Ann : +4 (Villes)'), findsOneWidget);
    await tap(tester, find.text('Annuler'));
    expect(find.text('Ann : +4 (Villes)'), findsNothing);
  });

  testWidgets('Ticket to Ride: routes are counted one by one during the game', (tester) async {
    await open(tester, 'Les Aventuriers du Rail');
    await tap(tester, find.text('Commencer'));
    expect(find.byType(ScoreTable), findsNothing);
    await tap(tester, find.byTooltip('Plus, routes de 6'));
    await tap(tester, find.byTooltip('Plus, routes de 6'));
    await tap(tester, find.byTooltip('Moins, routes de 6'));
    await tap(tester, find.byTooltip('Plus, routes de 3'));
    expect(find.text('Wagons posés : 9 sur 45'), findsOneWidget);
    await type(tester, 'Ann', 'ok', '12');
    await tap(tester, find.text('Suivant'));
    expect(find.text('Wagons posés : 0 sur 45'), findsOneWidget);
    await tap(tester, find.byTooltip('Plus, routes de 1'));
    await tap(tester, find.text('Résultat'));
    expect(find.text('Ann gagne'), findsOneWidget);
    await tap(tester, find.text('Enregistrer'));
    expect(saved!.note, 'Ann 31, Bob 1');
  });

  testWidgets('Naishi: only two players, and the ninja copies somebody', (tester) async {
    await open(tester, 'Naishi');
    await tap(tester, find.text('Cid'));
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Commencer')).onPressed, isNull);
    await tap(tester, find.text('3. Cid'));
    await tap(tester, find.text('Commencer'));
    // The second player is on the same page.
    await tap(tester, find.bySemanticsLabel(RegExp('Bob, Ligne, 3')));
    await tap(tester, find.text('Ninja'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Naishi'));
    expect(find.text('12'), findsWidgets);
  });

  testWidgets('Akropolis: everybody on the pad, stars times districts', (tester) async {
    await open(tester, 'Akropolis');
    await tap(tester, find.text('Cid'));
    await tap(tester, find.text('Commencer'));
    await type(tester, 'Ann', 'hab*', '3');
    await type(tester, 'Ann', 'hab', '7');
    await type(tester, 'Cid', 'jar*', '6');
    await type(tester, 'Cid', 'jar', '4');
    await type(tester, 'Cid', 'pierres', '2');
    expect(find.text('= 21'), findsOneWidget);
    expect(find.text('= 24'), findsOneWidget);
    expect(find.text('26'), findsOneWidget);
    await tap(tester, find.byTooltip('Rappel des règles'));
    expect(find.text('Places : 5 / 6 / 7 · Quartiers : 18 / 27 / 36'), findsOneWidget);
  });

  testWidgets('many players: the names and the totals slide with the cells', (tester) async {
    final names = [for (var i = 1; i <= 9; i++) 'Joueur $i'];
    await open(tester, 'Skyjo', names: names);
    await tap(tester, find.text('Commencer'));
    final last = find.byKey(const ValueKey('8 m0'));
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    final column = tester.getCenter(last).dx;
    expect(column, lessThan(360));
    expect(tester.getCenter(find.text('Joueur 9')).dx, moreOrLessEquals(column, epsilon: 1));
    await tester.enterText(find.descendant(of: last, matching: find.byType(TextField)), '42');
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('42').last).dx, moreOrLessEquals(column, epsilon: 1));
  });

  testWidgets('the scenery follows the sheet, also when going back to it', (tester) async {
    await open(tester, 'Naishi');
    Type scenery() {
      final background = tester.widget<SceneryBackground>(find.byType(SceneryBackground));
      return background.scenery.painter(const ColorScheme.light()).runtimeType;
    }

    expect(scenery(), JapanPainter);
    await tap(tester, find.byIcon(Icons.arrow_drop_down));
    await tester.tap(find.text('Skyjo').hitTestable());
    await tester.pumpAndSettle();
    expect(scenery(), ColumnsPainter);
    expect(find.widgetWithText(TextField, '100'), findsOneWidget);
    await tap(tester, find.text('Commencer'));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tap(tester, find.text('ouvrir'));
    expect(find.byType(ScoreTable), findsOneWidget);
    expect(scenery(), ColumnsPainter);
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('Tarot with five players, text x$scale', (tester) async {
      await open(tester, 'Tarot', textScale: scale, names: ['Ann', 'Bob', 'Cid', 'Dan', 'Eve']);
      await tap(tester, find.text('Commencer'));
      await tap(tester, find.text('Ajouter une donne'));
      expect(find.text('Choisis le preneur et tape ses points'), findsOneWidget);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Bob').first);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Eve').last);
      await tester.enterText(find.byType(TextField), '45');
      await tester.pumpAndSettle();
      // Guard, one oudler: down 6.
      await tap(tester, find.text('Ajouter : chute de 6, Bob -124'));
      expect(find.text('+62'), findsNWidgets(3));
      expect(find.text('-124'), findsNWidgets(2));
      await tap(tester, find.text('Annuler la dernière donne'));
      expect(find.text('+62'), findsNothing);
    });

    testWidgets('Naishi with Legends and Travellers, text x$scale', (tester) async {
      await open(tester, 'Naishi', textScale: scale);
      await tap(tester, find.text('Avec Légendes et Voyageurs'));
      await tap(tester, find.text('Commencer'));
      await tap(tester, find.text('Naishi\nlégende').last);
      await tap(tester, find.text('Ann : 7'));
      expect(find.text('17'), findsWidgets);
      // There is only one ryokan.
      await tap(tester, find.text('Bob : 4'));
      expect(find.text('17'), findsNothing);
      expect(find.text('10'), findsWidgets);
    });
  }

  testWidgets('Skyjo: a doubled round, and the end of the game', (tester) async {
    await open(tester, 'Skyjo');
    await tap(tester, find.text('Commencer'));
    await type(tester, 'Bob', 'm0', '12');
    await type(tester, 'Ann', 'm0', '50');
    await tap(tester, find.text('×2'));
    expect(find.text('×2 = 100'), findsOneWidget);
    expect(find.textContaining('100 points atteints'), findsOneWidget);
    await tap(tester, find.text('Résultat'));
    expect(find.text('Bob gagne'), findsOneWidget);
    expect(find.text('Ann perd avec 100 points'), findsOneWidget);
  });

  testWidgets('another limit, for a game without a sheet of its own', (tester) async {
    await open(tester, 'Uno');
    await tester.enterText(find.widgetWithText(TextField, 'La partie se termine à'), '30');
    await tap(tester, find.text('Commencer'));
    await type(tester, 'Ann', 'm0', '29');
    expect(find.textContaining('points atteints'), findsNothing);
    await tap(tester, find.text('Nouvelle manche'));
    await type(tester, 'Ann', 'm1', '1');
    expect(find.textContaining('30 points atteints'), findsOneWidget);
  });

  testWidgets('Carcassonne: the fairy, and a ransom only with 3 points', (tester) async {
    await open(tester, 'Carcassonne');
    await tap(tester, find.text('Avec La Tour, Princesse et Dragon'));
    await tap(tester, find.text('Commencer'));
    expect(tester.widget<ActionChip>(find.widgetWithText(ActionChip, 'Bob')).onPressed, isNull);
    await tap(tester, find.text('Évaluation : +3'));
    await tap(tester, find.widgetWithText(ActionChip, 'Bob'));
    expect(find.text('Ann : -3 (Rançons)'), findsOneWidget);
    expect(find.text('Bob : +3 (Rançons)'), findsOneWidget);
  });
}
