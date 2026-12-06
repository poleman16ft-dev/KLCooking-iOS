import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config.dart';
import '../import/cookbook.dart';
import '../main.dart';
import '../util.dart';
import 'import_screen.dart';
import 'setup_guide.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final web = TextEditingController();
  final key = TextEditingController();
  bool loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loaded) return;
    loaded = true;
    final repo = AppScope.of(context).repo;
    web.text = repo.webBase;
    key.text = repo.apiKey;
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repo;
    return ListenableBuilder(
      listenable: repo,
      builder: (c, _) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          FilledButton(
            onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const SetupGuideScreen())),
            child: const Padding(padding: EdgeInsets.all(14), child: Text('Setup guide (start here)')),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Google Drive backup', style: Theme.of(c).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (!repo.tokens.available)
                  const Text('Not set up in this build yet. Everything else works. The setup guide shows how to turn on Google sign-in.')
                else if (!repo.connected)
                  OutlinedButton(
                    onPressed: repo.syncing ? null : () async {
                      final err = await repo.syncNow(interactive: true);
                      if (c.mounted) toast(c, err ?? 'Synced.');
                    },
                    child: repo.syncing ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Connect Google Drive'),
                  )
                else ...[
                  const Text('Connected', style: TextStyle(color: Color(0xFF4F7A3A), fontWeight: FontWeight.w600)),
                  if (repo.lastSync > 0) Text('Last sync: ${DateTime.fromMillisecondsSinceEpoch(repo.lastSync)}'.split('.').first),
                  if (repo.syncError != null) Text(repo.syncError!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
                  Row(children: [
                    TextButton(
                      onPressed: repo.syncing ? null : () async {
                        final err = await repo.syncNow(interactive: true);
                        if (c.mounted) toast(c, err ?? 'Synced.');
                      },
                      child: const Text('Sync now'),
                    ),
                    TextButton(onPressed: () => repo.disconnect(), child: const Text('Disconnect')),
                  ]),
                ],
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Cookbook', style: Theme.of(c).textTheme.titleMedium),
                const SizedBox(height: 4),
                const Text('Bring many recipes in at once, or save your whole cookbook as one file (no photos). Recipes already in the app are skipped.'),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  FilledButton(onPressed: () => _import(c, repo), child: const Text('Import cookbook')),
                  OutlinedButton(onPressed: () => _export(c, repo), child: const Text('Export cookbook')),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Sharing', style: Theme.of(c).textTheme.titleMedium),
                const SizedBox(height: 8),
                TextField(controller: web, decoration: const InputDecoration(labelText: 'Web address', hintText: 'https://klcooking.web.app/'), onChanged: (v) => repo.webBase = v),
                const SizedBox(height: 10),
                TextField(controller: key, decoration: const InputDecoration(labelText: 'Google API key', hintText: 'AIza…'), onChanged: (v) => repo.apiKey = v),
                TextButton(onPressed: () => launchUrl(Uri.parse('https://console.cloud.google.com/apis/credentials'), mode: LaunchMode.externalApplication), child: const Text('Open Google Cloud credentials page')),
              ]),
            ),
          ),
          TextButton(onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const SharedImportScreen())), child: const Text('Open a shared recipe by link')),
          const SizedBox(height: 16),
          Center(child: Text('KL Cooking for iOS v$kAppVersion', style: Theme.of(c).textTheme.bodyMedium)),
        ]),
      ),
    );
  }

  Future<void> _import(BuildContext c, repo) async {
    try {
      final res = await FilePicker.pickFiles(type: FileType.any);
      if (res.isEmpty || res.first.path == null) return;
      final bytes = await File(res.first.path!).readAsBytes();
      final r = await repo.importCookbook(utf8.decode(bytes, allowMalformed: true));
      if (c.mounted) toast(c, r.added == 0 && r.skipped > 0 ? 'Nothing new. All ${r.skipped} recipes are already in the app.' : 'Added ${r.added} recipes${r.skipped > 0 ? ' (${r.skipped} already here)' : ''}.');
      if (r.added > 0 && repo.connected) repo.syncNow(interactive: false);
    } on FormatException catch (e) {
      if (c.mounted) toast(c, e.message);
    } catch (e) {
      if (c.mounted) toast(c, "Couldn't read that file: $e");
    }
  }

  Future<void> _export(BuildContext c, repo) async {
    if (repo.recipes.isEmpty) {
      toast(c, 'No recipes to export yet.');
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/${Cookbook.fileName}');
      await f.writeAsString(repo.exportCookbook());
      await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/json')], subject: 'KL Cooking cookbook'));
    } catch (e) {
      if (c.mounted) toast(c, "Couldn't export: $e");
    }
  }
}
