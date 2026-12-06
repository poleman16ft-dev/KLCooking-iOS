import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth.dart';
import 'repo.dart';
import 'screens/home.dart';
import 'storage.dart';
import 'theme.dart';
import 'timers.dart';
import 'dart:io';

class AppScope extends InheritedWidget {
  final Repo repo;
  final Timers timers;
  const AppScope({super.key, required this.repo, required this.timers, required super.child});

  static AppScope of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope old) => repo != old.repo || timers != old.timers;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationDocumentsDirectory();
  final prefs = await SharedPreferences.getInstance();
  final repo = Repo(LocalData(Directory('${dir.path}/klcooking')), GoogleTokens(), prefs);
  final timers = Timers(scheduler: LocalNotificationScheduler());
  runApp(KLCookingApp(repo: repo, timers: timers));
  if (repo.connected) repo.syncNow(interactive: false);
}

class KLCookingApp extends StatelessWidget {
  final Repo repo;
  final Timers timers;
  const KLCookingApp({super.key, required this.repo, required this.timers});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      repo: repo,
      timers: timers,
      child: MaterialApp(
        title: 'KL Cooking',
        debugShowCheckedModeBanner: false,
        theme: klTheme(),
        home: const HomeScreen(),
      ),
    );
  }
}
