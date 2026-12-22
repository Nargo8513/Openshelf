import 'dart:io';
import 'package:flutter/material.dart';
import '../../../services/database.dart';
import '../../../widgets/book_cover.dart';

class BookHeader extends StatelessWidget {
  final Book book;

  /// What else to know at first sight, under the author.
  final List<Widget> lines;
  const BookHeader({super.key, required this.book, this.lines = const []});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Hero(
            tag: 'book-cover-${book.id}',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: book.coverPath != null
                  ? Container(
                width: 100,
                height: 150,
                color: theme.colorScheme.surfaceContainerHighest,
                child: AdaptiveCoverImage(
                  image: FileImage(File(book.coverPath!)),
                  width: 100,
                  height: 150,
                ),
              )
                  : const CoverPlaceholder(width: 100, height: 150),
            ),
          ),
          const SizedBox(width: 16),
          // Titles and Author
          Expanded(
            child: TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 600),
              tween: Tween(begin: 0.0, end: 1.0),
              curve: Curves.easeOut,
              builder: (context, value, child) {
                return Transform.translate(
                  offset: Offset(20 * (1 - value), 0),
                  child: Opacity(
                    opacity: value,
                    child: child,
                  ),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    book.title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Serif',
                    ),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (book.subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      book.subtitle!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.outline,
                        fontStyle: FontStyle.italic,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    book.author,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  ...lines,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CoverPlaceholder extends StatelessWidget {
  final double width;
  final double height;

  const CoverPlaceholder({
    super.key,
    this.width = 90,
    this.height = 130,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      color: colorScheme.surfaceContainerHighest,
      child: Icon(
        Icons.menu_book,
        color: colorScheme.outline,
      ),
    );
  }
}
