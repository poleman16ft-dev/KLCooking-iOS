import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import '../import/recipe_import.dart';
import '../main.dart';
import '../models.dart';
import '../util.dart';
import '../widgets/photo_view.dart';

/// Create or edit a recipe. [draft] pre-fills a new recipe (from the importer).
class EditorScreen extends StatefulWidget {
  final String? id;
  final Recipe? draft;
  const EditorScreen({super.key, this.id, this.draft});
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _Ing {
  final amount = TextEditingController();
  final name = TextEditingController();
}

class _Step {
  final text = TextEditingController();
  final timer = TextEditingController(); // minutes
  Photo? photo;
}

class _EditorScreenState extends State<EditorScreen> {
  final title = TextEditingController();
  final desc = TextEditingController();
  final servings = TextEditingController();
  final prep = TextEditingController();
  final cook = TextEditingController();
  final tags = TextEditingController();
  Photo? cover;
  final ings = <_Ing>[];
  final steps = <_Step>[];
  late String recipeId;
  Recipe? base;
  bool loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loaded) return;
    loaded = true;
    final repo = AppScope.of(context).repo;
    base = widget.id != null ? repo.recipe(widget.id!) : widget.draft;
    recipeId = widget.id ?? widget.draft?.id ?? repo.newId();
    final r = base;
    if (r != null) {
      title.text = r.title;
      desc.text = r.description;
      servings.text = r.servings;
      prep.text = r.prepMin > 0 ? '${r.prepMin}' : '';
      cook.text = r.cookMin > 0 ? '${r.cookMin}' : '';
      tags.text = r.tags.join(', ');
      cover = r.cover;
      for (final i in r.ingredients) {
        ings.add(_Ing()..amount.text = i.amount..name.text = i.name);
      }
      for (final s in r.steps) {
        steps.add(_Step()..text.text = s.text..timer.text = s.timerSec > 0 ? _minText(s.timerSec) : ''..photo = s.photo);
      }
    }
    if (ings.isEmpty) ings.add(_Ing());
    if (steps.isEmpty) steps.add(_Step());
  }

  static String _minText(int sec) {
    final m = sec / 60;
    return m == m.roundToDouble() ? '${m.round()}' : m.toStringAsFixed(1);
  }

  Future<Photo?> _pick(ImageSource src) async {
    final repo = AppScope.of(context).repo;
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 2000);
      if (x == null) return null;
      final p = repo.importPhotoBytes(await x.readAsBytes());
      if (p == null && mounted) toast(context, "That file isn't a picture.");
      return p;
    } catch (e) {
      if (mounted) toast(context, "Couldn't get that photo: $e");
      return null;
    }
  }

  Future<ImageSource?> _source() => showModalBottomSheet<ImageSource>(
        context: context,
        builder: (c) => SafeArea(
          child: Wrap(children: [
            ListTile(leading: const Icon(Icons.photo_camera), title: const Text('Take a photo'), onTap: () => Navigator.pop(c, ImageSource.camera)),
            ListTile(leading: const Icon(Icons.photo_library), title: const Text('Choose from library'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
          ]),
        ),
      );

  Recipe _build() {
    int n(String s) => int.tryParse(s.trim()) ?? 0;
    return Recipe(
      id: recipeId,
      title: title.text.trim(),
      description: desc.text.trim(),
      servings: servings.text.trim(),
      prepMin: n(prep.text),
      cookMin: n(cook.text),
      tags: parseTags(tags.text),
      cover: cover,
      ingredients: [for (final i in ings) if (i.name.text.trim().isNotEmpty || i.amount.text.trim().isNotEmpty) Ingredient(i.amount.text.trim(), i.name.text.trim())],
      steps: [
        for (final s in steps)
          if (s.text.text.trim().isNotEmpty)
            StepItem(s.text.text.trim(), timerSec: ((double.tryParse(s.timer.text.trim()) ?? 0) * 60).round(), photo: s.photo)
      ],
      shared: base?.shared ?? false,
      driveId: base?.driveId,
      remoteMod: base?.remoteMod ?? 0,
    );
  }

  Future<void> _save() async {
    final r = _build();
    if (r.title.isEmpty) {
      toast(context, 'Give the recipe a title first.');
      return;
    }
    final repo = AppScope.of(context).repo;
    await repo.save(r);
    if (!mounted) return;
    Navigator.pop(context);
    if (repo.connected) repo.syncNow(interactive: false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.id == null ? 'New recipe' : 'Edit recipe'),
        actions: [TextButton(onPressed: _save, child: const Text('Save'))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 60), children: [
        if (cover != null) ClipRRect(borderRadius: BorderRadius.circular(16), child: PhotoView(cover, height: 180)),
        Row(children: [
          TextButton.icon(
            icon: const Icon(Icons.add_a_photo_outlined),
            label: Text(cover == null ? 'Add cover photo' : 'Change photo'),
            onPressed: () async {
              final s = await _source();
              if (s == null) return;
              final p = await _pick(s);
              if (p != null) setState(() => cover = p);
            },
          ),
          if (cover != null) TextButton(onPressed: () => setState(() => cover = null), child: const Text('Remove')),
        ]),
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Title'), textCapitalization: TextCapitalization.words),
        const SizedBox(height: 12),
        TextField(controller: desc, decoration: const InputDecoration(labelText: 'Description'), maxLines: null, minLines: 2),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TextField(controller: servings, decoration: const InputDecoration(labelText: 'Servings'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: prep, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Prep (min)'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: cook, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cook (min)'))),
        ]),
        const SizedBox(height: 12),
        TextField(controller: tags, decoration: const InputDecoration(labelText: 'Tags (comma separated)')),
        const SizedBox(height: 20),
        Text('Ingredients', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        for (var i = 0; i < ings.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              SizedBox(width: 100, child: TextField(controller: ings[i].amount, decoration: const InputDecoration(hintText: 'Amount', isDense: true))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: ings[i].name, decoration: const InputDecoration(hintText: 'Ingredient', isDense: true))),
              IconButton(icon: const Icon(Icons.close), tooltip: 'Remove', onPressed: () => setState(() => ings.removeAt(i))),
            ]),
          ),
        TextButton.icon(icon: const Icon(Icons.add), label: const Text('Add ingredient'), onPressed: () => setState(() => ings.add(_Ing()))),
        const SizedBox(height: 12),
        Text('Steps', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        for (var i = 0; i < steps.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('Step ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  const Spacer(),
                  IconButton(icon: const Icon(Icons.arrow_upward), onPressed: i == 0 ? null : () => setState(() => steps.insert(i - 1, steps.removeAt(i)))),
                  IconButton(icon: const Icon(Icons.arrow_downward), onPressed: i == steps.length - 1 ? null : () => setState(() => steps.insert(i + 1, steps.removeAt(i)))),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => steps.removeAt(i))),
                ]),
                TextField(controller: steps[i].text, decoration: const InputDecoration(hintText: 'What to do'), maxLines: null, minLines: 2),
                const SizedBox(height: 8),
                Row(children: [
                  SizedBox(width: 130, child: TextField(controller: steps[i].timer, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Timer (min)', isDense: true))),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    icon: const Icon(Icons.timer_outlined),
                    label: const Text('Find time'),
                    onPressed: () {
                      final s = RecipeImport.timerSeconds(steps[i].text.text);
                      if (s > 0) setState(() => steps[i].timer.text = _minText(s));
                    },
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(steps[i].photo == null ? Icons.add_a_photo_outlined : Icons.image),
                    onPressed: () async {
                      final s = await _source();
                      if (s == null) return;
                      final p = await _pick(s);
                      if (p != null) setState(() => steps[i].photo = p);
                    },
                  ),
                ]),
                if (steps[i].photo != null) ...[
                  ClipRRect(borderRadius: BorderRadius.circular(10), child: PhotoView(steps[i].photo, height: 140)),
                  TextButton(onPressed: () => setState(() => steps[i].photo = null), child: const Text('Remove photo')),
                ],
              ]),
            ),
          ),
        TextButton.icon(icon: const Icon(Icons.add), label: const Text('Add step'), onPressed: () => setState(() => steps.add(_Step()))),
      ]),
    );
  }
}
