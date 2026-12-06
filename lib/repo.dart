import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'auth.dart';
import 'drive.dart';
import 'import/cookbook.dart';
import 'import/recipe_import.dart';
import 'import/sheet_recipe.dart';
import 'models.dart';
import 'storage.dart';

class Imported {
  final ParsedRecipe parsed;
  final Photo? cover;
  final bool fromLink;
  final List<Photo?> stepPhotos;
  Imported(this.parsed, {this.cover, this.fromLink = false, this.stepPhotos = const []});
}

class CookbookResult {
  final int added, skipped;
  CookbookResult(this.added, this.skipped);
}

String _uuid() {
  final r = DateTime.now().microsecondsSinceEpoch;
  final rnd = List.generate(16, (i) => ((r >> (i % 8)) ^ (i * 2654435761) ^ DateTime.now().microsecondsSinceEpoch) & 0xff);
  rnd[6] = (rnd[6] & 0x0f) | 0x40;
  rnd[8] = (rnd[8] & 0x3f) | 0x80;
  String h(int a, int b) => rnd.sublist(a, b).map((e) => e.toRadixString(16).padLeft(2, '0')).join();
  return '${h(0, 4)}-${h(4, 6)}-${h(6, 8)}-${h(8, 10)}-${h(10, 16)}';
}

/// Everything the screens need: local recipes, photos, Drive sync, sharing, imports.
class Repo extends ChangeNotifier {
  final LocalData data;
  final TokenSource tokens;
  final SharedPreferences prefs;
  final http.Client web;
  late final DriveApi api = DriveApi(client: web);
  late final SyncEngine engine = SyncEngine(api, data);

  List<Recipe> recipes = [];
  bool syncing = false;
  String? syncError;
  int lastSync = 0;

  Repo(this.data, this.tokens, this.prefs, {http.Client? web}) : web = web ?? http.Client() {
    lastSync = prefs.getInt('lastSync') ?? 0;
    _reload();
  }

  bool get connected => prefs.getBool('connected') ?? false;
  String get webBase => prefs.getString('webBase') ?? '';
  set webBase(String v) {
    prefs.setString('webBase', v.trim());
    notifyListeners();
  }

  String get apiKey => prefs.getString('apiKey') ?? '';
  set apiKey(String v) {
    prefs.setString('apiKey', v.trim());
    notifyListeners();
  }

  void _reload() {
    recipes = data.loadAll()..sort((a, b) => b.updated.compareTo(a.updated));
    notifyListeners();
  }

  Recipe? recipe(String id) {
    for (final r in recipes) {
      if (r.id == id) return r;
    }
    return null;
  }

  String newId() => _uuid();

  Future<void> save(Recipe r) async {
    data.save(r.copyWith(updated: DateTime.now().millisecondsSinceEpoch), markDirty: true);
    _reload();
  }

  Future<void> delete(String id) async {
    data.delete(id);
    _reload();
  }

  /// Adds every recipe in a cookbook file. A recipe whose name is already here is skipped, so importing twice is safe.
  Future<CookbookResult> importCookbook(String json) async {
    final items = Cookbook.parse(json, newId);
    final have = recipes.map((e) => e.title.trim().toLowerCase()).toSet();
    var added = 0, skipped = 0;
    for (final r in items) {
      if (!have.add(r.title.trim().toLowerCase())) {
        skipped++;
        continue;
      }
      data.save(r.copyWith(updated: DateTime.now().millisecondsSinceEpoch), markDirty: true);
      added++;
    }
    _reload();
    return CookbookResult(added, skipped);
  }

  String exportCookbook() => Cookbook.export(recipes);

  // ---------------------------------------------------------------- Drive sync

  Future<String?> syncNow({required bool interactive}) async {
    if (syncing) return null;
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      if (!tokens.available) throw StateError('Google sign-in is not set up in this build. See Settings, Setup guide.');
      var t = await tokens.token([driveScope], interactive: interactive);
      if (t == null) {
        if (interactive) throw StateError('Google Drive access was not granted.');
        return null;
      }
      if (interactive) await prefs.setBool('connected', true);
      try {
        await engine.sync(t);
      } on DriveException catch (e) {
        if (e.code != 401) rethrow;
        t = await tokens.token([driveScope], interactive: interactive) ?? (throw e);
        await engine.sync(t);
      }
      _reload();
      lastSync = DateTime.now().millisecondsSinceEpoch;
      await prefs.setInt('lastSync', lastSync);
      return null;
    } catch (e) {
      final m = friendlyError(e);
      syncError = m;
      return interactive ? m : null;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    await tokens.signOut();
    await prefs.setBool('connected', false);
    notifyListeners();
  }

  // ---------------------------------------------------------------- sharing

  String shareUrl(Recipe r) {
    final b = webBase.trim();
    final base = b.endsWith('/') ? b : '$b/';
    return '$base#r=${r.driveId}';
  }

