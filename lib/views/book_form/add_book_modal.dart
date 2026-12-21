import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/l10n_extension.dart';
import 'book_form_view.dart';
import '../book_search/book_search_view.dart';
import '../search_history/search_history_view.dart';
import '../family/family_add_flow.dart';
import '../family/here_switch.dart';
import '../family/loan_flow.dart';
import '../settings/sections/family_section.dart' show familyText;

class AddBookModal extends ConsumerWidget {
  const AddBookModal({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const AddBookModal(),
    );
  }

  /// The sheet is closed first: the rest works from the navigator below it.
  static Future<void> _start(BuildContext context, Future<void> Function(NavigatorState) run) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    Navigator.of(context).pop();
    await Future.microtask(() {});
    await run(navigator);
  }

  static Future<void> _open(NavigatorState navigator, Widget page) =>
      navigator.push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              Text(
                context.l10n.addBook,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(familyText(context, 'Rangé : ', 'Kept: ')),
                  const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: HereSwitch())),
                ],
              ),
              const SizedBox(height: 16),

              for (final (icon, title, subtitle, run) in [
                (
                  Icons.qr_code_scanner,
                  t('Ajouter', 'Add'),
                  t('Scanner un livre ou un jeu', 'Scan a book or a game'),
                  scanAndAdd
                ),
                (
                  Icons.local_library_outlined,
                  t('Emprunter', 'Borrow'),
                  t('Toute une pile, avec une seule date de retour', 'A whole pile, with one return date'),
                  scanAndBorrow
                ),
                (
                  Icons.handshake_outlined,
                  t('Prêter', 'Lend'),
                  t('Scanner ce que vous prêtez', 'Scan what you are lending'),
                  scanAndLend
                ),
                (
                  Icons.assignment_return_outlined,
                  t('Rendre', 'Return'),
                  t('Scanner ce que vous rendez ou récupérez', 'Scan what goes back or comes back'),
                  scanAndReturn
                ),
              ])
                _AddOption(icon: icon, title: title, subtitle: subtitle, onTap: () => _start(context, run)),
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 8),
                  title: Text(t('Autres façons d\'ajouter', 'Other ways to add')),
                  children: [
                    for (final (icon, title, subtitle, run) in [
                      (
                        Icons.document_scanner_outlined,
                        t('Plusieurs à la suite', 'Several in a row'),
                        t('Vos livres, avec type et genre choisis une fois', 'Your books, with type and genre chosen once'),
                        scanManyOwn
                      ),
                      (
                        Icons.playlist_add,
                        t('Ajouter des tomes', 'Add volumes'),
                        t('Plusieurs tomes d\'une série d\'un coup', 'Several volumes of a series at once'),
                        (NavigatorState n) => addVolumes(n)
                      ),
                      (
                        Icons.casino_outlined,
                        t('Ajouter un jeu', 'Add a game'),
                        t('Par son nom, sans code-barres', 'By its name, without a barcode'),
                        addGameByHand
                      ),
                      (
                        Icons.search,
                        context.l10n.searchBook,
                        context.l10n.searchBookSubtitle,
                        (NavigatorState n) => _open(n, const BookSearchView())
                      ),
                      (
                        Icons.edit_outlined,
                        context.l10n.addManually,
                        context.l10n.addManuallySubtitle,
                        (NavigatorState n) => openAfterAdd(n, const BookFormView())
                      ),
                      (
                        Icons.history,
                        context.l10n.searchHistoryTitle,
                        context.l10n.searchHistorySubtitle,
                        (NavigatorState n) => _open(n, const SearchHistoryView())
                      ),
                    ])
                      _AddOption(icon: icon, title: title, subtitle: subtitle, onTap: () => _start(context, run)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AddOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: colorScheme.onPrimaryContainer),
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(subtitle),
      trailing: Icon(Icons.chevron_right, color: colorScheme.outline),
      onTap: onTap,
    );
  }
}
