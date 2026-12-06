import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../main.dart';
import '../models.dart';
import '../util.dart';
import '../widgets/photo_view.dart';
import 'cook.dart';
import 'editor.dart';

class DetailScreen extends StatelessWidget {
  final String id;
  const DetailScreen({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repo;
    return ListenableBuilder(
      listenable: repo,
      builder: (c, _) {
        final r = repo.recipe(id);
        if (r == null) return const Scaffold(body: Center(child: Text('Recipe not found.')));
        final meta = [
          if (r.prepMin > 0) 'Prep ${fmtMinutes(r.prepMin)}',
          if (r.cookMin > 0) 'Cook ${fmtMinutes(r.cookMin)}',
          if (r.servings.isNotEmpty) 'Serves ${r.servings}',
        ].join(' · ');
        return Scaffold(
          appBar: AppBar(actions: [
            IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => EditorScreen(id: r.id)))),
            PopupMenuButton<String>(
              onSelected: (v) => _menu(c, repo, r, v),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'share', child: Text('Share link')),
                if (r.shared) const PopupMenuItem(value: 'unshare', child: Text('Stop sharing')),
                const PopupMenuItem(value: 'text', child: Text('Share as text')),
                const PopupMenuItem(value: 'delete', child: Text('Delete recipe')),
              ],
            ),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 120), children: [
            if (r.cover != null) ClipRRect(borderRadius: BorderRadius.circular(16), child: PhotoView(r.cover, height: 220)),
            const SizedBox(height: 12),
            Text(r.title.isEmpty ? 'Untitled' : r.title, style: Theme.of(c).textTheme.titleLarge?.copyWith(fontSize: 28)),
            if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(meta)),
            if (r.tags.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, children: [for (final t in r.tags) Chip(label: Text(t), visualDensity: VisualDensity.compact)])),
            if (r.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: SelectableText(r.description)),
            const SizedBox(height: 20),
            Text('Ingredients', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final i in r.ingredients)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 96, child: Text(i.amount, style: const TextStyle(fontWeight: FontWeight.w600))),
                  Expanded(child: Text(i.name)),
                ]),
              ),
            const SizedBox(height: 20),
            Text('Steps', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 8),
            for (var n = 0; n < r.steps.length; n++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${n + 1}. ${r.steps[n].text}', style: Theme.of(c).textTheme.bodyLarge),
                  if (r.steps[n].timerSec > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Timer ${fmtTimerWords(r.steps[n].timerSec)}', style: const TextStyle(color: Color(0xFF4F7A3A)))),
                  if (r.steps[n].photo != null) Padding(padding: const EdgeInsets.only(top: 8), child: ClipRRect(borderRadius: BorderRadius.circular(12), child: PhotoView(r.steps[n].photo, height: 180))),
                ]),
              ),
          ]),
          floatingActionButton: r.steps.isEmpty
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => CookScreen(id: r.id))),
                  icon: const Icon(Icons.restaurant),
                  label: const Text('Start cooking'),
                ),
        );
      },
    );
  }

  Future<void> _menu(BuildContext c, repo, Recipe r, String v) async {
    switch (v) {
      case 'share':
        try {
          final url = await repo.share(r.id);
          await SharePlus.instance.share(ShareParams(text: url));
        } catch (e) {
          if (c.mounted) toast(c, '$e'.replaceFirst('Bad state: ', ''));
        }
      case 'unshare':
        try {
          await repo.unshare(r.id);
          if (c.mounted) toast(c, 'Sharing is off.');
        } catch (e) {
          if (c.mounted) toast(c, '$e'.replaceFirst('Bad state: ', ''));
        }
      case 'text':
        await SharePlus.instance.share(ShareParams(text: recipeAsText(r)));
      case 'delete':
        final ok = await showDialog<bool>(
          context: c,
          builder: (d) => AlertDialog(
            title: const Text('Delete this recipe?'),
            content: const Text("It will also be removed from your Google Drive. This can't be undone."),
            actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep')), TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete'))],
          ),
        );
        if (ok == true) {
          await repo.delete(r.id);
          if (c.mounted) Navigator.pop(c);
        }
    }
  }
}

String recipeAsText(Recipe r) {
  final b = StringBuffer(r.title)..writeln();
  if (r.servings.isNotEmpty) b.writeln('Serves ${r.servings}');
  if (r.description.isNotEmpty) b..writeln()..writeln(r.description);
  b..writeln()..writeln('Ingredients');
  for (final i in r.ingredients) {
    b.writeln('${i.amount} ${i.name}'.trim());
  }
  b..writeln()..writeln('Steps');
  for (var n = 0; n < r.steps.length; n++) {
    b.writeln('${n + 1}. ${r.steps[n].text}');
  }
  return b.toString().trim();
}
