import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../main.dart';
import '../models.dart';
import '../repo.dart';
import '../util.dart';
import '../widgets/photo_view.dart';
import 'editor.dart';

/// Paste a recipe, a link to a recipe page, or a Google Sheets link. Nothing is saved until Apply.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});
  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  final text = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> _find() async {
    final repo = AppScope.of(context).repo;
    setState(() { busy = true; error = null; });
    try {
      final got = await repo.lookupRecipe(text.text);
      if (!mounted) return;
      setState(() => busy = false);
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ImportPreview(imported: got)));
    } catch (e) {
      if (!mounted) return;
      setState(() { busy = false; error = '$e'.replaceFirst('Bad state: ', ''); });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Paste a recipe or link')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Paste the recipe text, a link to a recipe web page, or a link to a Google Sheet.'),
        const SizedBox(height: 12),
        TextField(controller: text, maxLines: 12, minLines: 6, decoration: const InputDecoration(hintText: 'Paste here')),
        Row(children: [
          TextButton.icon(
            icon: const Icon(Icons.content_paste),
            label: const Text('Paste'),
            onPressed: () async {
              final d = await Clipboard.getData('text/plain');
              if (d?.text != null) setState(() => text.text = d!.text!);
            },
          ),
        ]),
        if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: busy ? null : _find,
          child: Padding(padding: const EdgeInsets.all(14), child: busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Find recipe')),
        ),
      ]),
    );
  }
}

class ImportPreview extends StatelessWidget {
  final Imported imported;
  const ImportPreview({super.key, required this.imported});

  @override
  Widget build(BuildContext context) {
    final p = imported.parsed;
    return Scaffold(
      appBar: AppBar(title: const Text('Check what we found')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (imported.cover != null) ClipRRect(borderRadius: BorderRadius.circular(14), child: PhotoView(imported.cover, height: 180)),
        Text(p.title.isEmpty ? 'Untitled' : p.title, style: Theme.of(context).textTheme.titleLarge),
        if (p.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(p.description)),
        const SizedBox(height: 14),
        Text('Ingredients (${p.ingredients.length})', style: Theme.of(context).textTheme.titleMedium),
        if (p.ingredients.isEmpty) const Text('None found. You can add them after applying.'),
        for (final i in p.ingredients) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('${i.amount} ${i.name}'.trim())),
        const SizedBox(height: 14),
        Text('Steps (${p.steps.length})', style: Theme.of(context).textTheme.titleMedium),
        if (p.steps.isEmpty) const Text('None found. You can add them after applying.'),
        for (var n = 0; n < p.steps.length; n++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${n + 1}. ${p.steps[n].text}'),
              if (p.steps[n].timerSec > 0) Text('Timer ${fmtTimerWords(p.steps[n].timerSec)} added', style: const TextStyle(color: Color(0xFF4F7A3A))),
            ]),
          ),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Padding(padding: EdgeInsets.all(14), child: Text('Cancel')))),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: FilledButton(onPressed: () => _apply(context), child: const Padding(padding: EdgeInsets.all(14), child: Text('Apply to recipe')))),
        ]),
      ]),
    );
  }

  void _apply(BuildContext context) {
    final repo = AppScope.of(context).repo;
    final p = imported.parsed;
    final steps = <StepItem>[
      for (var i = 0; i < p.steps.length; i++)
        p.steps[i].copyWith(photo: i < imported.stepPhotos.length ? imported.stepPhotos[i] : null),
    ];
    final draft = Recipe(
      id: repo.newId(),
      title: p.title,
      description: p.description,
      servings: p.servings,
      prepMin: p.prepMin,
      cookMin: p.cookMin,
      tags: p.tags,
      cover: imported.cover,
      ingredients: p.ingredients,
      steps: steps,
    );
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => EditorScreen(draft: draft)));
  }
}

/// Open a recipe someone shared as a KL Cooking link.
class SharedImportScreen extends StatefulWidget {
  const SharedImportScreen({super.key});
  @override
  State<SharedImportScreen> createState() => _SharedImportScreenState();
}

class _SharedImportScreenState extends State<SharedImportScreen> {
  final link = TextEditingController();
  Recipe? found;
  bool busy = false;
  String? error;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repo;
    return Scaffold(
      appBar: AppBar(title: const Text('Open a shared recipe')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Paste a KL Cooking link someone sent you.'),
        const SizedBox(height: 10),
        TextField(controller: link, decoration: const InputDecoration(labelText: 'Recipe link')),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: busy ? null : () async {
            setState(() { busy = true; error = null; found = null; });
            try {
              final r = await repo.fetchShared(link.text);
              if (mounted) setState(() => found = r);
            } catch (e) {
              if (mounted) setState(() => error = '$e'.replaceFirst('Bad state: ', '').replaceFirst('Invalid argument(s): ', ''));
            } finally {
              if (mounted) setState(() => busy = false);
            }
          },
          child: const Padding(padding: EdgeInsets.all(12), child: Text('Find recipe')),
        ),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        if (found != null) ...[
          const SizedBox(height: 16),
          Text(found!.title, style: Theme.of(context).textTheme.titleLarge),
          Text('${found!.ingredients.length} ingredients · ${found!.steps.length} steps'),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () async {
              await repo.importShared(found!);
              if (context.mounted) { toast(context, 'Saved to your cookbook.'); Navigator.pop(context); }
            },
            child: const Padding(padding: EdgeInsets.all(12), child: Text('Save to my cookbook')),
          ),
        ],
      ]),
    );
  }
}
