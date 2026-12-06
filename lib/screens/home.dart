import 'package:material_ui/material_ui.dart';
import '../main.dart';
import '../models.dart';
import '../theme.dart';
import '../util.dart';
import '../widgets/photo_view.dart';
import 'detail.dart';
import 'editor.dart';
import 'import_screen.dart';
import 'settings.dart';

bool recipeMatches(Recipe r, String q) {
  final s = q.trim().toLowerCase();
  if (s.isEmpty) return true;
  return r.title.toLowerCase().contains(s) ||
      r.tags.any((t) => t.toLowerCase().contains(s)) ||
      r.ingredients.any((i) => i.name.toLowerCase().contains(s));
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String q = '';
  String? tag;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.repo,
      builder: (c, _) {
        final all = scope.repo.recipes;
        final tags = {for (final r in all) ...r.tags}.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        final shown = all.where((r) => recipeMatches(r, q) && (tag == null || r.tags.contains(tag))).toList();
        return Scaffold(
          appBar: AppBar(
            title: const Text('KL Cooking', style: TextStyle(color: tomato, fontWeight: FontWeight.bold)),
            actions: [
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const SettingsScreen())),
              ),
            ],
          ),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                decoration: const InputDecoration(hintText: 'Search title, tag or ingredient', prefixIcon: Icon(Icons.search), isDense: true),
                onChanged: (v) => setState(() => q = v),
              ),
            ),
            if (tags.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  for (final t in tags)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FilterChip(label: Text(t), selected: tag == t, onSelected: (v) => setState(() => tag = v ? t : null)),
                    ),
                ]),
              ),
            Expanded(
              child: all.isEmpty
                  ? const _Empty()
                  : shown.isEmpty
                      ? const Center(child: Text('No recipes match.'))
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                          itemCount: shown.length,
                          itemBuilder: (c, i) => _RecipeCard(shown[i]),
                        ),
            ),
          ]),
          floatingActionButton: Row(mainAxisSize: MainAxisSize.min, children: [
            FloatingActionButton.small(
              heroTag: 'paste',
              tooltip: 'Paste a recipe or link',
              backgroundColor: Theme.of(c).colorScheme.secondaryContainer,
              onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const ImportScreen())),
              child: const Icon(Icons.content_paste),
            ),
            const SizedBox(width: 10),
            FloatingActionButton.extended(
              heroTag: 'new',
              onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const EditorScreen())),
              icon: const Icon(Icons.add),
              label: const Text('New recipe'),
            ),
          ]),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('No recipes yet.\nTap New recipe, paste one from a link, or import a cookbook in Settings.', textAlign: TextAlign.center),
        ),
      );
}

class _RecipeCard extends StatelessWidget {
  final Recipe r;
  const _RecipeCard(this.r);

  @override
  Widget build(BuildContext context) {
    final meta = [if (r.totalMin > 0) fmtMinutes(r.totalMin), if (r.servings.isNotEmpty) 'Serves ${r.servings}'].join(' · ');
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(id: r.id))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (r.cover != null) PhotoView(r.cover, height: 150),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.title.isEmpty ? 'Untitled' : r.title, style: Theme.of(context).textTheme.titleMedium),
              if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(meta, style: Theme.of(context).textTheme.bodyMedium)),
              if (r.tags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(spacing: 6, runSpacing: 4, children: [for (final t in r.tags) Chip(label: Text(t, style: const TextStyle(fontSize: 12)), visualDensity: VisualDensity.compact, padding: EdgeInsets.zero)]),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
