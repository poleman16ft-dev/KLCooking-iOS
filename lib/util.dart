import 'package:material_ui/material_ui.dart';

void toast(BuildContext c, String msg) {
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}

String fmtMinutes(int m) {
  if (m <= 0) return '';
  final h = m ~/ 60, r = m % 60;
  if (h == 0) return '$m min';
  return r == 0 ? '$h hr' : '$h hr $r min';
}

String fmtTimerWords(int sec) {
  if (sec >= 3600) {
    final h = sec ~/ 3600, m = (sec % 3600) ~/ 60;
    return m == 0 ? '$h hr' : '$h hr $m min';
  }
  if (sec >= 60) {
    final m = sec ~/ 60, s = sec % 60;
    return s == 0 ? '$m min' : '$m min $s sec';
  }
  return '$sec sec';
}

List<String> parseTags(String s) {
  final seen = <String>{};
  return s.split(RegExp(r'[,;]')).map((e) => e.trim()).where((e) => e.isNotEmpty && seen.add(e.toLowerCase())).toList();
}
