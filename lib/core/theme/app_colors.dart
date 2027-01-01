import 'package:flutter/material.dart';

/// Raw color tokens for the "Ink & Patina" palette.
///
/// These are the base swatches only; [ColorScheme]/[ThemeData] assembly
/// happens in `app_theme.dart`.
class MementoDarkColors {
  const MementoDarkColors._();

  static const Color backgroundPrimary = Color(0xFF1B1C20);
  static const Color backgroundSecondary = Color(0xFF212328);
  static const Color navPanel = Color(0xFF16171B);
  static const Color card = Color(0xFF24262B);
  static const Color divider = Color(0xFF34363D);

  static const Color textPrimary = Color(0xFFE7E9EE);
  static const Color textSecondary = Color(0xFFA8ADB7);
  static const Color textDisabled = Color(0xFF818793);

  static const Color link = Color(0xFF91B6FF);
  static const Color accent = Color(0xFF83A9FF);
  static const Color onAccent = Color(0xFF141414);

  static const Color hoverOverlay = Color(0x0FFFFFFF);
  static const Color activeOverlay = Color(0x1AFFFFFF);
  static const Color selectedBackground = Color(0x2483A9FF);
  static const Color selectedBorder = accent;

  static const Color error = Color(0xFFC1554A);
  static const Color warning = Color(0xFFD6A23C);
  static const Color success = Color(0xFF6E9B6B);
  static const Color info = Color(0xFF6D87AD);

  static const Color textSelection = Color(0x3883A9FF);
  static const Color searchHighlight = Color(0x59F2C24C);
}

class MementoLightColors {
  const MementoLightColors._();

  static const Color backgroundPrimary = Color(0xFFFFFFFF);
  static const Color backgroundSecondary = Color(0xFFF4F5F7);
  static const Color navPanel = Color(0xFFF7F8FA);
  static const Color card = Color(0xFFFFFFFF);
  static const Color divider = Color(0xFFE8E9ED);

  static const Color textPrimary = Color(0xFF25272D);
  static const Color textSecondary = Color(0xFF686E7A);
  static const Color textDisabled = Color(0xFF9298A2);

  static const Color link = Color(0xFF306BE5);
  static const Color accent = Color(0xFF386CE8);
  static const Color onAccent = Color(0xFFFFFFFF);

  static const Color hoverOverlay = Color(0x0A000000);
  static const Color activeOverlay = Color(0x14000000);
  static const Color selectedBackground = Color(0x1F386CE8);
  static const Color selectedBorder = accent;

  static const Color error = Color(0xFFA8392F);
  static const Color warning = Color(0xFFB5822A);
  static const Color success = Color(0xFF4F7A4D);
  static const Color info = Color(0xFF4E6890);

  static const Color textSelection = Color(0x33386CE8);
  static const Color searchHighlight = Color(0x66E8B23C);
}
