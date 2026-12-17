import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Why a family sync stopped. The UI turns each value into a message.
enum SyncProblem { network, credentials, folder, server, badFile, nameTaken, manyDeletions }

class SyncException implements Exception {
  final SyncProblem problem;
  final String? detail;
  const SyncException(this.problem, [this.detail]);

  @override
  String toString() => 'SyncException(${problem.name}${detail == null ? '' : ': $detail'})';
}

/// The three WebDAV operations the family sync needs, on one flat folder.
class WebDavClient {
  static const _timeout = Duration(seconds: 30);
  static const _maxBytes = 50 * 1024 * 1024;

  final Uri folder;
  final String _authorization;
  final http.Client _client;

  WebDavClient(this.folder, {required String user, required String password, http.Client? client})
      : _authorization = 'Basic ${base64Encode(utf8.encode('$user:$password'))}',
        _client = client ?? http.Client();

  void close() => _client.close();

  Uri _uri(String name) => folder.replace(pathSegments: [
        ...folder.pathSegments.where((s) => s.isNotEmpty),
        name,
      ]);

  Future<http.Response> _send(String method, Uri uri, {List<int>? body, Map<String, String>? headers}) async {
    final request = http.Request(method, uri)
      // A redirect could send the password to another host.
      ..followRedirects = false
      ..headers['Authorization'] = _authorization;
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

  Never _fail(int status) {
    throw SyncException(
      switch (status) {
        401 => SyncProblem.credentials,
        403 || 404 || 405 || 409 => SyncProblem.folder,
        _ => SyncProblem.server,
      },
      'HTTP $status',
    );
  }

  /// Names of the entries in the folder.
  Future<Set<String>> list() async {
    final uri = folder.replace(pathSegments: [...folder.pathSegments.where((s) => s.isNotEmpty), '']);
    final response = await _send('PROPFIND', uri,
        headers: {'Depth': '1', 'Content-Type': 'application/xml; charset=utf-8'},
        body: utf8.encode('<?xml version="1.0"?><propfind xmlns="DAV:"><prop><resourcetype/></prop></propfind>'));
    if (response.statusCode != 207) _fail(response.statusCode);
    final xml = utf8.decode(response.bodyBytes, allowMalformed: true);
    final names = <String>{};
    for (final match in RegExp(r'<(?:[\w-]+:)?href[^>]*>\s*([^<]+?)\s*<').allMatches(xml)) {
      final href = Uri.tryParse(match.group(1)!.replaceAll('&amp;', '&'));
      final segments = href?.pathSegments.where((s) => s.isNotEmpty).toList() ?? const [];
      if (segments.isNotEmpty) names.add(segments.last);
    }
    return names;
  }

  Future<Uint8List?> get(String name) async {
    final response = await _send('GET', _uri(name));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) _fail(response.statusCode);
    if (response.bodyBytes.length > _maxBytes) throw const SyncException(SyncProblem.badFile);
    return response.bodyBytes;
  }

  Future<void> put(String name, List<int> bytes, {required String contentType}) async {
    final response = await _send('PUT', _uri(name), body: bytes, headers: {'Content-Type': contentType});
    if (response.statusCode < 200 || response.statusCode > 299) _fail(response.statusCode);
  }
}
