import 'dart:convert';
import '../models.dart';

/// What the importer found. Nothing touches a recipe until the user taps Apply.
class ParsedRecipe {
  final String title;
  final String description;
  final String servings;
  final int prepMin;
  final int cookMin;
  final List<String> tags;
  final List<Ingredient> ingredients;
  final List<StepItem> steps;
  final String? imageUrl;
  final List<String?> stepImageUrls;
  final String sourceUrl;
  final String author;

  const ParsedRecipe({
    this.title = '',
    this.description = '',
    this.servings = '',
    this.prepMin = 0,
    this.cookMin = 0,
    this.tags = const [],
    this.ingredients = const [],
    this.steps = const [],
    this.imageUrl,
    this.stepImageUrls = const [],
    this.sourceUrl = '',
    this.author = '',
  });

  bool get isEmpty => title.trim().isEmpty && ingredients.isEmpty && steps.isEmpty;
  int get timerCount => steps.where((s) => s.timerSec > 0).length;

  ParsedRecipe copyWith({
    String? title,
    String? description,
    List<Ingredient>? ingredients,
    List<StepItem>? steps,
    String? imageUrl,
    List<String?>? stepImageUrls,
    String? sourceUrl,
  }) =>
      ParsedRecipe(
        title: title ?? this.title,
        description: description ?? this.description,
        servings: servings,
        prepMin: prepMin,
        cookMin: cookMin,
        tags: tags,
        ingredients: ingredients ?? this.ingredients,
        steps: steps ?? this.steps,
        imageUrl: imageUrl ?? this.imageUrl,
        stepImageUrls: stepImageUrls ?? this.stepImageUrls,
        sourceUrl: sourceUrl ?? this.sourceUrl,
        author: author,
      );
}

const _fr = '½¼¾⅓⅔⅛⅜⅝⅞';
const _num = '(?:\\d+\\s+\\d+/\\d+|\\d+/\\d+|\\d+(?:[.,]\\d+)?\\s?[$_fr]?|[$_fr])';
const _qty = '$_num(?:\\s*(?:-|–|—|to)\\s*$_num)?';
const _units = 'cups?|tablespoons?|tbsps?\\.?|tbs\\.?|teaspoons?|tsps?\\.?|ounces?|oz\\.?|fl\\.? oz\\.?|pounds?|lbs?\\.?|'
    'grams?|g|kilograms?|kg|milliliters?|millilitres?|ml|liters?|litres?|l|pints?|quarts?|gallons?|cloves?|cans?|jars?|'
    'packages?|pkgs?\\.?|packets?|sticks?|slices?|pieces?|pinch(?:es)?|dash(?:es)?|bunch(?:es)?|sprigs?|heads?|stalks?|'
    'ears?|fillets?|handfuls?|splash(?:es)?|drizzles?|knobs?';

final _ingredientRe = RegExp('^\\s*($_qty)\\s*(\\((?:[^)]*)\\))?\\s*($_units)?\\b\\.?\\s*(?:of\\s+)?(.*)\$', caseSensitive: false);
final _wordQtyRe = RegExp('^\\s*(pinch(?:es)?|dash(?:es)?|handful|splash|drizzle|knob|bunch|sprig)(?:\\s+of)?\\s+(.+)\$', caseSensitive: false);
final _shortUnit = RegExp('^(\\s*$_qty)\\s*(Tb|[TtCc#])(?=\\s)');
final _durRe = RegExp('(\\d+(?:\\.\\d+)?)\\s*(hours?|hrs?|h|minutes?|mins?|m)(?![a-z])', caseSensitive: false);
final _secRe = RegExp(
    '(\\d+(?:\\.\\d+)?)(?:\\s*(?:-|–|—|to)\\s*(\\d+(?:\\.\\d+)?))?\\s*(hours?|hrs?|minutes?|mins?|seconds?|secs?)\\b',
    caseSensitive: false);
final _hrMinRe = RegExp('(\\d+)\\s*(?:hours?|hrs?)\\s*(?:and\\s*)?(\\d+)\\s*(?:minutes?|mins?)', caseSensitive: false);

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String _trimChars(String s, String chars) {
  var a = 0, b = s.length;
  while (a < b && chars.contains(s[a])) {
    a++;
  }
  while (b > a && chars.contains(s[b - 1])) {
    b--;
  }
  return s.substring(a, b);
}

