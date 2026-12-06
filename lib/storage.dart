import 'dart:convert';
import 'dart:io';
import 'models.dart';

/// Offline-first local storage, same layout as the Android app:
///   recipes/ID.json, photos/UUID.jpg, state.json (dirty ids, pending Drive deletes, Drive folder id)
class LocalData {
  final Directory root;
  late final Directory recipesDir = Directory('${root.path}/recipes')..createSync(recursive: true);
  late final Directory photosDir = Directory('${root.path}/photos')..createSync(recursive: true);
  late final File stateFile = File('${root.path}/state.json');

  LocalData(this.root) {
    root.createSync(recursive: true);
  }

  ({Set<String> dirty, Set<String> deleted, String? folderId}) state() {
    try {
      if (!stateFile.existsSync()) return (dirty: <String>{}, deleted: <String>{}, folderId: null);
      final o = jsonDecode(stateFile.readAsStringSync()) as Map;
      Set<String> set(dynamic v) => v is List ? v.map((e) => '$e').toSet() : <String>{};
      final f = o['folderId'];
      return (dirty: set(o['dirty']), deleted: set(o['deleted']), folderId: (f == null || '$f'.isEmpty) ? null : '$f');
    } catch (_) {
      return (dirty: <String>{}, deleted: <String>{}, folderId: null);
    }
  }

  void _writeState(Set<String> dirty, Set<String> deleted, String? folderId) {
    _atomicWrite(stateFile, jsonEncode({'dirty': dirty.toList(), 'deleted': deleted.toList(), 'folderId': folderId}));
  }

  List<Recipe> loadAll() {
    final out = <Recipe>[];
    for (final f in recipesDir.listSync().whereType<File>()) {
      if (!f.path.endsWith('.json')) continue;
      try {
        out.add(Recipe.fromJson(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>));
      } catch (_) {}
    }
    return out;
  }

  Recipe? load(String id) {
    final f = File('${recipesDir.path}/$id.json');
    if (!f.existsSync()) return null;
    try {
      return Recipe.fromJson(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  void save(Recipe r, {required bool markDirty}) {
    _atomicWrite(File('${recipesDir.path}/${r.id}.json'), jsonEncode(r.toJson()));
    if (markDirty) {
      final s = state();
      _writeState({...s.dirty, r.id}, s.deleted, s.folderId);
    }
  }

  /// User deleted a recipe: remove locally and remember to delete it from Drive.
  void delete(String id) {
    final r = load(id);
    final f = File('${recipesDir.path}/$id.json');
    if (f.existsSync()) f.deleteSync();
    final s = state();
    _writeState({...s.dirty}..remove(id), r?.driveId != null ? {...s.deleted, r!.driveId!} : s.deleted, s.folderId);
  }

  /// Recipe vanished from Drive (deleted elsewhere): remove locally only.
  void deleteLocalOnly(String id) {
    final f = File('${recipesDir.path}/$id.json');
    if (f.existsSync()) f.deleteSync();
    final s = state();
    _writeState({...s.dirty}..remove(id), s.deleted, s.folderId);
  }

  void clearDirty(String id) {
    final s = state();
    _writeState({...s.dirty}..remove(id), s.deleted, s.folderId);
  }

  void removeDeleted(String driveId) {
    final s = state();
    _writeState(s.dirty, {...s.deleted}..remove(driveId), s.folderId);
  }

  void setFolder(String? id) {
    final s = state();
    _writeState(s.dirty, s.deleted, id);
  }

  File photoFile(String u) => File('${photosDir.path}/$u.jpg');

  void _atomicWrite(File f, String content) {
    final tmp = File('${f.path}.tmp');
    tmp.writeAsStringSync(content);
    try {
      tmp.renameSync(f.path);
    } catch (_) {
      f.writeAsStringSync(content);
      if (tmp.existsSync()) tmp.deleteSync();
    }
  }
}
