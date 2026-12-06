import 'dart:convert';
import '../models.dart';
import 'recipe_import.dart';

/// A whole cookbook in one small text file (no photos). Same file as the Android app.
class Cookbook {
  static const kind = 'klcooking-cookbook';
  static const fileName = 'KL-Cookbook.json';

  /// Throws FormatException with a readable message when the file is not a cookbook.
  static List<Recipe> parse(String json, String Function() newId) {
    const bad = "That file isn't a KL Cooking cookbook.";
    dynamic root;
    try {
      root = jsonDecode(json.trim().replaceFirst('﻿', ''));
    } catch (_) {
      throw const FormatException(bad);
    }
    if (root is! Map || root['kind'] != kind) throw const FormatException(bad);
    final out = <Recipe>[];
    for (final o in (root['recipes'] as List? ?? const [])) {
      if (o is! Map) continue;
      final title = '${o['title'] ?? ''}'.trim();
      if (title.isEmpty) continue;
      var ing = <Ingredient>[];
      final a = o['ingredients'];
      if (a is List) {
        ing = a.whereType<Map>().map((x) => Ingredient('${x['amount'] ?? ''}', '${x['name'] ?? ''}')).toList();
      }
      if (ing.isEmpty && o['ingredientLines'] is List) {
        ing = (o['ingredientLines'] as List)
            .map((e) => '$e')
            .where((e) => e.trim().isNotEmpty)
            .map(RecipeImport.splitIngredient)
            .toList();
      }
      List<String> strs(dynamic v) => v is List ? v.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList() : <String>[];
      int n(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
      out.add(Recipe(
        id: newId(),
        title: title,
        description: '${o['description'] ?? ''}',
        servings: '${o['servings'] ?? ''}',
        prepMin: n(o['prepMin']),
        cookMin: n(o['cookMin']),
        tags: strs(o['tags']),
        ingredients: ing,
        steps: strs(o['steps']).map((e) => StepItem(e, timerSec: RecipeImport.timerSeconds(e))).toList(),
      ));
    }
    return out;
  }

  static String export(List<Recipe> recipes) {
    final sorted = [...recipes]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final map = {
      'kind': kind,
      'version': 1,
      'recipes': [
        for (final r in sorted)
          {
            'title': r.title,
            'description': r.description,
            'servings': r.servings,
            'prepMin': r.prepMin,
            'cookMin': r.cookMin,
            'tags': r.tags,
            'ingredients': [for (final i in r.ingredients) {'amount': i.amount, 'name': i.name}],
            'steps': [for (final s in r.steps) s.text],
          }
      ],
    };
    return const JsonEncoder.withIndent(' ').convert(map);
  }
}