class RecipeImport {
  /// If the pasted text is basically just one web address, return it.
  static String? extractUrl(String text) {
    final urls = RegExp('https?://[^\\s<>"\']+')
        .allMatches(text)
        .map((m) => _trimChars(m.group(0)!, '.,);').replaceAll(RegExp(r'[.,);]+$'), ''))
        .toList();
    if (urls.length != 1) return null;
    final rest = text.replaceAll(urls[0], '').trim();
    return rest.length < 150 ? urls[0] : null;
  }

  static ParsedRecipe parseText(String raw) => _TextParser.parse(raw);

  /// "4T parsley" -> "4 tbsp parsley", "1t salt" -> "1 tsp salt", "1C milk" -> "1 cup milk", "2# crab" -> "2 lb crab".
  static String normUnits(String line) => line.replaceFirstMapped(_shortUnit, (m) {
        final u = switch (m.group(2)) {
          'T' || 'Tb' => 'tbsp',
          't' => 'tsp',
          'C' || 'c' => 'cup',
          _ => 'lb',
        };
        return '${m.group(1)!.trim()} $u';
      });

  /// "1 1/2 cups flour, sifted" -> amount "1 1/2 cups", name "flour, sifted".
  static Ingredient splitIngredient(String line) {
    final s = normUnits(line.trim());
    final w = _wordQtyRe.firstMatch(s);
    if (w != null) return Ingredient(_cap(w.group(1)!), w.group(2)!.trim());
    final m = _ingredientRe.firstMatch(s);
    if (m == null) return Ingredient('', s);
    final qty = m.group(1)!.trim();
    final paren = (m.group(2) ?? '').trim();
    final unit = (m.group(3) ?? '').trim();
    final name = _trimChars(m.group(4)!.trim(), ',-–').trim();
    if (name.isEmpty) return Ingredient('', s);
    if (unit.isEmpty && paren.isEmpty && !RegExp(r'^\p{L}', unicode: true).hasMatch(name)) return Ingredient('', s);
    final amount = [qty, paren, unit].where((e) => e.isNotEmpty).join(' ');
    return Ingredient(amount, name);
  }

  /// "1 hr 30 min", "45 minutes", "1h30m", "PT1H30M" -> minutes. 0 when nothing recognisable.
  static int parseDurationMinutes(String text) {
    final s = text.trim();
    final iso = RegExp(r'^P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$', caseSensitive: false).firstMatch(s);
    if (iso != null) {
      int g(int i) => int.tryParse(iso.group(i) ?? '') ?? 0;
      return g(1) * 1440 + g(2) * 60 + g(3);
    }
    var total = 0.0;
    for (final m in _durRe.allMatches(s)) {
      final v = double.parse(m.group(1)!);
      total += m.group(2)!.toLowerCase().startsWith('h') ? v * 60 : v;
    }
    return total.round();
  }

  /// The first cooking time mentioned in a step, in seconds (lower end of a range), or 0.
  static int timerSeconds(String step) {
    final hm = _hrMinRe.firstMatch(step);
    if (hm != null) return int.parse(hm.group(1)!) * 3600 + int.parse(hm.group(2)!) * 60;
    final m = _secRe.firstMatch(step);
    if (m == null) return 0;
    final v = double.parse(m.group(1)!);
    final unit = m.group(3)!.toLowerCase();
    final secs = (unit.startsWith('h') ? v * 3600 : unit.startsWith('m') ? v * 60 : v).round();
    return (secs >= 5 && secs <= 12 * 3600) ? secs : 0;
  }

  // ------------------------------------------------------------ web page

