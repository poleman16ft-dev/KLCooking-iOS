import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class KTimer {
  final String id;
  final String label;
  final int totalMs;
  final int endAt; // wall clock, valid while running
  final int remainingMs; // valid while paused/finished
  final bool running;
  final bool finished;
  const KTimer(this.id, this.label, this.totalMs, this.endAt, this.remainingMs, this.running, this.finished);

  int remaining(int now) => running ? (endAt - now).clamp(0, 1 << 40) : remainingMs;

  KTimer copyWith({bool? running, bool? finished, int? endAt, int? remainingMs}) =>
      KTimer(id, label, totalMs, endAt ?? this.endAt, remainingMs ?? this.remainingMs, running ?? this.running, finished ?? this.finished);
}

/// Schedules the "timer done" notification that rings even when the app is in the background.
abstract class AlarmScheduler {
  Future<void> schedule(String id, String label, DateTime at);
  Future<void> cancel(String id);
}

class LocalNotificationScheduler implements AlarmScheduler {
  final FlutterLocalNotificationsPlugin _p = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> _init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    await _p.initialize(settings: const InitializationSettings(iOS: DarwinInitializationSettings(requestAlertPermission: false)));
    await _p
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, sound: true, badge: false);
    _ready = true;
  }

  @override
  Future<void> schedule(String id, String label, DateTime at) async {
    await _init();
    await _p.zonedSchedule(
      id: id.hashCode & 0x7fffffff,
      title: 'Timer done',
      body: label.isEmpty ? 'Your timer has finished' : label,
      scheduledDate: tz.TZDateTime.from(at, tz.UTC),
      notificationDetails: const NotificationDetails(iOS: DarwinNotificationDetails(presentSound: true, presentAlert: true, interruptionLevel: InterruptionLevel.timeSensitive)),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  @override
  Future<void> cancel(String id) async {
    await _init();
    await _p.cancel(id: id.hashCode & 0x7fffffff);
  }
}

/// Cooking timers. Several can run at once.
class Timers extends ChangeNotifier {
  final AlarmScheduler? scheduler;
  final int Function() clock;
  final void Function()? onRing;
  List<KTimer> list = [];
  Timer? _ticker;

  Timers({this.scheduler, int Function()? clock, this.onRing}) : clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  KTimer? get(String id) {
    for (final t in list) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<void> _safely(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      debugPrint('timer alarm: $e');
    }
  }

  void start(String id, String label, int seconds) {
    final now = clock();
    final ms = seconds * 1000;
    final t = KTimer(id, label, ms, now + ms, ms, true, false);
    list = [...list.where((e) => e.id != id), t];
    _safely(() async => scheduler?.schedule(id, label, DateTime.fromMillisecondsSinceEpoch(t.endAt)));
    _ensureTicker();
    notifyListeners();
  }

  void pause(String id) {
    final now = clock();
    list = [for (final t in list) t.id == id && t.running ? t.copyWith(running: false, remainingMs: t.remaining(now)) : t];
    _safely(() async => scheduler?.cancel(id));
    notifyListeners();
  }

  void resume(String id) {
    final t = get(id);
    if (t == null || t.running || t.finished) return;
    final r = t.copyWith(running: true, endAt: clock() + t.remainingMs);
    list = [for (final e in list) e.id == id ? r : e];
    _safely(() async => scheduler?.schedule(id, r.label, DateTime.fromMillisecondsSinceEpoch(r.endAt)));
    _ensureTicker();
    notifyListeners();
  }

  void dismiss(String id) {
    _safely(() async => scheduler?.cancel(id));
    list = list.where((e) => e.id != id).toList();
    notifyListeners();
  }

  /// Moves any timer whose time is up to "finished". Returns true if one just finished.
  bool tick() {
    final now = clock();
    var rang = false;
    list = [
      for (final t in list)
        if (t.running && t.endAt <= now)
          () {
            rang = true;
            return t.copyWith(running: false, finished: true, remainingMs: 0);
          }()
        else
          t
    ];
    if (rang) {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
      onRing?.call();
    }
    notifyListeners();
    return rang;
  }

  void _ensureTicker() {
    if (_ticker?.isActive == true) return;
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!list.any((e) => e.running)) {
        _ticker?.cancel();
        return;
      }
      tick();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}

String fmtClock(int ms) {
  final s = (ms / 1000).ceil();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String p(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${p(m)}:${p(sec)}' : '${p(m)}:${p(sec)}';
}
