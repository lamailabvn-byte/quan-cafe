import 'package:flutter/material.dart';

/// Bảng màu tông xanh của app.
class AppColors {
  static const primary = Color(0xFF1565C0); // xanh dương đậm
  static const secondary = Color(0xFF00897B); // xanh ngọc
  static const tableBusy = Color(
    0xFFE04848,
  ); // đỏ = bàn có khách (giống máy cũ)
  static const tableFree = Color(0xFFE3F2FD);
  static const warning = Color(0xFFFB8C00);
  static const danger = Color(0xFFE53935);
  static const success = Color(0xFF43A047);

  static const headerGradient = LinearGradient(
    colors: [Color(0xFF1565C0), Color(0xFF00897B)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    primary: AppColors.primary,
    secondary: AppColors.secondary,
    surface: const Color(0xFFF7FAFF),
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'AppRoboto',
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFFF2F6FC),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.primary,
      foregroundColor: Colors.white,
      centerTitle: false,
      elevation: 0,
    ),
    cardTheme: CardThemeData(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