  static ParsedRecipe? parseHtml(String html, {String pageUrl = ''}) {
    final scripts = RegExp('<script[^>]*type\\s*=\\s*["\']application/ld\\+json["\'][^>]*>(.*?)</script>',
            dotAll: true, caseSensitive: false)
        .allMatches(html);
    ParsedRecipe? best;
    for (final sc in scripts) {
      var body = sc.group(1)!.trim();
      if (body.startsWith('<!--')) body = body.substring(4);
      if (body.endsWith('-->')) body = body.substring(0, body.length - 3);
      dynamic parsed;
      try {
        parsed = jsonDecode(body.trim());
      } catch (_) {
        parsed = null;
      }
      final node = _findRecipeNode(parsed);
      if (node == null) continue;
      final r = _fromJsonLd(node);
      if (best == null || (r.ingredients.length + r.steps.length) > (best.ingredients.length + best.steps.length)) best = r;
    }
    final meta = _pageMeta(html);
    var r = best;
    if (r == null || (r.ingredients.isEmpty && r.steps.isEmpty)) {
      final m = _microdata(html);
      if (m != null) r = r == null ? m : r.copyWith(ingredients: m.ingredients, steps: m.steps);
    }
    final cur = r;
    if (cur == null) return null;
    final image = cur.imageUrl ?? meta['og:image'] ?? meta['twitter:image'];
    return _finish(
      cur.copyWith(
        title: cur.title.isEmpty ? (meta['og:title'] ?? '') : cur.title,
        description: cur.description.isEmpty ? (meta['og:description'] ?? meta['description'] ?? '') : cur.description,
        imageUrl: image,
      ),
      pageUrl,
    );
  }

  static ParsedRecipe _finish(ParsedRecipe r, String pageUrl) {
    String? abs(String? u) {
      if (u == null || u.trim().isEmpty) return null;
      try {
        return pageUrl.isNotEmpty ? Uri.parse(pageUrl).resolve(u.trim()).toString() : u.trim();
      } catch (_) {
        return u.trim();
      }
    }

    final stepImgs = [for (var i = 0; i < r.steps.length; i++) abs(i < r.stepImageUrls.length ? r.stepImageUrls[i] : null)];
    final extra = [
      if (r.author.isNotEmpty) 'By ${r.author}',
      if (pageUrl.isNotEmpty) 'Source: $pageUrl',
    ].join(' · ');
    var desc = (r.description.trim() + (extra.isNotEmpty ? '\n\n$extra' : '')).trim();
    if (desc.length > 1200) desc = desc.substring(0, 1200);
    return r.copyWith(description: desc, imageUrl: abs(r.imageUrl), stepImageUrls: stepImgs, sourceUrl: pageUrl);
  }

  static Map<String, String> _pageMeta(String html) {
    final out = <String, String>{};
    for (final m in RegExp('<meta\\b[^>]*>', caseSensitive: false).allMatches(html)) {
      final tag = m.group(0)!;
      final key = RegExp('(?:property|name)\\s*=\\s*["\']([^"\']+)["\']', caseSensitive: false).firstMatch(tag)?.group(1)?.toLowerCase();
      final value = RegExp('content\\s*=\\s*["\']([^"\']*)["\']', caseSensitive: false).firstMatch(tag)?.group(1);
      if (key != null && value != null && !out.containsKey(key)) out[key] = decodeEntities(value).trim();
    }
    return out;
  }

