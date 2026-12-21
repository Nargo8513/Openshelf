import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/database_provider.dart';
import '../../services/family_trash.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_dialogs.dart';

/// Deleted books, to take back within thirty days.
class TrashView extends ConsumerStatefulWidget {
  const TrashView({super.key});

  @override
  ConsumerState<TrashView> createState() => _TrashViewState();
}

class _TrashViewState extends ConsumerState<TrashView> {
  List<TrashedBook>? _books;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final books = await FamilyTrash.all(ref.read(databaseProvider));
    if (mounted) setState(() => _books = books);
  }

  Future<void> _restore(List<TrashedBook> books) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = familyText(context, 'La fiche n\'a pas pu être remise.', 'The record could not be put back.');
    final done = books.length == 1
        ? familyText(context, '« ${books.single.title} » est de retour', '"${books.single.title}" is back')
        : familyText(context, '${books.length} fiches de retour', '${books.length} records are back');
    try {
      for (final book in books) {
        await FamilyTrash.restore(ref.read(databaseProvider), book.bookId);
      }
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      debugPrint('Restoring failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
    await _load();
  }

  Future<void> _empty() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(familyText(context, 'Vider la corbeille ?', 'Empty the trash?')),
        content: Text(familyText(context, 'Ces ${_books!.length} fiches seront effacées pour de bon sur ce téléphone.',
            'These ${_books!.length} records will be erased for good on this phone.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(familyText(context, 'Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(familyText(context, 'Vider', 'Empty'))),
        ],
      ),
    );
    if (sure != true) return;
    await FamilyTrash.empty(ref.read(databaseProvider));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final books = _books;
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(
        title: Text(familyText(context, 'Corbeille', 'Trash')),
        actions: [
          if (books != null && books.isNotEmpty)
            PopupMenuButton<bool>(
              onSelected: (all) => all ? _restore(books) : _empty(),
              itemBuilder: (context) => [
                PopupMenuItem(value: true, child: Text(familyText(context, 'Tout remettre', 'Put everything back'))),
                PopupMenuItem(value: false, child: Text(familyText(context, 'Vider la corbeille', 'Empty the trash'))),
              ],
            ),
        ],
      ),
      body: books == null
          ? const Center(child: CircularProgressIndicator())
          : books.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                        familyText(context, 'La corbeille est vide. Les fiches supprimées y restent 30 jours.',
                            'The trash is empty. Deleted records stay here for 30 days.'),
                        textAlign: TextAlign.center),
                  ),
                )
              : ListView.builder(
                  itemCount: books.length,
                  itemBuilder: (context, index) {
                    final book = books[index];
                    final day = formatDay(context, book.deletedAt);
                    final left = book.daysLeft(now);
                    return ListTile(
                      title: Text(book.title),
                      subtitle: Text([
                        book.deletedBy == null
                            ? familyText(context, 'Supprimé le $day', 'Deleted on $day')
                            : familyText(context, 'Supprimé par ${book.deletedBy} le $day', 'Deleted by ${book.deletedBy} on $day'),
                        familyText(context, 'encore $left jour(s)', '$left day(s) left'),
                      ].join(' · ')),
                      trailing: TextButton(
                          onPressed: () => _restore([book]), child: Text(familyText(context, 'Remettre', 'Put back'))),
                    );
                  },
                ),
    );
  }
}
