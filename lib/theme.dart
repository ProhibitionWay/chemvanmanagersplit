
import 'package:flutter/material.dart';

ThemeData _dense(ThemeData base) {
  final cs = base.colorScheme;
  return base.copyWith(
    useMaterial3: true,
    visualDensity: VisualDensity.compact,
    scaffoldBackgroundColor: cs.surface,
    cardTheme: const CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: const OutlineInputBorder(),
      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: cs.outline)),
      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: cs.primary, width: 2)),
      labelStyle: TextStyle(color: cs.onSurfaceVariant),
      floatingLabelStyle: TextStyle(color: cs.primary),
      hintStyle: TextStyle(color: cs.onSurfaceVariant.withOpacity(0.6)),
    ),
    filledButtonTheme: const FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: MaterialStatePropertyAll(Size(0, 36)),
        padding: MaterialStatePropertyAll(EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
      ),
    ),
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(
        iconSize: MaterialStatePropertyAll(20.0),
        minimumSize: MaterialStatePropertyAll(Size(36, 36)),
        padding: MaterialStatePropertyAll(EdgeInsets.zero),
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      unselectedLabelStyle: TextStyle(fontSize: 13),
      indicatorSize: TabBarIndicatorSize.label,
    ),
  );
}

ThemeData buildLightTheme() => _dense(
      ThemeData.light(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2B6CB0), brightness: Brightness.light),
      ),
    );
ThemeData buildDarkTheme() => _dense(
      ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF90CDF4), brightness: Brightness.dark),
      ),
    );
