import 'package:flutter/material.dart';

class SectionHeader extends StatelessWidget {
  final String label;
  final EdgeInsets padding;

  const SectionHeader({
    super.key,
    required this.label,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    
    return Padding(
      padding: padding,
      child: Text(
        label,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(color: colorScheme.onPrimaryContainer),
      ),
    );
  }
}
