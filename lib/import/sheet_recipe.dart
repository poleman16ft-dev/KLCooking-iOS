import '../models.dart';
import 'recipe_import.dart';

/// Google Sheet cells -> recipe. Layouts: header columns, name/value rows, or text read top to bottom.
class SheetRecipe {
  static final _ingH = RegExp(r'^(?:ingredients?(?: list)?)$', caseSensitive: false);
  static final _stepH = RegExp(r'^(?:steps?|instructions?|directions?|method|preparation|procedure)$', caseSensitive: false);
  static final _amtH = RegExp(r'^(?:amounts?|quantity|quantities|qty|measure(?:ment)?s?)$', caseSensitive: false);
  static final _unitH = RegExp(r'^units?$', caseSensitive: false);
  static final _numbering = RegExp(r'^\s*(?:step\s*)?\d{1,2}\s*(?:[.):\-–]\s+|[.):](?=[A-Za-z]))', caseSensitive: false);
  static const _metaKeys = {
    'title': 'title', 'name': 'title', 'recipe': 'title', 'recipe name': 'title',
    'servings': 'servings', 'serves': 'servings', 'yield': 'servings', 'makes': 'servings',
    'prep time': 'prep', 'prep': 'prep', 'preparation time': 'prep',
    'cook time': 'cook', 'cook': 'cook', 'cooking time': 'cook',
    'description': 'description', 'notes': 'description', 'about': 'description', 'summary': 'description',
    'tags': 'tags', 'category': 'tags', 'cuisine': 'tags',
  };

  static String? gid(String link) => RegExp(r'[#&?]gid=(\d+)').firstMatch(link)?.group(1);

  static bool _full(RegExp r, String s) {
    final m = r.firstMatch(s);
    return m != null && m.start == 0 && m.end == s.length;
  }

  static List<List<String>> _norm(List<List<String>> rows) =>
      rows.map((r) => r.map((c) => c.replaceAll(' ', ' ').trim()).toList()).toList();

  static bool isSetupSheet(List<List<String>> rows) {
    const keys = {'api_key', 'web_address', 'package_name', 'sha1'};
    return _norm(rows).any((r) => r.isNotEmpty && keys.contains(r.first.toLowerCase()));
  }

  static ParsedRecipe? parse(List<List<String>> rows) {
    final n = _norm(rows);
    return _fromColumns(n) ?? _fromRows(n);
  }

  static String _key(String s) {
    var t = s.toLowerCase();
    while (t.endsWith(':')) {
      t = t.substring(0, t.length - 1);
    }
    return t.trim();
  }

  static int _mins(String? s) {
    if (s == null) return 0;
    final d = RecipeImport.parseDurationMinutes(s);
    return d > 0 ? d : (int.tryParse(s.trim()) ?? 0);
  }

  static ParsedRecipe _applyMeta(ParsedRecipe p, Map<String, String> meta) {
    final tagsRaw = meta['tags'];
    final tags = tagsRaw?.split(RegExp(r'[,;]')).map((e) => e.trim()).where((e) => e.isNotEmpty).take(6).toList();
    final prep = _mins(meta['prep']);
    final cook = _mins(meta['cook']);
    final sv = meta['servings'];
    return ParsedRecipe(
      title: (meta['title'] ?? '').trim().isNotEmpty ? meta['title']! : p.title,
      description: (meta['description'] ?? '').trim().isNotEmpty ? meta['description']! : p.description,
      servings: sv == null ? p.servings : (RegExp(r'\d+').firstMatch(sv)?.group(0) ?? sv),
      prepMin: prep > 0 ? prep : p.prepMin,
      cookMin: cook > 0 ? cook : p.cookMin,
      tags: tags ?? p.tags,
      ingredients: p.ingredients,
      steps: p.steps,
      sourceUrl: p.sourceUrl,
    );
  }

  static Map<String, String> _metaFrom(List<List<String>> rows) {
    final m = <String, String>{};
    for (final r in rows) {
      final cells = r.where((e) => e.isNotEmpty).toList();
      if (cells.length >= 2) {
        final k = _metaKeys[_key(cells[0])];
        if (k != null && !m.containsKey(k)) m[k] = cells[1];
      }
    }
    return m;
  }

  static String _at(List<String> row, int c) => c < row.length ? row[c] : '';

