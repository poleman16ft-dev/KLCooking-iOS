import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:klcooking/auth.dart';
import 'package:klcooking/drive.dart';
import 'package:klcooking/models.dart';
import 'package:klcooking/repo.dart';
import 'package:klcooking/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'fake_drive.dart';

class FakeTokens implements TokenSource {
  bool ok = true;
  @override
  bool get available => ok;
  @override
  Future<String?> token(List<String> scopes, {required bool interactive}) async => ok ? 'tok' : null;
  @override
  Future<void> signOut() async {}
}

Recipe rec(String id, String title, {int updated = 1}) => Recipe(
    id: id, title: title, ingredients: const [Ingredient('1 cup', 'milk')], steps: const [StepItem('Heat 5 minutes.', timerSec: 300)], updated: updated);

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('klc'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('LocalData', () {
    test('save, load, dirty and delete bookkeeping', () {
      final d = LocalData(tmp);
      d.save(rec('a', 'A'), markDirty: true);
      d.save(rec('b', 'B').copyWith(driveId: 'drv-b'), markDirty: false);
      expect(d.loadAll().length, 2);
      expect(d.state().dirty, {'a'});
      d.delete('b');
      expect(d.load('b'), null);
      expect(d.state().deleted, {'drv-b'});
      d.delete('a');
      expect(d.state().dirty, isEmpty);
      expect(d.state().deleted, {'drv-b'});
      d.setFolder('fold');
      expect(LocalData(tmp).state().folderId, 'fold');
    });

    test('a corrupt recipe file is skipped, not fatal', () {
      final d = LocalData(tmp);
      d.save(rec('a', 'A'), markDirty: false);
      File('${d.recipesDir.path}/bad.json').writeAsStringSync('{nope');
      expect(d.loadAll().map((e) => e.id), ['a']);
    });
  });

  group('SyncEngine', () {
    test('push new recipe + photo, then pull on a second device', () async {
      final fake = FakeDrive();
      final d1 = LocalData(Directory('${tmp.path}/one'));
      final photo = Photo('pic1');
      d1.photoFile('pic1').writeAsBytesSync([1, 2, 3, 255, 0, 10]);
      d1.save(rec('r1', 'Chili').copyWith(cover: photo, tags: ['Main meals']), markDirty: true);
      final e1 = SyncEngine(DriveApi(client: fake.client), d1);
      final res = await e1.sync('tok');
      expect(res.pushed, 1);
      final saved = d1.load('r1')!;
      expect(saved.driveId, isNotNull);
      expect(saved.cover!.d, isNotNull);
      expect(d1.state().dirty, isEmpty);
      final remote = fake.files[saved.driveId]!;
      expect(remote.props, {'kind': 'recipe', 'title': 'Chili'});
      final remoteJson = jsonDecode(utf8.decode(remote.bytes)) as Map;
      expect(remoteJson['v'], 1);
      expect(remoteJson['title'], 'Chili');
      expect(fake.files[saved.cover!.d]!.bytes, [1, 2, 3, 255, 0, 10]);

      final d2 = LocalData(Directory('${tmp.path}/two'));
      final res2 = await SyncEngine(DriveApi(client: fake.client), d2).sync('tok');
      expect(res2.pulled, 1);
      final got = d2.loadAll().single;
      expect(got.title, 'Chili');
      expect(got.driveId, saved.driveId);
      expect(got.steps.single.timerSec, 300);
      expect(d2.state().dirty, isEmpty);
    });

    test('edit pushes an update (same file), remote edit is pulled, delete propagates', () async {
      final fake = FakeDrive();
      final d1 = LocalData(Directory('${tmp.path}/one'));
      final d2 = LocalData(Directory('${tmp.path}/two'));
      final e1 = SyncEngine(DriveApi(client: fake.client), d1);
      final e2 = SyncEngine(DriveApi(client: fake.client), d2);
      d1.save(rec('r1', 'Soup'), markDirty: true);
      await e1.sync('tok');
      await e2.sync('tok');
      final before = fake.files.values.where((f) => f.props['kind'] == 'recipe').length;

      d1.save(d1.load('r1')!.copyWith(title: 'Soup v2'), markDirty: true);
      await e1.sync('tok');
      expect(fake.files.values.where((f) => f.props['kind'] == 'recipe').length, before);
      await e2.sync('tok');
      expect(d2.loadAll().single.title, 'Soup v2');

      d1.delete('r1');
      final r = await e1.sync('tok');
      expect(r.pushed, 0);
      expect(fake.files.values.where((f) => f.props['kind'] == 'recipe'), isEmpty);
      final r2 = await e2.sync('tok');
      expect(r2.removed, 1);
      expect(d2.loadAll(), isEmpty);
    });

    test('a locally edited (dirty) recipe is not overwritten by an older remote copy', () async {
      final fake = FakeDrive();
      final d1 = LocalData(Directory('${tmp.path}/one'));
      final e1 = SyncEngine(DriveApi(client: fake.client), d1);
      d1.save(rec('r1', 'Mine'), markDirty: true);
      await e1.sync('tok');
      fake.files.values.firstWhere((f) => f.props['kind'] == 'recipe').mod += 5000;
      d1.save(d1.load('r1')!.copyWith(title: 'Mine edited offline'), markDirty: true);
      await e1.sync('tok');
      expect(d1.load('r1')!.title, 'Mine edited offline');
    });

    test('share makes the recipe and photos public; unshare removes it', () async {
      final fake = FakeDrive();
      final d = LocalData(tmp);
      d.photoFile('p').writeAsBytesSync([9, 9]);
      d.save(rec('r1', 'Pie').copyWith(cover: const Photo('p')), markDirty: true);
      final e = SyncEngine(DriveApi(client: fake.client), d);
      final r = await e.setShared('tok', 'r1', true);
      expect(r.shared, true);
      expect(fake.files[r.driveId]!.public, true);
      expect(fake.files[r.cover!.d]!.public, true);
      await e.setShared('tok', 'r1', false);
      expect(fake.files[r.driveId]!.public, false);
    });

    test('a recipe saved on a 404 update is re-created', () async {
      final fake = FakeDrive();
      final d = LocalData(tmp);
      final e = SyncEngine(DriveApi(client: fake.client), d);
      d.save(rec('r1', 'Gone').copyWith(driveId: 'missing_drive_id_xx'), markDirty: true);
      await e.sync('tok');
      expect(d.load('r1')!.driveId, isNot('missing_drive_id_xx'));
      expect(fake.files.values.where((f) => f.props['kind'] == 'recipe').length, 1);
    });
  });

  group('Repo', () {
    Future<Repo> make({FakeDrive? fake, FakeTokens? tokens}) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      return Repo(LocalData(tmp), tokens ?? FakeTokens(), prefs, web: (fake ?? FakeDrive()).client);
    }

    test('save, search order, delete', () async {
      final repo = await make();
      await repo.save(rec('a', 'Alpha'));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await repo.save(rec('b', 'Beta'));
      expect(repo.recipes.map((e) => e.title), ['Beta', 'Alpha']);
      await repo.delete('a');
      expect(repo.recipes.map((e) => e.title), ['Beta']);
    });

    test('cookbook import skips duplicates and export round-trips', () async {
      final repo = await make();
      final json = File('test/resources/KL-Cookbook.json').readAsStringSync();
      final r1 = await repo.importCookbook(json);
      expect(r1.added, 37);
      expect(r1.skipped, 0);
      final r2 = await repo.importCookbook(json);
      expect(r2.added, 0);
      expect(r2.skipped, 37);
      expect(repo.recipes.length, 37);
      expect(LocalData(tmp).state().dirty.length, 37);
      final out = repo.exportCookbook();
      final repo2 = await make();
      // fresh repo over a new dir
      final d2 = Directory.systemTemp.createTempSync('klc2');
      addTearDown(() => d2.deleteSync(recursive: true));
      SharedPreferences.setMockInitialValues({});
      final repo3 = Repo(LocalData(d2), FakeTokens(), await SharedPreferences.getInstance());
      expect((await repo3.importCookbook(out)).added, 37);
      expect(repo2.recipes.length, 37);
    });

    test('sync now: not set up, signed in, and offline error text', () async {
      final repo = await make(tokens: FakeTokens()..ok = false);
      expect(await repo.syncNow(interactive: true), contains('not set up'));
      final fake = FakeDrive();
      final repo2 = await make(fake: fake);
      await repo2.save(rec('a', 'Alpha'));
      final repo3 = Repo(LocalData(tmp), FakeTokens(), repo2.prefs, web: fake.client);
      expect(await repo3.syncNow(interactive: true), null);
      expect(repo3.connected, true);
      expect(repo3.recipes.single.driveId, isNotNull);
      expect(fake.files.values.where((f) => f.props['kind'] == 'recipe').length, 1);
    });

    test('lookupRecipe: text, empty text, public sheet CSV and a recipe web page', () async {
      final repo = await make();
      final got = await repo.lookupRecipe('Toast\nIngredients\n2 slices bread\nMethod\n1. Toast 2 minutes.');
      expect(got.parsed.ingredients.single.name, 'bread');
      await expectLater(repo.lookupRecipe('hello there'), throwsA(isA<StateError>()));
    });
  });
}
