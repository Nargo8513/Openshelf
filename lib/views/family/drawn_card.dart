import 'package:flutter/material.dart';

import '../../services/family_library.dart';
import '../../widgets/book_cover.dart';
import '../book_detail/book_detail_view.dart';

/// The game or the book that was drawn. A touch opens its record.
class DrawnCard extends StatelessWidget {
  final FamilyItem item;
  final List<String> lines;
  final double height;
  const DrawnCard(this.item, {super.key, required this.lines, this.height = 200});

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () =>
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BookDetailView(book: item.book))),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              BookCover(
                  coverPath: item.book.coverPath,
                  coverUrl: item.book.coverUrl,
                  width: item.isGame ? height : height * 2 / 3,
                  height: height,
                  borderRadius: BorderRadius.circular(12)),
              const SizedBox(height: 16),
              Text(item.book.title, style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
              Text(lines.where((s) => s.isNotEmpty).join('\n'), textAlign: TextAlign.center),
            ],
          ),
        ),
      );
}