  static ParsedRecipe? _microdata(String html) {
    List<String> items(String prop) => RegExp('<([a-z0-9]+)\\b[^>]*itemprop\\s*=\\s*["\']$prop["\'][^>]*>(.*?)</\\1>',
            dotAll: true, caseSensitive: false)
        .allMatches(html)
        .map((m) => decodeEntities(_stripTags(m.group(2)!)).replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final ing = {...items('recipeIngredient'), ...items('ingredients')}.toList();
    final steps = items('recipeInstructions')
        .expand((e) => e.split(RegExp(r'(?<=[.!?])\s+(?=\d+[.)]\s)')))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (ing.isEmpty && steps.isEmpty) return null;
    final names = items('name');
    return ParsedRecipe(
      title: names.isEmpty ? '' : names.first,
      ingredients: ing.map(splitIngredient).toList(),
      steps: steps.map((e) => StepItem(e.replaceFirst(RegExp(r'^\d+[.)]\s*'), ''), timerSec: timerSeconds(e))).toList(),
    );
  }

  static bool _isRecipeType(Map o) {
    final t = o['@type'];
    if (t is String) return t.toLowerCase() == 'recipe';
    if (t is List) return t.any((e) => '$e'.toLowerCase() == 'recipe');
    return false;
  }

  static Map? _findRecipeNode(dynamic n) {
    if (n is Map) {
      if (_isRecipeType(n)) return n;
      final g = n['@graph'];
      if (g is List) {
        final r = _findRecipeNode(g);
        if (r != null) return r;
      }
      final me = n['mainEntity'];
      if (me is Map) {
        final r = _findRecipeNode(me);
        if (r != null) return r;
      }
    } else if (n is List) {
      for (final e in n) {
        final r = _findRecipeNode(e);
        if (r != null) return r;
      }
    }
    return null;
  }

  static List<String> _strings(dynamic v) {
    if (v is String) return [v];
    if (v is List) return v.expand(_strings).toList();
    if (v is Map) {
      final n = '${v['name'] ?? ''}';
      return n.isEmpty ? [] : [n];
    }
    return [];
  }

  static String _clean(String s) => decodeEntities(_stripTags(s)).replaceAll(RegExp(r'[ \t]+'), ' ').trim();

  static String? _imageOf(dynamic v) {
    if (v is String) return v.isEmpty ? null : v;
    if (v is List) {
      for (final e in v) {
        final r = _imageOf(e);
        if (r != null) return r;
      }
      return null;
    }
    if (v is Map) {
      final u = '${v['url'] ?? ''}';
      final c = '${v['contentUrl'] ?? ''}';
      final r = u.isNotEmpty ? u : c;
      return r.isEmpty ? null : r;
    }
    return null;
  }

  static ParsedRecipe _fromJsonLd(Map o) {
    final ingredients = _strings(o['recipeIngredient']).map(_clean).where((e) => e.isNotEmpty).map(splitIngredient).toList();
    final steps = <String>[];
    final stepImgs = <String?>[];
    void addInstruction(dynamic v, [String? inherited]) {
      if (v is String) {
        _clean(v.replaceAll(RegExp(r'<br\s*/?>|</p>|</li>', caseSensitive: false), '\n'))
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .forEach((e) {
          steps.add(e);
          stepImgs.add(inherited);
        });
      } else if (v is List) {
        for (final e in v) {
          addInstruction(e, inherited);
        }
      } else if (v is Map) {
        if (v.containsKey('itemListElement')) {
          addInstruction(v['itemListElement'], _imageOf(v['image']) ?? inherited);
        } else {
          final before = steps.length;
          final t = '${v['text'] ?? ''}';
          addInstruction(t.isNotEmpty ? t : '${v['name'] ?? ''}', null);
          final img = _imageOf(v['image']) ?? inherited;
          if (img != null && steps.length > before) stepImgs[before] = img;
        }
      }
    }

    addInstruction(o['recipeInstructions']);

    final prep = parseDurationMinutes('${o['prepTime'] ?? ''}');
    var cook = parseDurationMinutes('${o['cookTime'] ?? ''}');
    final total = parseDurationMinutes('${o['totalTime'] ?? ''}');
    if (prep == 0 && cook == 0 && total > 0) cook = total;

    final yl = _strings(o['recipeYield']);
    final yieldText = yl.firstWhere((e) => RegExp(r'\d').hasMatch(e), orElse: () => yl.isEmpty ? '' : yl.first);
    final servings = RegExp(r'\d+').firstMatch(yieldText)?.group(0) ?? _clean(yieldText);

    final seen = <String>{};
    final tags = [..._strings(o['recipeCategory']), ..._strings(o['recipeCuisine']), ..._strings(o['keywords']).expand((e) => e.split(','))]
        .map(_clean)
        .where((e) => e.isNotEmpty && e.length <= 24 && seen.add(e.toLowerCase()))
        .take(6)
        .toList();

    final image = _imageOf(o['image']);
    final a = o['author'];
    final author = _clean(a is String
        ? a
        : a is Map
            ? '${a['name'] ?? ''}'
            : a is List
                ? a.map((e) => e is Map ? '${e['name'] ?? ''}' : e is String ? e : '').where((e) => e.isNotEmpty).join(', ')
                : '');

    String? nutrition;
    final n = o['nutrition'];
    if (n is Map) {
      final parts = <String>[];
      for (final (k, label) in [('calories', 'calories'), ('proteinContent', 'protein'), ('carbohydrateContent', 'carbs'), ('fatContent', 'fat')]) {
        final v = '${n[k] ?? ''}';
        if (v.trim().isEmpty) continue;
        if (k == 'calories') {
          final c = _clean(v);
          parts.add(RegExp(r'\p{L}', unicode: true).hasMatch(c) ? c : '$c calories');
        } else {
          parts.add('${_clean(v)} $label');
        }
      }
      if (parts.isNotEmpty) nutrition = parts.join(', ');
    }
    var d1 = _clean('${o['description'] ?? ''}');
    if (d1.length > 500) d1 = d1.substring(0, 500);
    final descr = [d1, if (nutrition != null) 'Nutrition (per serving): $nutrition'].where((e) => e.trim().isNotEmpty).join('\n\n');

    return ParsedRecipe(
      title: _clean('${o['name'] ?? ''}'),
      description: descr,
      servings: servings,
      prepMin: prep,
      cookMin: cook,
      tags: tags,
      ingredients: ingredients,
      steps: steps.map((e) => StepItem(e, timerSec: timerSeconds(e))).toList(),
      imageUrl: image,
      stepImageUrls: stepImgs,
      author: author,
    );
  }

  static String _stripTags(String s) => s.replaceAll(RegExp(r'<[^>]+>'), '');

  static String decodeEntities(String s) {
    var t = s;
    const map = {
      '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&apos;': "'", '&#39;': "'", '&#x27;': "'", '&nbsp;': ' ',
      '&rsquo;': '\u2019', '&lsquo;': '\u2018', '&ndash;': '\u2013', '&mdash;': '\u2014', '&deg;': '\u00b0',
      '&frac12;': '\u00bd', '&frac14;': '\u00bc', '&frac34;': '\u00be',
    };
    map.forEach((k, v) => t = t.replaceAll(k, v));
    t = t.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final c = int.tryParse(m.group(1)!);
      return c == null ? m.group(0)! : String.fromCharCode(c);
    });
    t = t.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final c = int.tryParse(m.group(1)!, radix: 16);
      return c == null ? m.group(0)! : String.fromCharCode(c);
    });
    return t;
  }
}

