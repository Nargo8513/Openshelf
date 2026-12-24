import 'package:flutter/material.dart';

/// The search of every screen, opened by the magnifying glass of its header.
class SearchBox extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  /// Buttons after the text; the last one closes the search.
  final List<Widget> actions;
  const SearchBox(
      {super.key,
      required this.controller,
      required this.hint,
      required this.onChanged,
      this.autofocus = true,
      required this.actions});

  /// Behind the field, and behind what the library unfolds under it.
  static BoxDecoration decorationOf(BuildContext context) => BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
      );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          const SizedBox(width: 16),
          Icon(Icons.search, size: 20, color: colors.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: autofocus,
              onChanged: onChanged,
              style: const TextStyle(fontSize: 16),
              // The frame around it is already drawn.
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(fontSize: 16, color: colors.onSurfaceVariant),
                hintMaxLines: 1,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}
