import 'package:flutter/material.dart';

import 'admin_dashboard.dart';

const _ink = Color(0xFF2C211C);
const _paper = Color(0xFFF7F2EB);
const _accent = Color(0xFF9A4E2C);

void main() {
  runApp(const AvoraAdminApp());
}

class AvoraAdminApp extends StatelessWidget {
  const AvoraAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _accent,
      surface: const Color(0xFFFFFDFA),
    );

    return MaterialApp(
      title: 'Avora Admin',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: colorScheme,
        scaffoldBackgroundColor: _paper,
        fontFamily: 'Georgia',
        appBarTheme: const AppBarTheme(
          backgroundColor: _paper,
          foregroundColor: _ink,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          color: const Color(0xFFFFFDFA),
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: const BorderSide(color: Color(0xFFE7DDD0)),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(
            borderSide: BorderSide(color: Color(0xFFE7DDD0)),
            borderRadius: BorderRadius.zero,
          ),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: Color(0xFFE7DDD0)),
            borderRadius: BorderRadius.zero,
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: _accent),
            borderRadius: BorderRadius.zero,
          ),
          filled: true,
          fillColor: Color(0xFFFFFDFA),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        ),
        textTheme: colorScheme.brightness == Brightness.light
            ? ThemeData.light().textTheme.apply(
          bodyColor: _ink,
          displayColor: _ink,
        )
            : ThemeData.dark().textTheme,
      ),
      home: const AdminDashboard(),
    );
  }
}
