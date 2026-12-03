import 'package:flutter/material.dart';

const Color soilForest = Color(0xFF1B4332);
const Color soilSage = Color(0xFF40916C);
const Color soilMint = Color(0xFFD8F3DC);
const Color soilCanvas = Color(0xFFF6F4EC);
const Color soilInk = Color(0xFF1C2420);
const Color soilLine = Color(0xFFD7E0DB);

const Color gradeA = Color(0xFF2D6A4F);
const Color gradeB = Color(0xFF1A759F);
const Color gradeC = Color(0xFFB8860B);
const Color gradeD = Color(0xFFC44536);

Color gradeColor(String grade) {
  switch (grade.trim().toUpperCase()) {
    case 'A':
      return gradeA;
    case 'B':
      return gradeB;
    case 'C':
      return gradeC;
    case 'D':
      return gradeD;
    default:
      return soilSage;
  }
}

ThemeData buildSoilTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: soilForest,
    primary: soilForest,
    onPrimary: Colors.white,
    secondary: soilSage,
    onSecondary: Colors.white,
    surface: Colors.white,
    error: gradeD,
  );

  final radius = BorderRadius.circular(16);
  final outline = RoundedRectangleBorder(
    borderRadius: radius,
    side: const BorderSide(color: soilLine),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: soilCanvas,
    textTheme: Typography.material2021().black.apply(
      bodyColor: soilInk,
      displayColor: soilInk,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: soilForest,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: outline,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: soilLine),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: soilForest,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 48),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: soilForest,
        minimumSize: const Size(64, 48),
        side: const BorderSide(color: soilSage),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: Color(0xFFD8F3DC),
      indicatorColor: soilMint,
    ),
    dividerTheme: const DividerThemeData(color: soilLine),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
