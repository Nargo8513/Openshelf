import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../controllers/family_sync_controller.dart';
import '../../../models/extensions/reading_status_ext.dart';
import '../../../widgets/section_header.dart';
import '../../settings/sections/family_section.dart' show familyText;

/// Reading status and rating given by the other family members.
class FamilyOpinions extends ConsumerWidget {
  final int bookId;
  const FamilyOpinions({super.key, required this.bookId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opinions = ref.watch(familyOpinionsProvider(bookId)).value ?? const [];
    if (opinions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(label: familyText(context, 'En famille', 'Family')),
          for (final o in opinions)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Icon(o.status.icon, size: 20, color: o.status.color),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${o.name} : ${o.status.label(context)}')),
                  if (o.rating case final rating? when rating > 0) ...[
                    Text(rating == rating.roundToDouble() ? '${rating.round()}' : '$rating'),
                    const Icon(Icons.star_rounded, size: 20, color: Colors.amber),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
