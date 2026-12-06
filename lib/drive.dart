import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'models.dart';
import 'storage.dart';

class DriveException implements Exception {
  final int code;
  final String message;
  DriveException(this.code, this.message);
  @override
  String toString() => message;
}

class RemoteFile {
  final String id;
  final int modified;
  final Map<String, String> props;
  RemoteFile(this.id, this.modified, [this.props = const {}]);
}

/// Minimal Google Drive v3 REST client (same calls as the Android app).
class DriveApi {
  final http.Client client;
  final String base;
  final String uploadBase;
  DriveApi({http.Client? client, this.base = 'https://www.googleapis.com/drive/v3', this.uploadBase = 'https://www.googleapis.com/upload/drive/v3'})
      : client = client ?? http.Client();

  Map<String, String> _h(String? token, [Map<String, String>? extra]) => {
        if (token != null) 'Authorization': 'Bearer $token',
        ...?extra,
      };

  Uri _u(String url, String? key) {
    var u = url;
    if (key != null && key.isNotEmpty) u += '${u.contains('?') ? '&' : '?'}key=${Uri.encodeQueryComponent(key)}';
    return Uri.parse(u);
  }

  http.Response _check(http.Response r, String what) {
    if (r.statusCode < 200 || r.statusCode >= 300) {
      final body = r.body.length > 300 ? r.body.substring(0, 300) : r.body;
      throw DriveException(r.statusCode, 'Drive $what failed (${r.statusCode}): $body');
    }
    return r;
  }

  Map _json(http.Response r) => jsonDecode(utf8.decode(r.bodyBytes)) as Map;

  static int parseTime(String? s) => DateTime.tryParse(s ?? '')?.millisecondsSinceEpoch ?? 0;

  Future<String> findOrCreateFolder(String token, [String name = 'KL Cooking']) async {
    final q = "mimeType='application/vnd.google-apps.folder' and name='$name' and trashed=false";
    final r = _check(await client.get(Uri.parse('$base/files?q=${Uri.encodeQueryComponent(q)}&fields=files(id)&pageSize=10'), headers: _h(token)), 'GET');
    final files = _json(r)['files'] as List?;
    if (files != null && files.isNotEmpty) return '${(files.first as Map)['id']}';
    final meta = jsonEncode({'name': name, 'mimeType': 'application/vnd.google-apps.folder'});
    final c = _check(
        await client.post(Uri.parse('$base/files?fields=id'), headers: _h(token, {'Content-Type': 'application/json; charset=UTF-8'}), body: meta),
        'POST');
    return '${_json(c)['id']}';
  }

  Future<List<RemoteFile>> listRecipes(String token, String folderId) async {
    final out = <RemoteFile>[];
    String? page;
    final q = "'$folderId' in parents and trashed=false and appProperties has { key='kind' and value='recipe' }";
    do {
      var url = '$base/files?q=${Uri.encodeQueryComponent(q)}&fields=${Uri.encodeQueryComponent('nextPageToken,files(id,modifiedTime,appProperties)')}&pageSize=200';
      if (page != null) url += '&pageToken=${Uri.encodeQueryComponent(page)}';
      final o = _json(_check(await client.get(Uri.parse(url), headers: _h(token)), 'GET'));
      for (final f in (o['files'] as List? ?? const [])) {
        final m = f as Map;
        final props = <String, String>{};
        (m['appProperties'] as Map?)?.forEach((k, v) => props['$k'] = '$v');
        out.add(RemoteFile('${m['id']}', parseTime(m['modifiedTime'] as String?), props));
      }
      page = o['nextPageToken'] as String?;
    } while (page != null);
    return out;
  }

  Future<http.Response> _multipart(String method, String url, String token, Map meta, String mime, List<int> bytes) async {
    const boundary = 'klcooking_boundary_7d3f';
    final head = utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${jsonEncode(meta)}\r\n--$boundary\r\nContent-Type: $mime\r\n\r\n');
    final tail = utf8.encode('\r\n--$boundary--');
    final req = http.Request(method, Uri.parse(url))
      ..headers.addAll(_h(token, {'Content-Type': 'multipart/related; boundary=$boundary'}))
      ..bodyBytes = [...head, ...bytes, ...tail];
    return http.Response.fromStream(await client.send(req));
  }

  Future<RemoteFile> createFile(String token, String folderId, String name, String mime, List<int> bytes, Map<String, String> props) async {
    final meta = {'name': name, 'parents': [folderId], 'appProperties': props};
    final r = _check(await _multipart('POST', '$uploadBase/files?uploadType=multipart&fields=${Uri.encodeQueryComponent('id,modifiedTime')}', token, meta, mime, bytes), 'POST');
    final o = _json(r);
    return RemoteFile('${o['id']}', parseTime(o['modifiedTime'] as String?));
  }

  Future<RemoteFile> updateFile(String token, String id, String mime, List<int> bytes, Map<String, String> props) async {
    final r = _check(
        await _multipart('PATCH', '$uploadBase/files/$id?uploadType=multipart&fields=${Uri.encodeQueryComponent('id,modifiedTime')}', token, {'appProperties': props}, mime, bytes),
        'PATCH');
    final o = _json(r);
    return RemoteFile('${o['id']}', parseTime(o['modifiedTime'] as String?));
  }

  Future<List<int>> download(String id, {String? token, String? key}) async {
    final r = _check(await client.get(_u('$base/files/$id?alt=media', token == null ? key : null), headers: _h(token)), 'GET');
    return r.bodyBytes;
  }

  Future<void> makePublic(String token, String id) async {
    _check(
        await client.post(Uri.parse('$base/files/$id/permissions'),
            headers: _h(token, {'Content-Type': 'application/json; charset=UTF-8'}), body: jsonEncode({'role': 'reader', 'type': 'anyone'})),
        'POST');
  }

