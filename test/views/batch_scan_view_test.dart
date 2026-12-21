import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/l10n/app_localizations.dart';
import 'package:openshelf/models/book_search_result.dart';
import 'package:openshelf/views/family/batch_scan_view.dart';

void main() {
  testWidgets('several codes are read in a row, each one once', (tester) async {
    final codes = ['9782070612758', '9782070612758', '9782723489003', '123'];
    List<BatchEntry>? result;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en')],
      home: Builder(
        builder: (context) => TextButton(
          child: const Text('open'),
          onPressed: () async => result = await Navigator.push<List<BatchEntry>>(
            context,
            MaterialPageRoute(
              builder: (_) => BatchScanView(
                title: 'Library',
                done: 'Borrow',
                scan: (_) async => codes.isEmpty ? null : codes.removeAt(0),
                look: (entry) async {
                  if (entry.code.startsWith('978')) {
                    entry.found = BookSearchResult(title: 'Book ${entry.code}', authors: const [], source: '');
                  }
                },
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Book 9782070612758'), findsOneWidget);
    expect(find.text('Book 9782723489003'), findsOneWidget);
    expect(find.text('Unknown: 123'), findsOneWidget);
    await tester.tap(find.text('Borrow (2)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Go on without them'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect([for (final e in result!) e.code], ['9782070612758', '9782723489003']);
  });
}
