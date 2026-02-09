
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';
import 'splash_overlay.dart';
import 'screens/home_screen.dart';
import 'models.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ChemvanApp());
}

class ChemvanApp extends StatefulWidget {
  const ChemvanApp({super.key});
  @override
  State<ChemvanApp> createState() => _ChemvanAppState();
}

class _ChemvanAppState extends State<ChemvanApp> {
  bool darkMode = false;
  bool showSplash = true;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final p = await SharedPreferences.getInstance();
    setState(() => darkMode = p.getBool(Prefs.darkMode) ?? false);
  }

  Future<void> _setDark(bool v) async {
    setState(() => darkMode = v);
    final p = await SharedPreferences.getInstance();
    await p.setBool(Prefs.darkMode, v);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chemvan Calculator',
      debugShowCheckedModeBanner: false,
      themeMode: darkMode ? ThemeMode.dark : ThemeMode.light,
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      home: Stack(
        fit: StackFit.expand,
        children: [
          HomeScreen(darkMode: darkMode, onSetDarkMode: _setDark),
          if (showSplash)
            SplashOverlay(
              assetPath: 'assets/hardy_logo.png',
              fadeIn: const Duration(milliseconds: 500),
              fadeOut: const Duration(milliseconds: 1500),
              onFinished: () => setState(() => showSplash = false),
            ),
        ],
      ),
    );
  }
}
