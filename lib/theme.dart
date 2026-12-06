import 'package:material_ui/material_ui.dart';

// The Android and web versions use exactly these colors.
const tomato = Color(0xFFD9531E);
const herb = Color(0xFF4F7A3A);
const cream = Color(0xFFFFF8F1);
const ink = Color(0xFF2B2118);

ThemeData klTheme() {
  final scheme = ColorScheme.light(
    primary: tomato,
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFFFDBCB),
    onPrimaryContainer: const Color(0xFF3A0B00),
    secondary: herb,
    onSecondary: Colors.white,
    secondaryContainer: const Color(0xFFD7EBC9),
    surface: Colors.white,
    onSurface: ink,
    surfaceContainerHighest: const Color(0xFFF6E9DC),
    outline: const Color(0xFFD8C3B0),
    error: const Color(0xFFB3261E),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: cream,
    appBarTheme: const AppBarTheme(backgroundColor: cream, foregroundColor: ink, elevation: 0, scrolledUnderElevation: 0),
    cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFEBDCCB)))),
    inputDecorationTheme: InputDecorationTheme(border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
    textTheme: const TextTheme(
      titleLarge: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
      titleMedium: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 17, height: 1.45),
      bodyMedium: TextStyle(fontSize: 15, height: 1.4),
    ),
  );
}
