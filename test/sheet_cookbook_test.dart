import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:klcooking/import/cookbook.dart';
import 'package:klcooking/import/sheet_recipe.dart';
import 'package:klcooking/models.dart';

void main() {
  group('SheetRecipe', () {
    test('columns layout with amount and unit columns, title above', () {
      final rows = <List<String>>[
        ['Pancakes'],
        ['Servings', '4'],
        ['Prep time', '10 min'],
        [],
        ['Amount', 'Unit', 'Ingredients', 'Steps'],
        ['1', 'cup', 'flour', '1. Mix everything.'],
        ['1', 'cup', 'milk', '2. Fry 2 minutes per side.'],
        ['', '', 'egg', ''],
      ];
      final p = SheetRecipe.parse(rows)!;
      expect(p.title, 'Pancakes');
      expect(p.servings, '4');
      expect(p.prepMin, 10);
      expect(p.ingredients.length, 3);
      expect(p.ingredients[0].amount, '1 cup');
      expect(p.ingredients[0].name, 'flour');
      expect(p.ingredients[2].amount, '');
      expect(p.steps.map((e) => e.text).toList(), ['Mix everything.', 'Fry 2 minutes per side.']);
      expect(p.steps[1].timerSec, 120);
    });

    test('ingredient column with whole lines is split', () {
      final p = SheetRecipe.parse(<List<String>>[['Ingredients', 'Instructions'], ['2 cups rice', 'Rinse the rice.'], ['1 tsp salt', 'Boil 15 minutes.']])!;
      expect(p.ingredients[0].amount, '2 cups');
      expect(p.ingredients[1].name, 'salt');
    });

    test('name/value rows plus heading cells', () {
      final p = SheetRecipe.parse(<List<String>>[
        ['Title', 'Tea'],
        ['Serves', '2'],
        ['Ingredients'],
        ['1 cup water'],
        ['1 tea bag'],
        ['Instructions'],
        ['Boil the water.'],
        ['Steep 3 minutes.'],
      ])!;
      expect(p.title, 'Tea');
      expect(p.servings, '2');
      expect(p.ingredients.length, 2);
      expect(p.steps.length, 2);
      expect(p.steps[1].timerSec, 180);
    });

    test('setup sheet is recognised; empty sheet gives null', () {
      expect(SheetRecipe.isSetupSheet(<List<String>>[['Setting', 'Value'], ['api_key', 'x']]), true);
      expect(SheetRecipe.isSetupSheet(<List<String>>[['Ingredients', 'Steps']]), false);
      expect(SheetRecipe.parse(<List<String>>[[], []]), null);
    });

    test('crab cakes sheet (no ingredient heading, shorthand units)', () {
      final rows = <List<String>>[
        ['crab cakes'], [''],
        ['1 med onion diced'], ['6 eggs'], ['2 ribs celery medium diced'],
        ['4T chopped italian parsley'], ['2# claw crab meat'], ['1.5T old bay'],
        ['1 cup heavy mayo'], ['1T english dry mustard'], ['1T kosher salt'],
        ['2T hot sauce'], ['1 lemon, lime,orange zest'], ['5 cups panko (then as needed)'],
        [''], ['method'],
        ['1. everything excerpt crab,zest, and panko'], ['2. add crab and fold gently'],
        ['3. add zest and fold gently'], ['4. add panko 1 cup at a time.'],
        ['5. let sit 1 hour'], ['6. in a half pan lined with wax paper use a green level scoop'],
        ['7. flatten balls to about 1" thickness'],
      ];
      final p = SheetRecipe.parse(rows)!;
      expect(p.title, 'crab cakes');
      expect(p.ingredients.length, 12);
      expect(p.ingredients[3].amount, '4 tbsp');
      expect(p.ingredients[4].amount, '2 lb');
      expect(p.steps.length, 7);
      expect(p.description, '');
    });

    test('links, gid and csv', () {
      const link = 'https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit?gid=42#gid=42';
      expect(SheetLinks.sheetId(link), '1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789');
      expect(SheetRecipe.gid(link), '42');
      expect(SheetLinks.isSheetsLink(link), true);
      expect(SheetLinks.isSheetsLink('https://example.com'), false);
      final rows = SheetLinks.parseCsv('﻿a,"b,c",d\r\n"he said ""hi""",x,\r\n');
      expect(rows[0], ['a', 'b,c', 'd']);
      expect(rows[1], ['he said "hi"', 'x', '']);
    });
  });

  group('Cookbook', () {
    final json = File('test/resources/KL-Cookbook.json').readAsStringSync();
    var n = 0;
    String id() => 'id${n++}';

    test('parses all 37 recipes', () {
      final items = Cookbook.parse(json, id);
      expect(items.length, 37);
      expect(items.every((r) => r.title.isNotEmpty && r.tags.length == 1), true);
      expect(items.map((e) => e.title.toLowerCase()).toSet().length, 37);
    });

    test('crab cakes split correctly', () {
      final c = Cookbook.parse(json, id).firstWhere((r) => r.title == 'Crab cakes');
      expect(c.ingredients.length, 12);
      expect(c.ingredients[3].amount, '4 tbsp');
      expect(c.ingredients[4].amount, '2 lb');
      expect(c.steps.length, 8);
      expect(c.tags, ['Main meals']);
    });

    test('capital C is cups', () {
      final all = Cookbook.parse(json, id);
      final e = all.firstWhere((r) => r.title == 'Etouffee');
      expect(e.ingredients.firstWhere((i) => i.name.startsWith('onion')).amount, '4 cup');
      expect(all.firstWhere((r) => r.title == 'Whiskey sauce').ingredients[0].amount, '1 cup');
    });

    test('timers found in steps', () {
      final r = Cookbook.parse(json, id).firstWhere((r) => r.title == 'Birria tacos');
      expect(r.steps.any((s) => s.timerSec >= 3 * 3600), true);
    });

    test('export then parse round-trips', () {
      const r = Recipe(id: '1', title: 'Soup', tags: ['Sides'], servings: '4', prepMin: 5, cookMin: 20,
          ingredients: [Ingredient('2 cups', 'water')], steps: [StepItem('Boil 10 minutes.')]);
      final back = Cookbook.parse(Cookbook.export([r]), id);
      expect(back.length, 1);
      expect(back[0].ingredients[0].amount, '2 cups');
      expect(back[0].steps[0].text, 'Boil 10 minutes.');
      expect(back[0].cookMin, 20);
    });

    test('ingredientLines form and BOM are accepted', () {
      final j = '﻿${jsonEncode({'kind': Cookbook.kind, 'recipes': [{'title': 'X', 'ingredientLines': ['4T parsley'], 'steps': ['Go.']}]})}';
      final r = Cookbook.parse(j, id).single;
      expect(r.ingredients[0].amount, '4 tbsp');
    });

    test('rejects other files with a readable message', () {
      expect(() => Cookbook.parse('{"hello":1}', id), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('cookbook'))));
      expect(() => Cookbook.parse('not json', id), throwsA(isA<FormatException>()));
    });
  });

  group('Recipe JSON', () {
    test('round-trips and matches the Android format', () {
      const r = Recipe(
        id: 'abc', title: 'T', description: 'd', servings: '2', prepMin: 1, cookMin: 2, tags: ['a'],
        cover: Photo('u1', d: 'drive1', n: 'note'),
        ingredients: [Ingredient('1', 'x')],
        steps: [StepItem('s', timerSec: 30, photo: Photo('u2'))],
        shared: true, updated: 5, driveId: 'dd', remoteMod: 9,
      );
      final j = r.toJson();
      expect(j['v'], 1);
      expect((j['steps'] as List).first['timerSec'], 30);
      final back = Recipe.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
      expect(back.cover!.d, 'drive1');
      expect(back.steps[0].photo!.u, 'u2');
      expect(back.steps[0].photo!.d, null);
      expect(back.shared, true);
      expect(back.remoteMod, 9);
      // an Android-written file with JSON null fields and missing keys
      final a = Recipe.fromJson({'v': 1, 'id': 'z', 'title': 'A', 'cover': null, 'driveId': null, 'steps': [{'text': 'x', 'timerSec': 0, 'photo': null}]});
      expect(a.cover, null);
      expect(a.steps.single.photo, null);
      expect(a.ingredients, isEmpty);
    });
  });
}