  Future<void> unshare(String token, String id) async {
    final r = await client.delete(Uri.parse('$base/files/$id/permissions/anyoneWithLink'), headers: _h(token));
    if (r.statusCode != 404) _check(r, 'DELETE');
  }

  Future<void> delete(String token, String id) async {
    _check(await client.delete(Uri.parse('$base/files/$id'), headers: _h(token)), 'DELETE');
  }
}

String truncUtf8(String s, int maxBytes) {
  var out = s;
  while (utf8.encode(out).length > maxBytes && out.isNotEmpty) {
    out = out.substring(0, out.length - 1);
  }
  return out;
}

/// Push local changes to Drive, then pull remote changes. Same algorithm as the Android SyncEngine.
class SyncEngine {
  final DriveApi api;
  final LocalData data;
  final int Function() now;
  SyncEngine(this.api, this.data, {int Function()? now}) : now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  Future<String> _folder(String token) async {
    final f = data.state().folderId;
    if (f != null) return f;
    final id = await api.findOrCreateFolder(token);
    data.setFolder(id);
    return id;
  }

  Future<({int pushed, int pulled, int removed})> sync(String token) async {
    final folder = await _folder(token);

    for (final d in data.state().deleted.toList()) {
      try {
        await api.delete(token, d);
      } on DriveException catch (e) {
        if (e.code != 404) rethrow;
      }
      data.removeDeleted(d);
    }

    var pushed = 0;
    for (final id in data.state().dirty.toList()) {
      final r = data.load(id);
      if (r == null) {
        data.clearDirty(id);
        continue;
      }
      await _push(token, folder, r);
      pushed++;
    }

    final remote = await api.listRecipes(token, folder);
    final remoteIds = remote.map((e) => e.id).toSet();
    final locals = data.loadAll();
    final dirty = data.state().dirty;
    var pulled = 0;
    for (final rf in remote) {
      Recipe? local;
      for (final l in locals) {
        if (l.driveId == rf.id) local = l;
      }
      if (local == null || (rf.modified > local.remoteMod && !dirty.contains(local.id))) {
        final bytes = await api.download(rf.id, token: token);
        final parsed = Recipe.fromJson(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
        data.save(parsed.copyWith(driveId: rf.id, remoteMod: rf.modified), markDirty: false);
        pulled++;
      }
    }
    var removed = 0;
    for (final l in locals) {
      if (l.driveId != null && !remoteIds.contains(l.driveId) && !dirty.contains(l.id)) {
        data.deleteLocalOnly(l.id);
        removed++;
      }
    }
    return (pushed: pushed, pulled: pulled, removed: removed);
  }

  Future<Photo?> _up(String token, String folder, Recipe r0, Photo? p) async {
    if (p == null || p.d != null) return p;
    final f = data.photoFile(p.u);
    if (!f.existsSync()) return p;
    final remote = await api.createFile(token, folder, 'photo_${p.u}.jpg', 'image/jpeg', f.readAsBytesSync(), {'kind': 'photo', 'u': p.u});
    if (r0.shared) await api.makePublic(token, remote.id);
    return p.copyWith(d: remote.id);
  }

  Future<Recipe> _push(String token, String folder, Recipe r0) async {
    final cover = await _up(token, folder, r0, r0.cover);
    final steps = <StepItem>[];
    for (final s in r0.steps) {
      steps.add(s.photo == null ? s : s.copyWith(photo: await _up(token, folder, r0, s.photo)));
    }
    final r = r0.copyWith(cover: cover, steps: steps);
    final bytes = utf8.encode(jsonEncode(r.toJson()));
    final props = {'kind': 'recipe', 'title': truncUtf8(r.title, 80)};
    final name = 'recipe_${r.id}.json';

    RemoteFile? res;
    if (r.driveId != null) {
      try {
        res = await api.updateFile(token, r.driveId!, 'application/json', bytes, props);
      } on DriveException catch (e) {
        if (e.code != 404) rethrow;
      }
    }
    if (res == null) {
      res = await api.createFile(token, folder, name, 'application/json', bytes, props);
      if (r.shared) await api.makePublic(token, res.id);
    }
    final saved = r.copyWith(driveId: res.id, remoteMod: res.modified);
    data.save(saved, markDirty: false);
    data.clearDirty(r.id);
    return saved;
  }

  Future<Recipe> setShared(String token, String recipeId, bool on) async {
    final folder = await _folder(token);
    final r0 = data.load(recipeId);
    if (r0 == null) throw StateError('Recipe not found');
    final r1 = r0.copyWith(shared: on, updated: now());
    data.save(r1, markDirty: true);
    final r = await _push(token, folder, r1);
    final ids = <String>{
      if (r.driveId != null) r.driveId!,
      if (r.cover?.d != null) r.cover!.d!,
      for (final s in r.steps) if (s.photo?.d != null) s.photo!.d!,
    };
    for (final id in ids) {
      if (on) {
        await api.makePublic(token, id);
      } else {
        await api.unshare(token, id);
      }
    }
    return r;
  }
}

String friendlyError(Object e) {
  if (e is DriveException) {
    if (e.code == 401) return 'Google needs you to sign in again.';
    if (e.code == 403 && e.message.contains('accessNotConfigured')) return "The Google Drive API isn't turned on in your Google Cloud project.";
    if (e.code == 403) return 'Google refused access. Check the Drive permission and try again.';
    return 'Google Drive said error ${e.code}.';
  }
  if (e is SocketException) return 'No connection. Check your internet and try again.';
  return e.toString().replaceFirst('Exception: ', '').replaceFirst('Bad state: ', '');
}
