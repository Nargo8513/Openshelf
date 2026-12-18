import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../services/family_library.dart';
import '../../widgets/books_list_or_grid.dart';
import '../settings/sections/family_section.dart' show familyText;

/// Automatic shelves: read by me, by each other member, and by everyone.
class ReadByShelves extends ConsumerWidget {
  const ReadByShelves({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(familyDataProvider).value;
    if (data == null) return const SizedBox.shrink();
    final me = ref.watch(familySyncProvider.select((s) => s.config?.name)) ?? familyText(context, 'moi', 'me');
    String by(String name) => familyText(context, 'Lu par $name', 'Read by $name');
    final shelves = [
      (by(me), const _ReadFilter.me()),
      for (final member in data.members) (by(member), _ReadFilter.member(member)),
      if (data.members.isNotEmpty)
        (
          data.members.length == 1
              ? familyText(context, 'Lu par les deux', 'Read by both')
              : familyText(context, 'Lu par tous', 'Read by everyone'),
          const _ReadFilter.everyone()
        ),
    ];
    return SizedBox(
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          for (final (name, filter) in shelves)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: const Icon(Icons.check, size: 18),
                label: Text('$name (${filter.apply(data).length})'),
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _ReadByView(name, filter))),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReadFilter {
  final String? member;
  final bool all;
  const _ReadFilter.me()
      : member = null,
        all = false;
  const _ReadFilter.member(String this.member) : all = false;
  const _ReadFilter.everyone()
      : member = null,
        all = true;

  List<FamilyItem> apply(FamilyData data) => [
        for (final item in data.items)
          if (!item.isGame &&
              (all
                  ? item.readByMe && data.members.every(item.readByOthers.contains)
                  : member == null
                      ? item.readByMe
                      : item.readByOthers.contains(member)))
            item,
      ]..sort((a, b) => a.book.title.toLowerCase().compareTo(b.book.title.toLowerCase()));
}

class _ReadByView extends ConsumerWidget {
  final String name;
  final _ReadFilter filter;
  const _ReadByView(this.name, this.filter);

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: Text(name)),
        body: BooksListOrGrid(
          booksAsync: ref.watch(familyDataProvider).whenData((d) => [for (final i in filter.apply(d)) i.book]),
          onLongPress: (_) {},
        ),
      );
}
