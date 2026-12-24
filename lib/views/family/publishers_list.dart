import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/books_controller.dart';
import '../../controllers/display_preferences_controller.dart';
import '../../controllers/family_library_controller.dart';
import '../../services/database.dart';
import '../../utils/text_fold.dart';
import '../../widgets/books_list_or_grid.dart';
import '../../widgets/imprint_placeholder.dart';
import '../../widgets/standard_progress_row.dart';
import '../../widgets/tag_form_dialog.dart';
import '../settings/sections/family_section.dart' show familyText;
import '../../widgets/book_cover.dart';

/// The books of one publisher, whatever the capitals and accents.
class PublisherGroup {
  final String key;

  /// The most frequent spelling, and every other one.
  final String name;
  final Set<String> spellings;
  final List<Book> books;
  const PublisherGroup(this.key, this.name, this.spellings, this.books);

  static List<PublisherGroup> of(Iterable<Book> books) {
    final groups = <String, List<Book>>{};
    for (final book in books) {
      final key = foldText(book.publisher ?? '');
      if (key.isNotEmpty) groups.putIfAbsent(key, () => []).add(book);
    }
    return [
      for (final MapEntry(:key, value: list) in groups.entries)
        () {
          final counts = <String, int>{};
          for (final b in list) {
            counts.update(b.publisher!.trim(), (n) => n + 1, ifAbsent: () => 1);
          }
          final name = counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
          return PublisherGroup(key, name, counts.keys.toSet(), list);
        }(),
    ]..sort((a, b) => a.key.compareTo(b.key));
  }
}

/// Every publisher, filled from the books themselves.
class PublishersList extends ConsumerWidget {
  final ScrollController scrollController;
  const PublishersList({super.key, required this.scrollController});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(libraryBooksProvider).value;
    if (books == null) return const Center(child: CircularProgressIndicator());
    final groups = PublisherGroup.of(books);
    if (groups.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
              familyText(context, 'Aucun éditeur. Cette liste se remplit avec le champ « Éditeur » de vos livres.',
                  'No publisher. This list is filled from the publisher of your books.'),
              textAlign: TextAlign.center),
        ),
      );
    }
    final order = ref.watch(displayPreferencesProvider.select((p) => p.imprintSortOrder));
    final directions = ref.watch(displayPreferencesProvider.select((p) => p.imprintSortDirections));
    groups.sort((a, b) {
      for (final criteria in order) {
        final result = criteria == 'count' ? a.books.length.compareTo(b.books.length) : a.key.compareTo(b.key);
        if (result != 0) return directions[criteria] ?? true ? result : -result;
      }
      return 0;
    });
    final logos = {for (final t in ref.watch(allImprintsProvider).value ?? const <Tag>[]) foldText(t.name): t};
    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      itemCount: groups.length,
      itemBuilder: (context, index) {
        final group = groups[index];
        final read = group.books.where((b) => b.status == ReadingStatus.read).length;
        final logo = logos[group.key]?.imagePath;
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            contentPadding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: logo != null && File(logo).existsSync()
                  ? Image.file(File(logo), width: 48, height: 48, cacheWidth: coverDecodeWidth(context, 48), fit: BoxFit.cover)
                  : ImprintPlaceholder(size: 48, iconSize: 22, name: group.name),
            ),
            title: Text(group.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: StandardProgressRow(
                  readCount: read, totalCount: group.books.length, progress: read / group.books.length),
            ),
            trailing: PopupMenuButton<bool>(
              onSelected: (merge) async {
                if (!merge) {
                  final tag = logos[group.key];
                  await showTagFormDialog(context, ref,
                      existing: tag,
                      initialName: group.name,
                      title: familyText(context, 'Logo de l\'éditeur', 'Logo of the publisher'),
                      type: TagType.imprint);
                  return;
                }
                final name = await showDialog<String>(
                    context: context,
                    builder: (_) => _MergeDialog(group, [for (final g in groups) if (g.key != group.key) g.name]));
                if (name != null) await ref.read(familyLibraryProvider).renamePublisher(group.spellings, name);
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                    value: true, child: Text(familyText(context, 'Renommer ou fusionner', 'Rename or merge'))),
                PopupMenuItem(value: false, child: Text(familyText(context, 'Choisir un logo', 'Choose a logo'))),
              ],
            ),
            onTap: () =>
                Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _PublisherView(group.key, group.name))),
          ),
        );
      },
    );
  }
}

class _PublisherView extends ConsumerWidget {
  final String publisher;
  final String name;
  const _PublisherView(this.publisher, this.name);

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: Text(name)),
        body: BooksListOrGrid(
          booksAsync: ref.watch(libraryBooksProvider).whenData(
              (books) => [for (final b in books) if (foldText(b.publisher ?? '') == publisher) b]),
          onLongPress: (_) {},
        ),
      );
}

/// A new name, or the one of another publisher to put both together.
class _MergeDialog extends StatefulWidget {
  final PublisherGroup group;
  final List<String> others;
  const _MergeDialog(this.group, this.others);

  @override
  State<_MergeDialog> createState() => _MergeDialogState();
}

class _MergeDialogState extends State<_MergeDialog> {
  late final _name = TextEditingController(text: widget.group.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final typed = foldText(_name.text);
    final shown = [
      for (final name in widget.others)
        if (typed == widget.group.key || foldText(name).contains(typed)) name,
    ];
    return AlertDialog(
      title: Text(familyText(context, 'Renommer ou fusionner', 'Rename or merge')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: familyText(context, 'Nom', 'Name')),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Text(familyText(context, 'Ou touche l\'éditeur avec lequel le réunir :', 'Or tap the publisher to merge it with:')),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final name in shown)
                    ListTile(dense: true, title: Text(name), onTap: () => Navigator.pop(context, name)),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
        FilledButton(
            onPressed: typed.isEmpty ? null : () => Navigator.pop(context, _name.text.trim()),
            child: Text(familyText(context, 'Renommer', 'Rename'))),
      ],
    );
  }
}
