import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/cover_service.dart';
import 'database_provider.dart';

/// Controller for maintenance and specific UI-triggered logic (non-persistence).
class UiTweaksController {
  static Future<int> optimizeImages(WidgetRef ref) async {
    final db = ref.read(databaseProvider);
    return await CoverService.batchCompressAll(db);
  }
}
