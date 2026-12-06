import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:klcooking/auth.dart';
import 'package:klcooking/main.dart';
import 'package:klcooking/models.dart';
import 'package:klcooking/repo.dart';
import 'package:klcooking/storage.dart';
import 'package:klcooking/timers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Toks implements TokenSource {
  final String? t;
  Toks([this.t]);
  @override
  bool get available => t != null;
  @override
  Future<String?> token(List<String> scopes, {required bool interactive}) async => t;
  @override
  Future<void> signOut() async {}
}

class FakeAlarm implements AlarmScheduler {
  final log = <String>[];
  @override
  Future<void> schedule(String id, String label, DateTime at) async => log.add('schedule $id');
  @override
  Future<void> cancel(String id) async => log.add('cancel $id');
}

const sheetUrl = 'https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit?gid=7#gid=7';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('klc'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<Repo> make(http.Client web, [TokenSource? t]) async {
    SharedPreferences.setMockInitialValues({});
    return Repo(LocalData(tmp), t ?? Toks(), await SharedPreferences.getInstance(), web: web);
  }

  group('link import', () {
    test('public Google Sheet (CSV export) becomes a recipe with a source line', () async {
      final repo = await make(MockClient((r) async {
        expect(r.url.host, 'docs.google.com');
        expect(r.url.queryParameters['gid'], '7');
        return http.Response('crab cakes\n\n"1 med onion diced"\n4T parsley\n2# claw crab meat\n\nmethod\n1. mix\n2. bake 20 minutes\n', 200);
      }));
      final got = await repo.lookupRecipe(sheetUrl);
      expect(got.parsed.title, 'crab cakes');
      expect(got.parsed.ingredients[1].amount, '4 tbsp');
      expect(got.parsed.ingredients[2].amount, '2 lb');
      expect(got.parsed.steps[1].timerSec, 1200);
      expect(got.parsed.description.contains('Source: https://docs.google.com/spreadsheets/d/'), true);
      expect(got.fromLink, true);
    });

    test('private sheet: sign-in reads the right tab through the Sheets API', () async {
      final calls = <String>[];
      final repo = await make(
        MockClient((r) async {
          calls.add(r.url.toString());
          if (r.url.host == 'docs.google.com') return http.Response('<html>sign in</html>', 200);
          expect(r.headers['Authorization'], 'Bearer sheetstok');
          if (r.url.path.endsWith('/values/${Uri.encodeComponent("'Tab Two'!A1:Z500")}')) {
            return http.Response('{"values":[["Ingredients","Steps"],["2 cups rice","Rinse."],["1 tsp salt","Boil 15 minutes."]]}', 200);
          }
          return http.Response('{"sheets":[{"properties":{"sheetId":0,"title":"First"}},{"properties":{"sheetId":7,"title":"Tab Two"}}]}', 200);
        }),
        Toks('sheetstok'),
      );
      final got = await repo.lookupRecipe(sheetUrl);
      expect(got.parsed.ingredients.length, 2);
      expect(got.parsed.steps[1].timerSec, 900);
    });

    test('private sheet without sign-in gives a clear message', () async {
      final repo = await make(MockClient((r) async => http.Response('<html></html>', 200)));
      await expectLater(repo.lookupRecipe(sheetUrl), throwsA(predicate((e) => '$e'.contains('Anyone with the link'))));
    });

    test('recipe web page: JSON-LD, cover photo downloaded and shrunk', () async {
      final png = img.encodePng(img.Image(width: 2400, height: 1200));
      final repo = await make(MockClient((r) async {
        if (r.url.path.endsWith('.jpg')) return http.Response.bytes(png, 200);
        return http.Response(
            '<script type="application/ld+json">{"@type":"Recipe","name":"Toast","image":"/p/t.jpg","recipeIngredient":["2 slices bread"],"recipeInstructions":["Toast 2 minutes."]}</script>',
            200);
      }));
      final got = await repo.lookupRecipe('https://site.example/r/toast');
      expect(got.parsed.title, 'Toast');
      expect(got.cover, isNotNull);
      final f = repo.data.photoFile(got.cover!.u);
      final im = img.decodeJpg(f.readAsBytesSync())!;
      expect(im.width, 1600);
      expect(im.height, 800);
    });

    test('page errors give friendly messages', () async {
      final repo = await make(MockClient((r) async => http.Response('nope', 403)));
      await expectLater(repo.lookupRecipe('https://site.example/x'), throwsA(predicate((e) => '$e'.contains("wouldn't open"))));
      final repo2 = await make(MockClient((r) async => http.Response('<html>no recipe</html>', 200)));
      await expectLater(repo2.lookupRecipe('https://site.example/x'), throwsA(predicate((e) => '$e'.contains("Couldn't find a recipe"))));
    });

    test('share link parsing', () {
      expect(Repo.parseShareId('https://klcooking.web.app/#r=1AbCdEfGhIjKlMnOpQrSt'), '1AbCdEfGhIjKlMnOpQrSt');
      expect(Repo.parseShareId('hello'), null);
    });
  });

  group('Timers', () {
    test('several timers run, finish in order, pause and resume keep time', () {
      var now = 1000000;
      final alarm = FakeAlarm();
      var rings = 0;
      final t = Timers(scheduler: alarm, clock: () => now, onRing: () => rings++);
      t.start('a', 'Step 1', 60);
      t.start('b', 'Step 2', 120);
      expect(t.list.length, 2);
      now += 30000;
      expect(t.tick(), false);
      expect(t.get('a')!.remaining(now), 30000);
      t.pause('b');
      now += 40000;
      expect(t.tick(), true);
      expect(t.get('a')!.finished, true);
      expect(t.get('b')!.remaining(now), 90000);
      t.resume('b');
      now += 91000;
      t.tick();
      expect(t.get('b')!.finished, true);
      expect(rings, 2);
      t.dismiss('a');
      expect(t.list.map((e) => e.id), ['b']);
      expect(alarm.log, containsAll(['schedule a', 'schedule b', 'cancel b', 'cancel a']));
      t.dispose();
    });

    test('clock text', () {
      expect(fmtClock(65000), '01:05');
      expect(fmtClock(3661000), '1:01:01');
      expect(fmtClock(0), '00:00');
    });
  });

  group('screens', () {
    Future<(Repo, Timers)> boot() async {
      final repo = await make(MockClient((r) async => http.Response('', 404)));
      return (repo, Timers(scheduler: FakeAlarm()));
    }

    testWidgets('home lists recipes, searches by ingredient, filters by tag', (tester) async {
      final (repo, timers) = await boot();
      await repo.save(const Recipe(id: '1', title: 'Chili', tags: ['Main meals'], ingredients: [Ingredient('1', 'kidney beans')]));
      await repo.save(const Recipe(id: '2', title: 'Brownies', tags: ['Desserts'], ingredients: [Ingredient('1 cup', 'sugar')]));
      await tester.pumpWidget(KLCookingApp(repo: repo, timers: timers));
      expect(find.text('Chili'), findsOneWidget);
      expect(find.text('Brownies'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'sugar');
      await tester.pump();
      expect(find.text('Chili'), findsNothing);
      expect(find.text('Brownies'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilterChip, 'Main meals'));
      await tester.pump();
      expect(find.text('Brownies'), findsNothing);
      expect(find.text('Chili'), findsOneWidget);
    });

    testWidgets('empty home explains what to do', (tester) async {
      final (repo, timers) = await boot();
      await tester.pumpWidget(KLCookingApp(repo: repo, timers: timers));
      expect(find.textContaining('No recipes yet'), findsOneWidget);
      expect(find.text('New recipe'), findsOneWidget);
    });

    testWidgets('new recipe: type, save, appears on home and on disk', (tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (repo, timers) = await boot();
      await tester.pumpWidget(KLCookingApp(repo: repo, timers: timers));
      await tester.tap(find.text('New recipe'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Test Soup');
      await tester.enterText(find.widgetWithText(TextField, 'Ingredient').first, 'water');
      await tester.enterText(find.widgetWithText(TextField, 'What to do'), 'Boil 10 minutes.');
      await tester.tap(find.text('Find time'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Test Soup'), findsOneWidget);
      final r = repo.recipes.single;
      expect(r.title, 'Test Soup');
      expect(r.ingredients.single.name, 'water');
      expect(r.steps.single.timerSec, 600);
      expect(repo.data.state().dirty, {r.id});
    });

    testWidgets('saving without a title is refused', (tester) async {
      final (repo, timers) = await boot();
      await tester.pumpWidget(KLCookingApp(repo: repo, timers: timers));
      await tester.tap(find.text('New recipe'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('Give the recipe a title first.'), findsOneWidget);
      expect(repo.recipes, isEmpty);
    });

    testWidgets('detail shows ingredients and steps; cook mode steps and starts a timer', (tester) async {
      final (repo, timers) = await boot();
      await repo.save(const Recipe(
          id: '1', title: 'Eggs', ingredients: [Ingredient('2', 'eggs')],
          steps: [StepItem('Boil for 5 minutes.', timerSec: 300), StepItem('Peel.')]));
      await tester.pumpWidget(KLCookingApp(repo: repo, timers: timers));
      await tester.tap(find.text('Eggs'));
      await tester.pumpAndSettle();
      expect(find.text('eggs'), findsOneWidget);
      expect(find.textContaining('1. Boil for 5 minutes.'), findsOneWidget);
      await tester.tap(find.text('Start cooking'));
      await tester.pumpAndSettle();
      expect(find.text('Step 1 of 2'), findsOneWidget);
      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(timers.list.single.running, true);
      expect(find.textContaining('05:00'), findsWidgets);
      await tester.tap(find.text('Next step'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 2'), findsOneWidget);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Eggs is ready'), findsOneWidget);
      timers.dispose();
    });

    testWidgets('settings shows the cookbook card and says Drive is not set up when there is no client id', (tester) async {
      final (repo, timers) = await boot();
      await tester.pumpWidget(KLCookingApp(repo: repo, timers: timers));
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Import cookbook'), findsOneWidget);
      expect(find.text('Export cookbook'), findsOneWidget);
      expect(find.textContaining('Not set up in this build yet'), findsOneWidget);
    });

    testWidgets('paste screen: find a recipe from text and reach the preview, then Apply opens the editor prefilled', (tester) async {
      final (repo, timers) = await boot();
      await tester.pumpWidget(KLCookingApp(repo: repo, timers: timers));
      await tester.tap(find.byIcon(Icons.content_paste));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Toast\nIngredients\n2 slices bread\nMethod\n1. Toast 2 minutes.');
      await tester.tap(find.text('Find recipe'));
      await tester.pumpAndSettle();
      expect(find.text('Check what we found'), findsOneWidget);
      expect(find.textContaining('Timer 2 min added'), findsOneWidget);
      await tester.tap(find.text('Apply to recipe'));
      await tester.pumpAndSettle();
      expect(find.text('New recipe'), findsWidgets);
      expect(find.widgetWithText(TextField, 'Title'), findsOneWidget);
      final title = tester.widget<TextField>(find.widgetWithText(TextField, 'Title'));
      expect(title.controller!.text, 'Toast');
    });
  });
}
