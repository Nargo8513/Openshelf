import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../services/database.dart';
import '../../../l10n/l10n_extension.dart';
import '../../../controllers/read_history_controller.dart';
import '../../../controllers/books_controller.dart';
import '../../../controllers/ownership_controller.dart';
import '../../../widgets/section_header.dart';
import '../../../widgets/tag_chip.dart';
import '../../../models/extensions/book_format_ext.dart';
import '../../../services/family_library.dart';
import '../../../utils/book_classes.dart';
import '../../settings/sections/family_section.dart' show familyText;
import '../../../models/extensions/ownership_status_ext.dart';
import '../../shelves/shelf_books_view.dart';
import '../../../utils/media_progress.dart';
import '../../../controllers/reading_log_controller.dart';

/// Everything there is to know about a book, only where there is something.
class RecordDetails extends ConsumerWidget {
  final Book book;
  final bool game;
  final Function(ReadHistoryData) onLongPressHistory;
  final Function(OwnershipLogData) onLongPressOwnership;
  const RecordDetails({
    super.key,
    required this.book,
    this.game = false,
    required this.onLongPressHistory,
    required this.onLongPressOwnership,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    // "Played" is stored as a read; the plays of a game have their own section.
    final history =
        game ? const <ReadHistoryData>[] : ref.watch(readHistoryProvider(book.id)).value ?? const <ReadHistoryData>[];
    final log = ref.watch(ownershipLogProvider(book.id)).value ?? const <OwnershipLogData>[];
    final logs = ref.watch(bookLogsProvider(book.id)).value ?? const <ReadingLogData>[];
    final tags = [
      for (final t in ref.watch(bookTagsProvider(book.id)).value ?? const <Tag>[])
        if (!FamilyLibrary.isInternal(t.name) && !BookClass.isClass(t.name)) t,
    ];
    final collections = ref.watch(bookCollectionsProvider(book.id)).value ?? const <(Tag, int?)>[];
    final day = DateFormat.yMd(Localizations.localeOf(context).toString());
    final l10n = context.l10n;
    final fields = <(String, String?)>[
      if (!game) (l10n.fieldPublisher, book.publisher),
      (
        game ? 'Collection' : l10n.fieldCollection,
        [
          for (final (tag, number) in collections)
            number == null
                ? tag.name
                : familyText(context, '${tag.name}, tome $number', '${tag.name}, volume $number'),
        ].join('\n')
      ),
      (l10n.fieldYear, book.publishYear?.toString()),
      if (!game && (book.totalPages ?? 0) > 0) (l10n.bookDetailFieldPages, '${book.totalPages}'),
      (game ? familyText(context, 'Code-barres', 'Barcode') : l10n.fieldIsbn, book.isbn),
      (l10n.fieldLanguage, book.language),
      (l10n.fieldTranslator, book.translator),
      (l10n.fieldOriginalTitle, book.originalTitle),
      (l10n.fieldOriginalLanguage, book.originalLanguage),
      if (!game && book.bookFormat != null) (l10n.bookDetailFieldFormat, book.bookFormat.label(context)),
      if (book.copies > 1) (l10n.fieldCopies, '${book.copies}'),
      (l10n.bookDetailFieldAdded, day.format(book.createdAt)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in fields)
          if (value != null && value.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                      width: 116, child: Text(label, style: TextStyle(color: colorScheme.onSurfaceVariant))),
                  Expanded(child: SelectableText(value)),
                ],
              ),
            ),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final tag in tags)
              TagChip(
                  label: tag.name,
                  colorHex: tag.color,
                  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TagBooksView(tag: tag)))),
          ]),
        ],
        if (history.isNotEmpty) ...[
          const SizedBox(height: 20),
            SectionHeader(label: context.l10n.bookDetailReadHistoryTitle),
            const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                ),
                // Without it, the box would hide the ripple of a long press.
                child: Material(type: MaterialType.transparency, child: Column(
                  children: history.asMap().entries.map((entry) {
                    final h = entry.value;
                    final isLast = entry.key == history.length - 1;
                    
                    String dateRange = '';
                    final locale = Localizations.localeOf(context).toString();
                    if (h.startedAt != null) {
                      dateRange = DateFormat.yMd(locale).format(h.startedAt!);
                      if (h.finishedAt != null) {
                        dateRange += ' – ${DateFormat.yMd(locale).format(h.finishedAt!)}';
                      } else {
                        dateRange += ' – ${context.l10n.bookDetailReadOngoing}';
                      }
                    } else {
                      dateRange = '—';
                    }

                    return Column(
                      children: [
                        ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          onLongPress: () => onLongPressHistory(h),
                          title: Text(
                            context.l10n.bookDetailReadNumber(h.readNumber),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                dateRange,
                                style: TextStyle(color: colorScheme.outline, fontSize: 12),
                              ),
                              // Audio and mixed books: how far each medium got in this read.
                              if (book.mediaType != MediaType.reading)
                                _ReadMediaLine(read: h, book: book, logs: logs),
                              if (h.sections != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  h.sections!.join(' • '),
                                  style: TextStyle(
                                    color: colorScheme.onPrimaryContainer.withValues(alpha: 0.8),
                                    fontSize: 11,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          leading: Icon(
                            h.finishedAt != null ? Icons.check_circle_outline : Icons.play_circle_outline,
                            size: 18,
                            color: h.finishedAt != null ? Colors.green : colorScheme.primary,
                          ),
                        ),
                        if (!isLast) Divider(height: 1, indent: 56, color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                      ],
                    );
                  }).toList(),
                )),
              ),
        ],
        if (log.isNotEmpty) ...[
          const SizedBox(height: 20),
          SectionHeader(label: context.l10n.ownershipHistoryTitle),
          const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    children: log.asMap().entries.map((entry) {
                      final item = entry.value;
                      final isLast = entry.key == log.length - 1;
                      final locale = Localizations.localeOf(context).toString();
                      
                      final IconData icon = item.eventType.icon;

                      return Column(
                        children: [
                          ListTile(
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            onLongPress: () => onLongPressOwnership(item),
                            title: Text(
                              item.eventType.label(context),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  DateFormat.yMd(locale).format(item.date),
                                  style: TextStyle(color: colorScheme.outline, fontSize: 12),
                                ),
                                if (item.personName != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    item.personName!,
                                    style: TextStyle(
                                      color: colorScheme.onPrimaryContainer.withValues(alpha: 0.8),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            leading: Icon(icon, size: 18, color: colorScheme.primary),
                          ),
                          if (!isLast) Divider(height: 1, indent: 56, color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                        ],
                      );
                    }).toList(),
                  ),
                ),
        ],
        if (history.isNotEmpty || log.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(familyText(context, 'Appuie longtemps sur une ligne pour la corriger.', 'Long press a line to correct it.'),
                style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }
}

/// One line per read of an audio or mixed book with what each medium
/// actually covered in it: pages read and time listened, not where the
/// pointers ended (in mixed mode each medium resumes where the other one
/// stopped). Overlaps count once, as the start prompt promises; carried-over
/// sections of a partial reread belong to earlier reads.
class _ReadMediaLine extends StatelessWidget {
  final ReadHistoryData read;
  final Book book;
  final List<ReadingLogData> logs;

  const _ReadMediaLine({required this.read, required this.book, required this.logs});

  int _covered(ReadingMedium medium, int pointer) => coveredRuns(
        logs: logs,
        readNumber: read.readNumber,
        medium: medium,
        pointer: pointer,
      ).fold(0, (sum, r) => sum + (r.$2 - r.$1));

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outline;
    final style = TextStyle(color: color, fontSize: 11);
    final pages = book.mediaType == MediaType.both ? _covered(ReadingMedium.text, read.progress) : 0;
    final seconds = _covered(ReadingMedium.audio, read.audioProgress);
    if (pages <= 0 && seconds <= 0) return const SizedBox.shrink();

    Widget part(IconData icon, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 3),
            Text(text, style: style),
          ],
        );

    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        spacing: 10,
        children: [
          if (pages > 0) part(Icons.menu_book_outlined, '$pages ${context.l10n.statsGoalUnitPages}'),
          if (seconds > 0) part(Icons.headphones_outlined, '${formatDuration(seconds)} $durationUnit'),
        ],
      ),
    );
  }
}