class _Meta {
  int prep = 0, cook = 0, total = 0;
  String servings = '';
  final List<String> tags = [];
}

enum _Sec { head, ing, steps, notes, skip }

class _TextParser {
  static final _noise = RegExp(
      r'^(print(\s+recipe)?|pin(\s+recipe)?|save(\s+recipe)?|jump to recipe|jump to video|rate(\s+this\s+recipe)?|share|email|'
      r'leave a (comment|review)|comments?|reviews?|advertisement|skip to (content|main content)|'
      r'[\d.,]+\s*(stars?|ratings?|reviews?|votes?|comments?)|from\s+\d+\s+(votes?|ratings?)|[★☆⭐ ]+|recipe video|watch the video|'
      r'print|home|menu|search|subscribe|follow me)\s*[:.!]*$',
      caseSensitive: false);
  static final _ingHdr = RegExp(r"^(the\s+)?(ingredients?|what you.?ll need|you.?ll need|shopping list)\b[^.]{0,20}$", caseSensitive: false);
  static final _stepHdr = RegExp(
      r'^(the\s+)?(instructions?|directions?|method|steps?|preparation|how to make( it)?|procedure|cooking instructions)\b[^.]{0,20}$',
      caseSensitive: false);
  static final _notesHdr = RegExp(r"^(recipe\s+|cook'?s\s+)?(notes?|tips?|tips and tricks|chef'?s notes?)\s*[:]?$", caseSensitive: false);
  static final _skipHdr = RegExp(
      r'^(nutrition( facts| information| info)?|nutritional (information|facts)|equipment|tools|related( recipes)?|you might also like|'
      r'more recipes|storage|reviews?|comments?|about the author|frequently asked questions|faqs?)\s*[:]?$',
      caseSensitive: false);
  static final _subHdr = RegExp(r'^(for (the )?[^:]{2,40}|[A-Za-z][A-Za-z ]{1,30}):$');
  static final _numbering = RegExp(r'^\s*(?:step\s*)?\d{1,2}\s*(?:[.):\-–]\s+|[.):](?=[A-Za-z]))', caseSensitive: false);
  static final _action = RegExp(
      r'^(cut|chop|place|put|drizzle|heat|preheat|mix|stir|add|combine|whisk|bake|roast|cook|boil|simmer|bring|blend|move|pour|season|'
      r'slice|dice|mince|peel|wash|rinse|drain|toss|fold|spread|transfer|remove|serve|let|set|cover|reduce|saut[eé]|fry|grill|knead|'
      r'rest|cool|chill|top|finish|melt|beat|cream|sift|marinate|save|stuff|brush|sprinkle|squeeze|mash|puree|purée|strain|garnish|whip)\b',
      caseSensitive: false);
  static final _bareNumber = RegExp(r'^\s*(?:step\s*)?\d{1,2}\s*[.):]?\s*$', caseSensitive: false);
  static final _qtyStart = RegExp('^\\s*(?:$_qty|pinch|dash|handful|splash)\\b', caseSensitive: false);
  static final _qtyStartFr = RegExp('^\\s*[$_fr]');
  static final _meta = RegExp(
      r'(prep(?:aration)?(?:\s+time)?|cook(?:ing)?(?:\s+time)?|total(?:\s+time)?|ready\s+in|active\s+time)\s*:\s*([^|•·;]+?)(?=\s{2,}|\s*[|•·;]|\s+(?:prep|cook|total|serves|servings|yield|makes)\b|$)|'
      r'(prep(?:aration)?|cook(?:ing)?|total)\s+time\s+(\d[^|•·;]*?)(?=\s{2,}|\s*[|•·;]|\s+(?:prep|cook|total|serves|servings|yield|makes)\b|$)|'
      r'(serves|servings?|yields?|makes|portions?)\s*:?\s*(\d[^|•·;]*?)(?=\s{2,}|\s*[|•·;]|\s+(?:prep|cook|total)\b|$)|'
      r'(course|cuisine|category)\s*:\s*([^|•·;]+)',
      caseSensitive: false);

