// ignore_for_file: constant_identifier_names

import 'package:flutter/material.dart';

/// Centralized color constants for the Paranoid Password Manager dark-blue theme.
/// See TEMPLATE.md for full design-system documentation.
class AppColors {
  AppColors._();

  // ── Background colors ──

  /// Main scaffold background
  static const DEEP_DARK = Color(0xFF161620);

  /// AppBar, gradient top
  static const NAVY_DARK = Color(0xFF0D1030);

  /// Desktop branding panel gradient endpoint
  static const NAVY_DEEP = Color(0xFF0A0E2A);

  /// Gradient midpoint (lerped with primary in branding panels)
  static const NAVY_BLUE = Color(0xFF1A1A4E);

  /// Bottom bar gradient top
  static const NAVY_BOTTOM = Color(0xFF12122E);

  // ── Input / surface colors ──

  /// Standard form input fill (password fields, text areas)
  static const INPUT_FILL = Color(0xFF252530);

  /// Search bar / lighter input fill
  static const INPUT_FILL_BLUE = Color(0xFF1A1A3E);

  // ── Field row colors (entry view) ──

  /// Field row background
  static const FIELD_ROW_BG = Color(0xFF1C1C30);

  /// Field row border
  static const FIELD_ROW_BORDER = Color(0xFF2A2A45);

  // ── Theme-level colors ──

  /// Primary blue
  static const PRIMARY = Color.fromARGB(255, 62, 106, 230);

  /// Secondary blue
  static const SECONDARY = Color.fromARGB(255, 109, 133, 211);

  /// Tertiary yellow
  static const TERTIARY = Color.fromARGB(255, 219, 205, 8);

  /// Default surface (Material theme fallback)
  static const SURFACE = Color(0xFF1C1B1F);

  /// Error red
  static const ERROR = Color(0xFFCF6679);

  /// Legacy input fill used in global InputDecorationTheme
  static const INPUT_FILL_LEGACY = Color(0xFF2F2F2F);

  /// Legacy focused border color
  static const FOCUS_BORDER_LEGACY = Color(0xFF6750A4);
}