  Future<String> share(String id) async {
    if (webBase.isEmpty) throw StateError('Set your web address in Settings first (see the setup guide).');
    final t = await tokens.token([driveScope], interactive: true);
    if (t == null) throw StateError('Google Drive access was not granted.');
    await prefs.setBool('connected', true);
    try {
      final r = await engine.setShared(t, id, true);
      _reload();
      return shareUrl(r);
    } catch (e) {
      throw StateError(friendlyError(e));
    }
  }

  Future<void> unshare(String id) async {
    final t = await tokens.token([driveScope], interactive: true);
    if (t == null) throw StateError('Google Drive access was not granted.');
    try {
      await engine.setShared(t, id, false);
    } catch (e) {
      throw StateError(friendlyError(e));
    }
    _reload();
  }

  static String? parseShareId(String input) {
    final m = RegExp(r'#r=([A-Za-z0-9_-]{10,})').firstMatch(input) ?? RegExp(r'[?&]r=([A-Za-z0-9_-]{10,})').firstMatch(input);
    if (m != null) return m.group(1);
    final t = input.trim();
    return RegExp(r'^[A-Za-z0-9_-]{20,}$').hasMatch(t) ? t : null;
  }

  Future<Recipe> fetchShared(String input) async {
    final id = parseShareId(input);
    if (id == null) throw ArgumentError("That doesn't look like a KL Cooking link.");
    if (apiKey.isEmpty) throw StateError('Add your Google API key in the Setup guide to open shared recipes.');
    try {
      final bytes = await api.download(id, key: apiKey);
      return Recipe.fromJson(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
    } on DriveException catch (e) {
      throw StateError(e.code == 404 || e.code == 403 ? "Couldn't open that recipe. It may not be shared any more." : friendlyError(e));
    }
  }

  Future<String> importShared(Recipe r) async {
    Future<Photo?> copy(Photo? p) async {
      if (p?.d == null) return null;
      try {
        final bytes = await api.download(p!.d!, key: apiKey);
        final u = _uuid();
        data.photoFile(u).writeAsBytesSync(bytes);
        return Photo(u, n: p.n);
      } catch (_) {
        return null;
      }
    }

    final cover = await copy(r.cover);
    final steps = <StepItem>[];
    for (final s in r.steps) {
      steps.add(StepItem(s.text, timerSec: s.timerSec, photo: await copy(s.photo)));
    }
    final id = newId();
    await save(Recipe(
      id: id,
      title: r.title,
      description: r.description,
      servings: r.servings,
      prepMin: r.prepMin,
      cookMin: r.cookMin,
      tags: r.tags,
      cover: cover,
      ingredients: r.ingredients,
      steps: steps,
    ));
    return id;
  }

  // ---------------------------------------------------------------- importing

  static const _ua = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1';
  Map<String, String> get _browser => {'User-Agent': _ua, 'Accept': 'text/html,application/xhtml+xml,image/*;q=0.8,*/*;q=0.5'};

  /// Pasted text or a link -> what we found (nothing is saved or applied yet).
  Future<Imported> lookupRecipe(String text) async {
    final url = RecipeImport.extractUrl(text);
    if (url != null) return SheetLinks.isSheetsLink(url) ? _importFromSheet(url) : _importFromUrl(url);
    final p = RecipeImport.parseText(text);
    if (p.ingredients.isEmpty && p.steps.isEmpty) {
      throw StateError("Couldn't find ingredients or steps in that text. Make sure you pasted the whole recipe.");
    }
    return Imported(p);
  }

  Future<Imported> _importFromSheet(String link) async {
    final id = SheetLinks.sheetId(link)!;
    final gid = SheetRecipe.gid(link);
    List<List<String>>? rows;
    try {
      final r = await web.get(Uri.parse(SheetLinks.exportUrl(id, gid: gid)), headers: _browser);
      if (r.statusCode >= 200 && r.statusCode < 300 && !r.body.trimLeft().startsWith('<')) rows = SheetLinks.parseCsv(utf8.decode(r.bodyBytes));
    } on SocketException {
      rows = null;
    }
    if (rows == null) {
      String? t;
      try {
        t = await tokens.token([sheetsScope], interactive: true);
      } catch (_) {
        t = null;
      }
      if (t == null) {
        throw StateError("Couldn't open that sheet. Share it as \"Anyone with the link\" (Viewer), or sign in with Google "
            '(Settings, Setup guide) so the app can read your own sheets. You can also copy the cells and paste them as text.');
      }
      rows = await _readGrid(t, link);
    }
    if (SheetRecipe.isSetupSheet(rows)) {
      throw StateError('That looks like a setup sheet, not a recipe.');
    }
    final parsed = SheetRecipe.parse(rows);
    if (parsed == null) {
      throw StateError("Couldn't find a recipe in that sheet. Put \"Ingredients\" and \"Steps\" as column headings (or as heading cells), "
          'with one ingredient or step per cell below.');
    }
    final base = link.split('#').first;
    var d = '${parsed.description.trim()}\n\nSource: $base'.trim();
    if (d.length > 1200) d = d.substring(0, 1200);
    return Imported(parsed.copyWith(description: d, sourceUrl: base), fromLink: true);
  }

  Future<List<List<String>>> _readGrid(String token, String link) async {
    final id = SheetLinks.sheetId(link)!;
    Future<Map> call(String url) async {
      final r = await web.get(Uri.parse(url), headers: {'Authorization': 'Bearer $token'});
      if (r.statusCode < 200 || r.statusCode >= 300) {
        throw StateError(r.statusCode == 401
            ? 'Google needs you to sign in again.'
            : r.statusCode == 403 && r.body.contains('accessNotConfigured')
                ? "The Google Sheets API isn't turned on in your Google Cloud project."
                : "Couldn't open that sheet. Is it in the Google account you signed in with?");
      }
      return jsonDecode(utf8.decode(r.bodyBytes)) as Map;
    }

    final meta = await call('https://sheets.googleapis.com/v4/spreadsheets/$id?fields=${Uri.encodeQueryComponent('sheets.properties(sheetId,title)')}');
    final wanted = SheetRecipe.gid(link);
    String? title;
    for (final s in (meta['sheets'] as List? ?? const [])) {
      final p = (s as Map)['properties'] as Map?;
      if (p == null) continue;
      title ??= '${p['title']}';
      if (wanted != null && '${p['sheetId']}' == wanted) {
        title = '${p['title']}';
        break;
      }
    }
    final range = (title == null || title.isEmpty) ? 'A1:Z500' : "'${title.replaceAll("'", "''")}'!A1:Z500";
    final o = await call('https://sheets.googleapis.com/v4/spreadsheets/$id/values/${Uri.encodeComponent(range)}?majorDimension=ROWS');
    return [
      for (final r in (o['values'] as List? ?? const [])) [for (final c in (r as List)) '$c']
    ];
  }

  Future<Imported> _importFromUrl(String url) async {
    const fallback = ' Copy the recipe text from the page and paste that instead.';
    String html;
    try {
      final r = await web.get(Uri.parse(url), headers: _browser);
      if (r.statusCode < 200 || r.statusCode >= 300) throw StateError("That site wouldn't open the recipe (error ${r.statusCode}).$fallback");
      html = utf8.decode(r.bodyBytes, allowMalformed: true);
      if (html.length > 4000000) html = html.substring(0, 4000000);
    } on SocketException {
      throw StateError("Couldn't reach that link. Check your connection.$fallback");
    } on FormatException {
      throw StateError("That link doesn't look right.");
    }
    final parsed = RecipeImport.parseHtml(html, pageUrl: url);
    if (parsed == null) throw StateError("Couldn't find a recipe on that page.$fallback");
    if (parsed.ingredients.isEmpty && parsed.steps.isEmpty) throw StateError('That page had a recipe card but no ingredients or steps.$fallback');
    final cover = parsed.imageUrl == null ? null : await _downloadPhoto(parsed.imageUrl!);
    var budget = 12;
    final seen = <String, Photo?>{};
    if (parsed.imageUrl != null) seen[parsed.imageUrl!] = cover;
    final stepPhotos = <Photo?>[];
    for (final u in parsed.stepImageUrls) {
      if (u == null) {
        stepPhotos.add(null);
      } else if (seen.containsKey(u)) {
        stepPhotos.add(seen[u]);
      } else if (budget <= 0) {
        stepPhotos.add(null);
      } else {
        budget--;
        final p = await _downloadPhoto(u);
        seen[u] = p;
        stepPhotos.add(p);
      }
    }
    return Imported(parsed, cover: cover, fromLink: true, stepPhotos: stepPhotos);
  }

  Future<Photo?> _downloadPhoto(String abs) async {
    try {
      final r = await web.get(Uri.parse(abs), headers: _browser);
      if (r.statusCode < 200 || r.statusCode >= 300 || r.bodyBytes.isEmpty || r.bodyBytes.length > 10000000) return null;
      return importPhotoBytes(r.bodyBytes);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------- photos

  /// Shrinks (max 1600px) and saves a picture as a local JPEG. Returns null if it isn't a picture.
  Photo? importPhotoBytes(List<int> bytes, {String note = ''}) {
    final im = img.decodeImage(Uint8List.fromList(bytes));
    if (im == null) return null;
    var out = img.bakeOrientation(im);
    final longest = out.width > out.height ? out.width : out.height;
    if (longest > 1600) {
      out = out.width >= out.height ? img.copyResize(out, width: 1600) : img.copyResize(out, height: 1600);
    }
    final u = _uuid();
    data.photoFile(u).writeAsBytesSync(img.encodeJpg(out, quality: 85));
    return Photo(u, n: note);
  }

  /// Local file for a photo, downloading it from Drive the first time.
  Future<File?> photoFile(Photo p) async {
    final f = data.photoFile(p.u);
    if (f.existsSync() && f.lengthSync() > 0) return f;
    final d = p.d;
    if (d == null) return null;
    try {
      final t = await tokens.token([driveScope], interactive: false);
      final bytes = await api.download(d, token: t, key: t == null ? apiKey : null);
      f.writeAsBytesSync(bytes);
      return f;
    } catch (_) {
      return null;
    }
  }
}
