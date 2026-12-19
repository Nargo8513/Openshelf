import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/books_controller.dart';
import '../../utils/book_classes.dart';
import '../settings/sections/family_section.dart' show familyText;

/// One type and any number of genres, as chips.
class ClassChips extends ConsumerWidget {
  final BookClass value;
  final ValueChanged<BookClass> onChanged;
  const ClassChips({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final titles = Theme.of(context).textTheme.labelLarge;
    final genres =
        BookClass.genresOf([...?ref.watch(bookMarksProvider).value?.classes.values, value]);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Type', style: titles),
        Wrap(spacing: 6, children: [
          for (final kind in BookClass.kinds)
            ChoiceChip(
              visualDensity: VisualDensity.compact,
              label: Text(kind),
              selected: value.kind == kind,
              onSelected: (on) => onChanged(BookClass(on ? kind : null, value.genres)),
            ),
        ]),
        const SizedBox(height: 8),
        Text('Genre', style: titles),
        Wrap(spacing: 6, children: [
          for (final genre in genres)
            FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text(genre),
              selected: value.genres.contains(genre),
              onSelected: (on) => onChanged(BookClass(
                  value.kind, {...value.genres.where((g) => g != genre), if (on) genre})),
            ),
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.add, size: 18),
            label: Text(familyText(context, 'Nouveau genre', 'New genre')),
            onPressed: () async {
              final typed = await showDialog<String>(context: context, builder: (_) => const _GenreDialog());
              final genre = typed == null ? null : BookClass.newGenre(typed, genres);
              if (genre != null && context.mounted) onChanged(BookClass(value.kind, {...value.genres, genre}));
            },
          ),
        ]),
      ],
    );
  }
}

class _GenreDialog extends StatefulWidget {
  const _GenreDialog();

  @override
  State<_GenreDialog> createState() => _GenreDialogState();
}

class _GenreDialogState extends State<_GenreDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(familyText(context, 'Nouveau genre', 'New genre')),
        content: TextField(
          controller: _name,
          autofocus: true,
          maxLength: 30,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: familyText(context, 'Par exemple : Jardinage', 'For example: Gardening')),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, _name.text), child: Text(familyText(context, 'Ajouter', 'Add'))),
        ],
      );
}

/// What was chosen, and which parts were touched: with several books, the
/// other parts keep their own values.
typedef ClassChoice = ({BookClass value, bool kind, bool genres, bool series});

/// [volumes] is the size of the series the book belongs to, when there is one.
Future<ClassChoice?> askClasses(BuildContext context, BookClass initial, {int volumes = 1}) =>
    showDialog<ClassChoice>(context: context, builder: (_) => _ClassDialog(initial, volumes));

class _ClassDialog extends StatefulWidget {
  final BookClass initial;
  final int volumes;
  const _ClassDialog(this.initial, this.volumes);

  @override
  State<_ClassDialog> createState() => _ClassDialogState();
}

class _ClassDialogState extends State<_ClassDialog> {
  late var _value = widget.initial;
  late var _series = widget.volumes > 1;
  var _kind = false;
  var _genres = false;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(familyText(context, 'Type et genre', 'Type and genre')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClassChips(
                value: _value,
                onChanged: (v) => setState(() {
                  if (v.kind != _value.kind) _kind = true;
                  if (v.genres.length != _value.genres.length) _genres = true;
                  _value = v;
                }),
              ),
              if (widget.volumes > 1)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _series,
                  onChanged: (v) => setState(() => _series = v ?? false),
                  title: Text(familyText(
                      context, 'Toute la série (${widget.volumes} tomes)', 'The whole series (${widget.volumes} volumes)')),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
          FilledButton(
              onPressed: () =>
                  Navigator.pop<ClassChoice>(context, (value: _value, kind: _kind, genres: _genres, series: _series)),
              child: Text(familyText(context, 'Enregistrer', 'Save'))),
        ],
      );
}
