import 'dart:ui';

/// Parses a hex color string (with or without '#' prefix) into a [Color].
///
/// Assumes a 6-digit hex RGB value and forces full opacity (0xFF alpha).
/// Returns null if [hex] is null or empty.
Color? colorFromHex(String? hex) {
  if (hex == null || hex.isEmpty) return null;
  return Color(int.parse(hex.replaceFirst('#', ''), radix: 16) | 0xFF000000);
}
