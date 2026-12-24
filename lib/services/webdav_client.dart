import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Why a family sync stopped. The UI turns each value into a message.
enum SyncProblem { network, credentials, folder, server, badFile, damagedFile, nameTaken, manyDeletions }

class SyncException implements Exception {
  final SyncProblem problem;
  final String? detail;
  const SyncException(this.problem, [this.detail]);

  @override
  String toString() => 'SyncException(${problem.name}${detail == null ? '' : ': $detail'})';
}

/// The few file operations the family sync needs, on one flat folder.
abstract interface class FamilyStore {
  Future<Set<String>> list();

  /// The same names, each with what changes whenever its content does. Null
  /// when the server says nothing reliable: the file is then read every time.
  Future<Map<String, String?>> versions();

  /// Null when the file does not exist.
  Future<Uint8List?> get(String name);
  Future<void> put(String name, List<int> bytes, {required String contentType});

  /// Only used for the old backups of this phone, the file of its former name
  /// and the covers nobody uses.
  Future<void> delete(String name);
  void close();
}

class WebDavClient implements FamilyStore {
  static const _timeout = Duration(seconds: 30);
  static const _maxBytes = 50 * 1024 * 1024;

  final Uri folder;
  final String _authorization;
  final http.Client _client;

  WebDavClient(this.folder, {required String user, required String password, http.Client? client})
      : _authorization = 'Basic ${base64Encode(utf8.encode('$user:$password'))}',
        _client = client ?? http.Client();

  @override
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

  Future<String> _propfind() async {
    final uri = folder.replace(pathSegments: [...folder.pathSegments.where((s) => s.isNotEmpty), '']);
    final response = await _send('PROPFIND', uri,
        headers: {'Depth': '1', 'Content-Type': 'application/xml; charset=utf-8'},
        body: utf8.encode('<?xml version="1.0"?><propfind xmlns="DAV:"><prop><resourcetype/><getetag/><getlastmodified/><getcontentlength/></prop></propfind>'));
    if (response.statusCode != 207) _fail(response.statusCode);
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  static List<String> _path(String xml) {
    final match = RegExp(r'<(?:[\w-]+:)?href[^>]*>\s*([^<]+?)\s*<').firstMatch(xml);
    final href = match == null ? null : Uri.tryParse(match.group(1)!.replaceAll('&amp;', '&'));
    return href?.pathSegments.where((s) => s.isNotEmpty).toList() ?? const [];
  }

  static Iterable<String> _responses(String xml) =>
      RegExp(r'<(?:[\w-]+:)?response[\s>].*?</(?:[\w-]+:)?response>', dotAll: true).allMatches(xml).map((m) => m.group(0)!);

  /// Names of the entries in the folder.
  @override
  Future<Set<String>> list() async => {
        for (final response in _responses(await _propfind()))
          if (_path(response) case [..., final name]) name,
      };

  /// The date alone is not enough: two changes can happen in one second.
  static String? _version(String response) {
    String? value(String name) =>
        RegExp('<(?:[\\w-]+:)?$name[^>]*>\\s*([^<]+?)\\s*<').firstMatch(response)?.group(1);
    final tag = value('getetag');
    return tag == null ? null : [tag, value('getlastmodified'), value('getcontentlength')].join('|');
  }

  @override
  Future<Map<String, String?>> versions() async => {
        for (final response in _responses(await _propfind()))
          if (_path(response) case [..., final name]) name: _version(response),
      };

  /// Full paths of the folders directly inside this one.
  Future<List<List<String>>> subfolders() async {
    final depth = folder.pathSegments.where((s) => s.isNotEmpty).length;
    final paths = [
      for (final response in _responses(await _propfind()))
        if (RegExp(r'<(?:[\w-]+:)?collection[\s/>]').hasMatch(response)) _path(response),
    ].where((path) => path.length > depth).toList();
    return paths..sort((a, b) => a.last.toLowerCase().compareTo(b.last.toLowerCase()));
  }

  @override
  Future<Uint8List?> get(String name) async {
    final response = await _send('GET', _uri(name));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) _fail(response.statusCode);
    if (response.bodyBytes.length > _maxBytes) throw const SyncException(SyncProblem.badFile);
    return response.bodyBytes;
  }

  @override
  Future<void> put(String name, List<int> bytes, {required String contentType}) async {
    final response = await _send('PUT', _uri(name), body: bytes, headers: {'Content-Type': contentType});
    if (response.statusCode < 200 || response.statusCode > 299) _fail(response.statusCode);
  }

  @override
  Future<void> delete(String name) async {
    final response = await _send('DELETE', _uri(name));
    if (response.statusCode == 404) return;
    if (response.statusCode < 200 || response.statusCode > 299) _fail(response.statusCode);
  }
}
