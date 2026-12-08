import 'package:flutter/material.dart';

/// Bảng màu theo logo Coffee Yến Lan: xanh dương đậm, xanh lá, nền kem.
class AppColors {
  static const primary = Color(
    0xFF163A96,
  ); // xanh dương như con chim trong logo
  static const secondary = Color(0xFF1E8A3A); // xanh lá như chữ Yến Lan
  static const tableBusy = Color(
    0xFFE04848,
  ); // đỏ = bàn có khách (giống máy cũ)
  static const tableFree = Color(0xFFE9EEF8);
  static const warning = Color(0xFFFB8C00);
  static const danger = Color(0xFFE53935);
  static const success = Color(0xFF43A047);

  static const headerGradient = LinearGradient(
    colors: [Color(0xFF163A96), Color(0xFF1E8A3A)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    primary: AppColors.primary,
    secondary: AppColors.secondary,
    surface: const Color(0xFFFFFBF5),
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'AppRoboto',
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFFDFE5EF),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.primary,
      foregroundColor: Colors.white,
      centerTitle: false,
      elevation: 0,
    ),
    cardTheme: CardThemeData(
      elevation: 2,
      shadowColor: const Color(0x44000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFB3C1DC), width: 1.2),
      ),
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFF7F8FB0), width: 1.5),
      ),
      labelStyle: const TextStyle(color: Color(0xFF3F4A66)),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppColors.secondary,
      foregroundColor: Colors.white,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: Colors.white70,
      indicatorColor: Colors.white,
    ),
  );
}