  static ParsedRecipe? _fromColumns(List<List<String>> rows) {
    for (var ri = 0; ri < rows.length; ri++) {
      final r = rows[ri];
      final ingCols = [for (var i = 0; i < r.length; i++) if (_full(_ingH, r[i])) i];
      final stepCols = [for (var i = 0; i < r.length; i++) if (_full(_stepH, r[i])) i];
      if (ingCols.isEmpty || stepCols.isEmpty) continue;
      final below = rows.sublist(ri + 1);
      int len(int c) => below.fold(0, (a, row) => a + _at(row, c).length);
      final ingCol = ingCols.first;
      var stepCol = stepCols.first;
      for (final c in stepCols) {
        if (len(c) > len(stepCol)) stepCol = c;
      }
      int? find(RegExp re) {
        for (var i = 0; i < r.length; i++) {
          if (_full(re, r[i])) return i;
        }
        return null;
      }

      final amtCol = find(_amtH);
      final unitCol = find(_unitH);
      final ingredients = <Ingredient>[];
      for (final row in below) {
        final name = _at(row, ingCol);
        if (name.isEmpty) continue;
        final amount = [if (amtCol != null) _at(row, amtCol), if (unitCol != null) _at(row, unitCol)].where((e) => e.isNotEmpty).join(' ');
        ingredients.add(amount.isEmpty ? RecipeImport.splitIngredient(name) : Ingredient(amount, name));
      }
      final steps = below
          .map((row) => _at(row, stepCol))
          .where((e) => e.isNotEmpty)
          .map((e) => e.replaceFirst(_numbering, '').trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (ingredients.isEmpty && steps.isEmpty) continue;
      final above = rows.sublist(0, ri);
      final meta = _metaFrom(above);
      var title = meta['title'] ?? '';
      if (title.isEmpty) {
        for (final row in above) {
          final first = row.where((e) => e.isNotEmpty);
          if (first.isNotEmpty && _metaKeys[_key(first.first)] == null) {
            title = first.first;
            break;
          }
        }
      }
      final base = ParsedRecipe(
        title: title,
        ingredients: ingredients,
        steps: steps.map((e) => StepItem(e, timerSec: RecipeImport.timerSeconds(e))).toList(),
      );
      return _applyMeta(base, meta);
    }
    return null;
  }

  static ParsedRecipe? _fromRows(List<List<String>> rows) {
    final meta = <String, String>{};
    final lines = <String>[];
    for (final r in rows) {
      final cells = r.where((e) => e.isNotEmpty).toList();
      if (cells.isEmpty) {
        lines.add('');
        continue;
      }
      final k = cells.length >= 2 ? _metaKeys[_key(cells[0])] : null;
      if (k != null && cells[0].length <= 20) {
        meta.putIfAbsent(k, () => cells[1]);
        continue;
      }
      lines.add(cells.join(' '));
    }
    final text = lines.join('\n').trim();
    if (text.isEmpty) return null;
    final parsed = RecipeImport.parseText(text);
    if (parsed.ingredients.isEmpty && parsed.steps.isEmpty) return null;
    return _applyMeta(parsed, meta);
  }
}

/// Helpers for Google Sheets links and CSV.
class SheetLinks {
  static final _id = RegExp(r'/spreadsheets/d/([A-Za-z0-9_-]{10,})');
  static final _bare = RegExp(r'^[A-Za-z0-9_-]{20,}$');

  static String? sheetId(String link) {
    final t = link.trim();
    final m = _id.firstMatch(t);
    if (m != null) return m.group(1);
    return _bare.hasMatch(t) ? t : null;
  }

  static bool isSheetsLink(String text) => _id.hasMatch(text);

  static String exportUrl(String id, {String? gid}) =>
      'https://docs.google.com/spreadsheets/d/$id/export?format=csv${gid != null ? '&gid=$gid' : ''}';

  /// Minimal CSV reader: quotes, escaped quotes, CRLF, BOM.
  static List<List<String>> parseCsv(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    final s = text.startsWith('﻿') ? text.substring(1) : text;
    var i = 0;
    while (i < s.length) {
      final c = s[i];
      if (quoted && c == '"' && i + 1 < s.length && s[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (c == '"') {
        quoted = !quoted;
      } else if (!quoted && c == ',') {
        row.add(cell.toString());
        cell.clear();
      } else if (!quoted && (c == '\n' || c == '\r')) {
        if (c == '\r' && i + 1 < s.length && s[i + 1] == '\n') i++;
        row.add(cell.toString());
        cell.clear();
        rows.add(row);
        row = <String>[];
      } else {
        cell.write(c);
      }
      i++;
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      row.add(cell.toString());
      rows.add(row);
    }
    return rows;
  }
}