  static bool _full(RegExp r, String s) {
    final m = r.firstMatch(s);
    return m != null && m.start == 0 && m.end == s.length;
  }

  static String _clean(String line) {
    var s = line.replaceAll('\u00a0', ' ').trim();
    s = s.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
    s = s.replaceFirst(RegExp(r'^[\-*•·▪■□☐▢◦‣✔✓–—]+\s+'), '');
    s = s.replaceFirst(RegExp(r'^[☐▢□]\s*'), '');
    s = s.replaceAll('**', '').replaceAll('__', '');
    s = s.replaceAll(RegExp(r'^\*+|\*+$'), '');
    return s.trim();
  }

  static bool _readMeta(String s, _Meta m) {
    if (s.length > 160) return false;
    var found = false;
    var lastEnd = 0;
    for (final r in _meta.allMatches(s)) {
      final gap = _trimChars(s.substring(lastEnd, r.start).trim(), ' |\u2022\u00b7;,');
      if (gap.isNotEmpty) continue;
      lastEnd = r.end;
      String g(int i) => r.group(i) ?? '';
      final String label, value;
      if (g(1).isNotEmpty) {
        label = g(1);
        value = g(2);
      } else if (g(3).isNotEmpty) {
        label = g(3);
        value = g(4);
      } else if (g(5).isNotEmpty) {
        label = g(5);
        value = g(6);
      } else {
        label = g(7);
        value = g(8);
      }
      final l = label.toLowerCase().trim();
      final v = _trimChars(value.trim(), '.,');
      if (l.startsWith('prep') || l.startsWith('active')) {
        m.prep = RecipeImport.parseDurationMinutes(v);
      } else if (l.startsWith('cook')) {
        m.cook = RecipeImport.parseDurationMinutes(v);
      } else if (l.startsWith('total') || l.startsWith('ready')) {
        m.total = RecipeImport.parseDurationMinutes(v);
      } else if (l.startsWith('serv') || l.startsWith('yield') || l.startsWith('make') || l.startsWith('portion')) {
        m.servings = RegExp(r'\d+(?:\s*(?:-|–|to)\s*\d+)?').firstMatch(v)?.group(0) ?? v;
      } else if (v.length <= 24) {
        m.tags.add(v);
      }
      found = true;
    }
    return found;
  }

