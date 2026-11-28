import 'package:flutter/material.dart';

/// Near-black Material 3, blue accent. Mirrors the calm, high-contrast look of
/// a mobile agent console: the transcript is the interface, chrome recedes.
const _bg = Color(0xFF0A0A0B);
const _surface = Color(0xFF141416);
const _surfaceHigh = Color(0xFF1C1C1F);
const _outline = Color(0xFF2A2A2E);
const _accent = Color(0xFF6C8CFF);
const _muted = Color(0xFF8B8B92);

final ThemeData aliceDark = ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  scaffoldBackgroundColor: _bg,
  canvasColor: _bg,
  colorScheme: const ColorScheme.dark(
    primary: _accent,
    onPrimary: Colors.black,
    secondary: _accent,
    surface: _surface,
    onSurface: Color(0xFFEDEDEF),
    surfaceContainerHighest: _surfaceHigh,
    outline: _outline,
    error: Color(0xFFFF6B6B),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: _bg,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    centerTitle: false,
    titleTextStyle: TextStyle(
      color: Color(0xFFEDEDEF),
      fontSize: 20,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
    ),
  ),
  drawerTheme: const DrawerThemeData(backgroundColor: _surface),
  cardTheme: CardThemeData(
    color: _surface,
    elevation: 0,
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
  ),
  dividerTheme: const DividerThemeData(color: _outline, thickness: 1),
  listTileTheme: const ListTileThemeData(
    textColor: Color(0xFFEDEDEF),
    iconColor: _muted,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: _surfaceHigh,
    hintStyle: const TextStyle(color: _muted),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide.none,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: _outline),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: const Color(0xFFEDEDEF),
      foregroundColor: Colors.black,
      minimumSize: const Size(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(foregroundColor: _accent),
  ),
  snackBarTheme: const SnackBarThemeData(backgroundColor: _surfaceHigh),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: _surface,
    surfaceTintColor: Colors.transparent,
    showDragHandle: true,
  ),
  navigationBarTheme: const NavigationBarThemeData(
    backgroundColor: _bg,
    indicatorColor: Colors.transparent,
  ),
  pageTransitionsTheme: const PageTransitionsTheme(builders: {
    TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
  }),
);

const kMuted = _muted;
const kSurfaceHigh = _surfaceHigh;
const kAccent = _accent;
const kOutline = _outline;
