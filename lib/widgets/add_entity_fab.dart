import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/l10n_extension.dart';
import '../views/book_form/add_book_modal.dart';
import '../views/family/add_scan_view.dart' show scanAndAdd;

/// A reusable FloatingActionButton that handles adding books or other entities.
/// Supports a custom [onPressed] to override the default "Add Book" behavior.
/// Includes the consistent animation and styling used across the app.
class AddEntityFab extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool visible;

  const AddEntityFab({
    super.key,
    this.onPressed,
    this.visible = true,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSlide(
      duration: const Duration(milliseconds: 300),
      offset: visible ? Offset.zero : const Offset(0, 2),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 300),
        opacity: visible ? 1.0 : 0.0,
        child: onPressed != null
            ? FloatingActionButton(
                heroTag: null,
                onPressed: () {
                  HapticFeedback.lightImpact();
                  onPressed!();
                },
                child: const Icon(Icons.add),
              )
            // Scanning is by far the most used way to add something.
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FloatingActionButton.small(
                    heroTag: null,
                    tooltip: context.l10n.addBook,
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      _showAddBookModal(context);
                    },
                    child: const Icon(Icons.add),
                  ),
                  const SizedBox(width: 12),
                  FloatingActionButton(
                    heroTag: null,
                    tooltip: context.l10n.scanBarcode,
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      scanAndAdd(Navigator.of(context, rootNavigator: true));
                    },
                    child: const Icon(Icons.qr_code_scanner),
                  ),
                ],
              ),
      ),
    );
  }

  void _showAddBookModal(BuildContext context) {
    AddBookModal.show(context);
  }
}
