import 'package:flutter/material.dart';

/// The bar at the top of a sheet that draws its own, like the one of the theme.
class SheetHandle extends StatelessWidget {
  final double below;
  const SheetHandle({super.key, this.below = 16});

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 36,
          height: 4,
          margin: EdgeInsets.only(bottom: below),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      );
}
