import 'package:flutter/material.dart';

/// Warm Midnight Studio color palette tuned for low-glare bedtime listening
/// and crisp contrast on 640×480 & 1024×768 handheld panels.
abstract final class XmPalette {
  static const bg = Color(0xFF0D0E12);
  static const rail = Color(0xFF13151D);
  static const card = Color(0xFF191C26);
  static const cardFocus = Color(0xFF262A39);
  static const cardHighlight = Color(0xFF231B1C);
  static const outline = Color(0xFF2A2F42);
  static const outlineBright = Color(0xFF3E4560);

  static const coral = Color(0xFFF86442);
  static const coralDark = Color(0xFFC84326);
  static const coralTint = Color(0xFF2D1B18);
  static const amber = Color(0xFFFFB057);
  static const amberTint = Color(0xFF2E2417);
  static const jade = Color(0xFF3AD19B);
  static const jadeTint = Color(0xFF162925);
  static const danger = Color(0xFFFF5C6C);

  static const ink = Color(0xFFF6F4F0);
  static const inkSub = Color(0xFFA6A8B6);
  static const inkMuted = Color(0xFF6F7385);
}

/// Applies Gizlet Mali-G31 rendering constraints:
/// - disables Material ink splashes & focus/hover washes (`NoSplash`)
/// - removes elevation shadows to prevent Skia offscreen blur passes.
ThemeData xmTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    colorScheme: const ColorScheme.dark(
      primary: XmPalette.coral,
      secondary: XmPalette.amber,
      surface: XmPalette.card,
      error: XmPalette.danger,
      onPrimary: Colors.white,
      onSecondary: XmPalette.bg,
      onSurface: XmPalette.ink,
    ),
    useMaterial3: true,
    fontFamily: 'Inter',
    fontFamilyFallback: const ['DroidSansFallback'],
  );
  return base.copyWith(
    scaffoldBackgroundColor: XmPalette.bg,
    focusColor: Colors.transparent,
    hoverColor: Colors.transparent,
    highlightColor: Colors.transparent,
    splashColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    shadowColor: Colors.transparent,
    cardTheme: base.cardTheme.copyWith(
      elevation: 0,
      shadowColor: Colors.transparent,
      color: XmPalette.card,
    ),
    dialogTheme: base.dialogTheme.copyWith(
      elevation: 0,
      shadowColor: Colors.transparent,
      backgroundColor: XmPalette.card,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: XmPalette.ink,
      displayColor: XmPalette.ink,
    ),
  );
}
