import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/family_sync_service.dart';
import '../services/supabase_store.dart';
import '../services/webdav_client.dart';
import 'database_provider.dart';

class FamilySyncConfig {
  final String name;
  final String folder;
  final String user;
  final String password;
  final String deviceId;

  /// Public key of the Supabase project; null for a WebDAV folder.
  final String? apiKey;
  const FamilySyncConfig(
      {required this.name,
      required this.folder,
      required this.user,
      required this.password,
      required this.deviceId,
      this.apiKey});

  /// Null when the address cannot be used.
  FamilyStore? openStore() {
    final uri = parseFolder(folder);
    if (uri == null) return null;
    final key = apiKey;
    return key == null
        ? WebDavClient(uri, user: user, password: password)
        : SupabaseStore(Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null),
            apiKey: key, user: user, password: password);
  }

  /// Null when the address is not a usable https folder. A number alone is
  /// taken as a kDrive identifier.
  static Uri? parseFolder(String text) {
    if (RegExp(r'^\d+$').hasMatch(text.trim())) return Uri.https('${text.trim()}.connect.kdrive.infomaniak.com', '/');
    final uri = Uri.tryParse(text.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    return Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null, pathSegments: uri.pathSegments);
  }

  Map<String, Object?> toJson() =>
      {'name': name, 'folder': folder, 'user': user, 'password': password, 'deviceId': deviceId, 'apiKey': apiKey};

  factory FamilySyncConfig.fromJson(Map<String, Object?> json) => FamilySyncConfig(
        name: json['name'] as String,
        folder: json['folder'] as String,
        user: json['user'] as String,
        password: json['password'] as String,
        deviceId: json['deviceId'] as String,
        apiKey: json['apiKey'] as String?,
      );
}

class FamilySyncState {
  final FamilySyncConfig? config;
  final bool running;
  final DateTime? lastSuccess;
  final FamilySyncResult? result;
  final SyncException? error;
  const FamilySyncState({this.config, this.running = false, this.lastSuccess, this.result, this.error});
}

final familySyncProvider = NotifierProvider<FamilySyncController, FamilySyncState>(FamilySyncController.new);

/// Opinions of the other members on one book, refreshed after each sync.
final familyOpinionsProvider = FutureProvider.autoDispose.family<List<FamilyOpinion>, int>((ref, bookId) async {
  final active = ref.watch(familySyncProvider.select((s) => s.config != null));
  ref.watch(familySyncProvider.select((s) => s.lastSuccess));
  if (!active) return const [];
  return FamilySyncService.opinionsFor(ref.read(databaseProvider), bookId);
});

/// Runs the family sync when the app opens, when it returns to the foreground
/// and a few seconds after each change.
class FamilySyncController extends Notifier<FamilySyncState> with WidgetsBindingObserver {
  static const _delay = Duration(seconds: 5);

  Timer? _timer;
  StreamSubscription<Object?>? _changes;
  bool _again = false;

  @override
  FamilySyncState build() {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      _timer?.cancel();
      _changes?.cancel();
    });
    unawaited(_load());
    return const FamilySyncState();
  }

  /// Kept out of SharedPreferences, which Android includes in cloud backups.
  Future<File> _file() async => File(p.join((await getApplicationSupportDirectory()).path, 'family_sync.json'));

  /// Kept when sharing is stopped, so turning it on again under the same name
  /// is recognized as the same phone.
  Future<String> _deviceId() async {
    final file = File(p.join((await getApplicationSupportDirectory()).path, 'family_device.txt'));
    if (await file.exists()) {
      final id = (await file.readAsString()).trim();
      if (id.isNotEmpty) return id;
    }
    final id = FamilySyncService.randomId();
    await file.writeAsString(id, flush: true);
    return id;
  }

  Future<void> _load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final config = FamilySyncConfig.fromJson(jsonDecode(await file.readAsString()) as Map<String, Object?>);
      if (!ref.mounted) return;
      // The first version only kept the identifier in the configuration.
      await File(p.join((await getApplicationSupportDirectory()).path, 'family_device.txt'))
          .writeAsString(config.deviceId, flush: true);
      if (!ref.mounted) return;
      state = FamilySyncState(config: config);
      _listen();
      await sync();
    } catch (e) {
      debugPrint('Family sync: configuration unavailable: $e');
    }
  }

  void _listen() {
    _changes?.cancel();
    final db = ref.read(databaseProvider);
    _changes = db
        .tableUpdates(TableUpdateQuery.onAllTables([db.books, db.tags, db.bookTags, db.ownershipLog]))
        .listen((_) => _schedule());
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(_delay, () => unawaited(sync()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && ref.mounted && this.state.config != null) _schedule();
  }

  Future<void> enable({required String name, required String folder, required String user, required String password, String? apiKey}) async {
    final config = FamilySyncConfig(
      name: name.trim(),
      folder: folder.trim(),
      user: user.trim(),
      password: password,
      deviceId: state.config?.deviceId ?? await _deviceId(),
      apiKey: apiKey?.trim(),
    );
    await (await _file()).writeAsString(jsonEncode(config.toJson()), flush: true);
    if (!ref.mounted) return;
    state = FamilySyncState(config: config);
    _listen();
    await sync();
  }

  /// Stops sharing on this phone. Books stay here and on the server.
  Future<void> disable() async {
    _timer?.cancel();
    await _changes?.cancel();
    _changes = null;
    final file = await _file();
    if (await file.exists()) await file.delete();
    if (ref.mounted) state = const FamilySyncState();
  }

  Future<void> sync({bool acceptDeletions = false}) async {
    final config = state.config;
    if (config == null) return;
    if (state.running) {
      _again = true;
      return;
    }
    final store = config.openStore();
    if (store == null) {
      state = FamilySyncState(config: config, error: const SyncException(SyncProblem.folder));
      return;
    }
    final previous = state;
    state = FamilySyncState(config: config, running: true, lastSuccess: previous.lastSuccess, result: previous.result);
    FamilySyncState next;
    try {
      final result = await FamilySyncService(
        db: ref.read(databaseProvider),
        dav: store,
        memberName: config.name,
        deviceId: config.deviceId,
      ).run(acceptDeletions: acceptDeletions);
      next = FamilySyncState(config: config, lastSuccess: DateTime.now(), result: result);
    } catch (e, stack) {
      debugPrint('Family sync failed: $e\n$stack');
      next = FamilySyncState(
        config: config,
        lastSuccess: previous.lastSuccess,
        error: e is SyncException ? e : SyncException(SyncProblem.server, '$e'),
      );
    } finally {
      store.close();
    }
    if (!ref.mounted) return;
    // Sharing was turned off or reconfigured in the meantime.
    state = identical(state.config, config) ? next : FamilySyncState(config: state.config);
    if (_again) {
      _again = false;
      _schedule();
    }
  }
}
