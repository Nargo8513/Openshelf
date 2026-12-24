import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'webdav_client.dart';

/// Keeps the shared files in a private Supabase Storage bucket. Used when a
/// family member cannot reach the WebDAV folder. See tool/supabase-famille.sql.
class SupabaseStore implements FamilyStore {
  static const bucket = 'livres';
  static const _timeout = Duration(seconds: 30);
  static const _page = 1000;

  final Uri project;
  final String apiKey;
  final String user;
  final String password;
  final http.Client _client;
  String? _token;

  SupabaseStore(this.project,
      {required this.apiKey, required this.user, required this.password, http.Client? client})
      : _client = client ?? http.Client();

  @override
  void close() => _client.close();

  Future<http.Response> _send(String method, List<String> path,
      {List<int>? body, Map<String, String>? headers, Map<String, String>? query, bool signedIn = true}) async {
    if (signedIn) _token ??= await _signIn();
    final request = http.Request(method, project.replace(pathSegments: path, queryParameters: query))
      ..followRedirects = false
      ..headers['apikey'] = apiKey;
    if (signedIn) request.headers['Authorization'] = 'Bearer $_token';
    if (headers != null) request.headers.addAll(headers);
    if (body != null) request.bodyBytes = body;
    try {
      final response = await _client.send(request).timeout(_timeout);
      return await http.Response.fromStream(response).timeout(_timeout);
    } on TimeoutException {
      throw const SyncException(SyncProblem.network);
    } on Exception catch (e) {
      throw SyncException(SyncProblem.network, '$e');
    }
  }

  Never _fail(http.Response response) => throw SyncException(
        switch (response.statusCode) {
          400 || 403 || 404 => SyncProblem.folder,
          401 => SyncProblem.credentials,
          _ => SyncProblem.server,
        },
        'HTTP ${response.statusCode}',
      );

  Future<String> _signIn() async {
    final response = await _send('POST', ['auth', 'v1', 'token'],
        query: {'grant_type': 'password'},
        headers: {'Content-Type': 'application/json'},
        body: utf8.encode(jsonEncode({'email': user, 'password': password})),
        signedIn: false);
    if (response.statusCode == 400 || response.statusCode == 401) {
      throw const SyncException(SyncProblem.credentials);
    }
    if (response.statusCode != 200) _fail(response);
    final token = (jsonDecode(response.body) as Map)['access_token'];
    if (token is! String) throw const SyncException(SyncProblem.server, 'access_token');
    return token;
  }

  @override
  Future<Set<String>> list() async => (await versions()).keys.toSet();

  @override
  Future<Map<String, String?>> versions() async {
    final names = <String, String?>{};
    for (var offset = 0;; offset += _page) {
      final response = await _send('POST', ['storage', 'v1', 'object', 'list', bucket],
          headers: {'Content-Type': 'application/json'},
          body: utf8.encode(jsonEncode({
            'prefix': '',
            'limit': _page,
            'offset': offset,
            'sortBy': {'column': 'name', 'order': 'asc'},
          })));
      if (response.statusCode != 200) _fail(response);
      final entries = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      for (final entry in entries.cast<Map<String, Object?>>()) {
        final tag = (entry['metadata'] as Map?)?['eTag'];
        names[entry['name'] as String] = tag == null ? null : '$tag|${entry['updated_at']}';
      }
      if (entries.length < _page) return names;
    }
  }

  @override
  Future<Uint8List?> get(String name) async {
    final response = await _send('GET', ['storage', 'v1', 'object', 'authenticated', bucket, name],
        // Avoids an older copy kept by the delivery network.
        query: {'t': '${DateTime.now().millisecondsSinceEpoch}'});
    if (response.statusCode == 400 || response.statusCode == 404) return null;
    if (response.statusCode != 200) _fail(response);
    return response.bodyBytes;
  }

  @override
  Future<void> put(String name, List<int> bytes, {required String contentType}) async {
    final response = await _send('POST', ['storage', 'v1', 'object', bucket, name],
        body: bytes, headers: {'Content-Type': contentType, 'x-upsert': 'true', 'cache-control': 'max-age=0'});
    if (response.statusCode != 200) _fail(response);
  }

  @override
  Future<void> delete(String name) async {
    final response = await _send('DELETE', ['storage', 'v1', 'object', bucket, name]);
    if (response.statusCode != 200 && response.statusCode != 404) _fail(response);
  }
}