  static ParsedRecipe parse(String raw) {
    final lines = raw.replaceAll('\r', '').split('\n').map(_clean).toList();
    final meta = _Meta();
    var sec = _Sec.head;
    var sawHeader = false;
    var sawIngHeader = false;
    var title = '';
    final head = <String>[];
    final ing = <String>[];
    final steps = <String>[];
    final notes = <String>[];

    for (final line in lines) {
      if (line.isEmpty) continue;
      if (_full(_noise, line)) continue;
      final noColon = _trimChars(line, ': ');

      if (sec == _Sec.head && _readMeta(line, meta)) continue;

      if (_full(_ingHdr, noColon) && !_qtyStart.hasMatch(noColon)) {
        sec = _Sec.ing;
        sawHeader = true;
        sawIngHeader = true;
        continue;
      } else if (_full(_stepHdr, noColon)) {
        sec = _Sec.steps;
        sawHeader = true;
        continue;
      } else if (_full(_notesHdr, noColon)) {
        sec = _Sec.notes;
        sawHeader = true;
        continue;
      } else if (_full(_skipHdr, noColon)) {
        sec = _Sec.skip;
        sawHeader = true;
        continue;
      }

      switch (sec) {
        case _Sec.head:
          if (title.isEmpty && head.isEmpty && line.length <= 110 && !_qtyStart.hasMatch(line) && !_numbering.hasMatch(line)) {
            title = _trimChars(line.replaceFirst(RegExp(r'^recipe\s*:\s*', caseSensitive: false), ''), ':');
          } else {
            head.add(line);
          }
        case _Sec.ing:
          if (_full(_subHdr, line) && !RegExp(r'\d').hasMatch(line)) continue;
          if (_full(_stepHdr, _trimChars(line, ':'))) continue;
          ing.add(line);
        case _Sec.steps:
          if (_full(_bareNumber, line)) continue;
          if (_full(_subHdr, line) && line.length < 40) continue;
          steps.add(line.replaceFirst(_numbering, '').trim());
        case _Sec.notes:
          notes.add(line);
        case _Sec.skip:
          break;
      }
    }

    var description = '';
    if (!sawHeader || (!sawIngHeader && ing.isEmpty && head.isNotEmpty)) {
      var phase = 0;
      final extraSteps = List<String>.from(steps);
      steps.clear();
      for (final l0 in head) {
        final l = RecipeImport.normUnits(l0);
        final isNumbered = _numbering.hasMatch(l);
        final looksIngredient = !isNumbered &&
            (_qtyStart.hasMatch(l) || _qtyStartFr.hasMatch(l)) &&
            l.length <= 100 &&
            l.split(' ').length <= 16;
        if (phase < 2 && looksIngredient) {
          phase = 1;
          ing.add(l);
        } else if (phase == 1 && !looksIngredient && l.length < 40 && !l.endsWith('.') && !isNumbered && !_action.hasMatch(l)) {
          ing.add(l);
        } else if (phase == 0 &&
            !looksIngredient &&
            !isNumbered &&
            l.length < 200 &&
            ing.isEmpty &&
            steps.isEmpty &&
            description.isEmpty &&
            !l.contains('. ')) {
          description = l;
        } else {
          phase = 2;
          steps.add(l.replaceFirst(_numbering, '').trim());
        }
      }
      steps.addAll(extraSteps);
      head.clear();
    } else {
      final j = head.join(' ');
      description = j.length > 500 ? j.substring(0, 500) : j;
    }
    if (description.isEmpty && head.isNotEmpty) {
      final j = head.join(' ');
      description = j.length > 500 ? j.substring(0, 500) : j;
    }
    if (notes.isNotEmpty) {
      var n = notes.join(' ');
      if (n.length > 600) n = n.substring(0, 600);
      description = description.isEmpty ? 'Notes: $n' : '$description\n\nNotes: $n';
    }

    var stepList = steps.where((e) => e.trim().isNotEmpty).toList();
    if (stepList.length == 1 && stepList[0].length > 180) {
      stepList = stepList[0].split(RegExp(r'(?<=[.!?])\s+(?=[A-Z])')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
    if (meta.prep == 0 && meta.cook == 0 && meta.total > 0) meta.cook = meta.total;

    final seen = <String>{};
    return ParsedRecipe(
      title: title,
      description: description,
      servings: meta.servings,
      prepMin: meta.prep,
      cookMin: meta.cook,
      tags: meta.tags.where((e) => seen.add(e.toLowerCase())).take(6).toList(),
      ingredients: ing.where((e) => e.trim().isNotEmpty).map(RecipeImport.splitIngredient).toList(),
      steps: stepList.map((e) => StepItem(e, timerSec: RecipeImport.timerSeconds(e))).toList(),
    );
  }
}
