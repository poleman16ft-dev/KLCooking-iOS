import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeFile {
  final String id;
  String name;
  List<int> bytes;
  Map<String, String> props;
  String? parent;
  bool isFolder;
  bool public = false;
  int mod;
  FakeFile(this.id, this.name, this.bytes, this.props, this.parent, this.isFolder, this.mod);
}

/// An in-memory Google Drive for tests (only the calls the app makes).
class FakeDrive {
  final files = <String, FakeFile>{};
  int _n = 0;
  int clock = 1000;
  final log = <String>[];

  MockClient get client => MockClient(_handle);

  FakeFile? byName(String name) {
    for (final f in files.values) {
      if (f.name == name) return f;
    }
    return null;
  }

  http.Response _json(Object o, [int code = 200]) => http.Response(jsonEncode(o), code, headers: {'content-type': 'application/json'});

  String _iso(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

  Future<http.Response> _handle(http.Request r) async {
    final p = r.url.path;
    log.add('${r.method} $p');
    if (!(r.headers['Authorization'] ?? '').startsWith('Bearer ') && r.url.queryParameters['key'] == null) return _json({'error': 'auth'}, 401);

    if (r.method == 'GET' && p == '/drive/v3/files') {
      final q = r.url.queryParameters['q'] ?? '';
      if (q.contains("mimeType='application/vnd.google-apps.folder'")) {
        final m = RegExp(r"name='([^']+)'").firstMatch(q)!.group(1);
        final hits = files.values.where((f) => f.isFolder && f.name == m).map((f) => {'id': f.id}).toList();
        return _json({'files': hits});
      }
      final folder = RegExp(r"'([^']+)' in parents").firstMatch(q)!.group(1);
      final hits = files.values
          .where((f) => f.parent == folder && f.props['kind'] == 'recipe')
          .map((f) => {'id': f.id, 'modifiedTime': _iso(f.mod), 'appProperties': f.props})
          .toList();
      return _json({'files': hits});
    }
    if (r.method == 'POST' && p == '/drive/v3/files') {
      final b = jsonDecode(r.body) as Map;
      final id = 'f${_n++}_padpadpad';
      files[id] = FakeFile(id, b['name'], [], {}, null, true, clock++);
      return _json({'id': id});
    }
    if (p.startsWith('/upload/drive/v3/files')) {
      final boundary = RegExp(r'boundary=(.+)$').firstMatch(r.headers['Content-Type']!)!.group(1)!;
      final body = latin1.decode(r.bodyBytes);
      final parts = body.split('--$boundary').where((e) => e.trim().isNotEmpty && e.trim() != '--').toList();
      final metaPart = parts[0];
      final metaStr = utf8.decode(latin1.encode(metaPart.substring(metaPart.indexOf('\r\n\r\n') + 4).trimRight()));
      final meta = jsonDecode(metaStr) as Map;
      final contentPart = parts[1];
      var content = contentPart.substring(contentPart.indexOf('\r\n\r\n') + 4);
      if (content.endsWith('\r\n')) content = content.substring(0, content.length - 2);
      final bytes = latin1.encode(content);
      final props = {for (final e in (meta['appProperties'] as Map? ?? {}).entries) '${e.key}': '${e.value}'};
      if (r.method == 'POST') {
        final id = 'f${_n++}_padpadpad';
        files[id] = FakeFile(id, meta['name'], bytes, props, (meta['parents'] as List?)?.first, false, clock++);
        return _json({'id': id, 'modifiedTime': _iso(files[id]!.mod)});
      }
      final id = p.split('/').last;
      final f = files[id];
      if (f == null) return _json({'error': 'nf'}, 404);
      f.bytes = bytes;
      f.props = props;
      f.mod = clock++;
      return _json({'id': id, 'modifiedTime': _iso(f.mod)});
    }
    final m = RegExp(r'^/drive/v3/files/([^/]+)(/permissions(/anyoneWithLink)?)?$').firstMatch(p);
    if (m != null) {
      final f = files[m.group(1)];
      if (f == null) return _json({'error': 'nf'}, 404);
      if (m.group(2) != null) {
        if (r.method == 'POST') f.public = true;
        if (r.method == 'DELETE') f.public = false;
        return _json({});
      }
      if (r.method == 'GET') {
        if (r.url.queryParameters['alt'] == 'media') {
          if (!f.public && (r.headers['Authorization'] ?? '').isEmpty) return _json({'error': 'forbidden'}, 403);
          return http.Response.bytes(f.bytes, 200);
        }
      }
      if (r.method == 'DELETE') {
        files.remove(f.id);
        return http.Response('', 204);
      }
    }
    return _json({'error': 'unhandled ${r.method} $p'}, 500);
  }
}
