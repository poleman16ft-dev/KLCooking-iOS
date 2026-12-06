import 'package:material_ui/material_ui.dart';
import '../main.dart';
import '../models.dart';
import '../timers.dart';
import '../util.dart';
import '../widgets/photo_view.dart';

/// Step-by-step cook mode: big text, several timers at once, screen kept awake by iOS while timers run.
class CookScreen extends StatefulWidget {
  final String id;
  const CookScreen({super.key, required this.id});
  @override
  State<CookScreen> createState() => _CookScreenState();
}

class _CookScreenState extends State<CookScreen> {
  int step = 0;
  bool done = false;
  final checked = <int>{};

  String _tid(Recipe r, int s) => '${r.id}#$s';

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final r = scope.repo.recipe(widget.id);
    if (r == null || r.steps.isEmpty) return const Scaffold(body: Center(child: Text('Nothing to cook.')));
    return ListenableBuilder(
      listenable: scope.timers,
      builder: (c, _) {
        final timers = scope.timers;
        if (done) return _Finish(r: r, onAgain: () => setState(() { done = false; step = 0; }));
        final s = r.steps[step];
        final tid = _tid(r, step);
        final t = timers.get(tid);
        return Scaffold(
          appBar: AppBar(
            title: Text('Step ${step + 1} of ${r.steps.length}'),
            actions: [IconButton(icon: const Icon(Icons.list_alt), tooltip: 'Ingredients', onPressed: () => _ingredients(c, r))],
          ),
          body: Column(children: [
            LinearProgressIndicator(value: (step + 1) / r.steps.length),
            if (timers.list.isNotEmpty) _TimerStrip(timers: timers),
            Expanded(
              child: ListView(padding: const EdgeInsets.all(20), children: [
                if (s.photo != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: ClipRRect(borderRadius: BorderRadius.circular(14), child: PhotoView(s.photo, height: 200))),
                Text(s.text, style: const TextStyle(fontSize: 26, height: 1.4)),
                const SizedBox(height: 20),
                if (s.timerSec > 0)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        const Icon(Icons.timer_outlined),
                        const SizedBox(width: 10),
                        Expanded(child: Text(t == null ? 'Timer ${fmtTimerWords(s.timerSec)}' : fmtClock(t.remaining(timers.clock())), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
                        if (t == null) FilledButton(onPressed: () => timers.start(tid, 'Step ${step + 1}: ${r.title}', s.timerSec), child: const Text('Start')),
                        if (t != null && t.running) OutlinedButton(onPressed: () => timers.pause(tid), child: const Text('Pause')),
                        if (t != null && !t.running && !t.finished) FilledButton(onPressed: () => timers.resume(tid), child: const Text('Resume')),
                        if (t != null && t.finished) FilledButton(onPressed: () => timers.dismiss(tid), child: const Text('Done')),
                        if (t != null && !t.finished) IconButton(icon: const Icon(Icons.close), onPressed: () => timers.dismiss(tid)),
                      ]),
                    ),
                  ),
              ]),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(children: [
                  Expanded(child: OutlinedButton(onPressed: step == 0 ? null : () => setState(() => step--), child: const Padding(padding: EdgeInsets.all(14), child: Text('Back')))),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: () => setState(() { if (step == r.steps.length - 1) { done = true; } else { step++; } }),
                      child: Padding(padding: const EdgeInsets.all(14), child: Text(step == r.steps.length - 1 ? 'Finish' : 'Next step')),
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        );
      },
    );
  }

  void _ingredients(BuildContext c, Recipe r) {
    showModalBottomSheet(
      context: c,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          builder: (_, sc) => ListView(controller: sc, children: [
            const Padding(padding: EdgeInsets.all(16), child: Text('Ingredients', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
            for (var i = 0; i < r.ingredients.length; i++)
              CheckboxListTile(
                value: checked.contains(i),
                onChanged: (v) { set(() { v == true ? checked.add(i) : checked.remove(i); }); },
                title: Text('${r.ingredients[i].amount} ${r.ingredients[i].name}'.trim()),
              ),
          ]),
        ),
      ),
    );
  }
}

class _TimerStrip extends StatelessWidget {
  final Timers timers;
  const _TimerStrip({required this.timers});
  @override
  Widget build(BuildContext context) {
    final now = timers.clock();
    return Container(
      color: Theme.of(context).colorScheme.secondaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Wrap(spacing: 8, children: [
        for (final t in timers.list)
          InputChip(
            avatar: Icon(t.finished ? Icons.alarm_on : Icons.timer, size: 18),
            label: Text('${t.label.split(':').first} ${t.finished ? 'DONE' : fmtClock(t.remaining(now))}'),
            onDeleted: () => timers.dismiss(t.id),
          ),
      ]),
    );
  }
}

class _Finish extends StatelessWidget {
  final Recipe r;
  final VoidCallback onAgain;
  const _Finish({required this.r, required this.onAgain});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.check_circle, size: 72, color: Color(0xFF4F7A3A)),
              const SizedBox(height: 12),
              Text('${r.title} is ready!', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 24),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Padding(padding: EdgeInsets.all(12), child: Text('Back to recipe'))),
              TextButton(onPressed: onAgain, child: const Text('Cook again')),
            ]),
          ),
        ),
      );
}
