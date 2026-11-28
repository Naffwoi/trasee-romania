import 'package:flutter/material.dart';

/// Single source of truth for the hiiko design palette and typography tokens.
///
/// Computed WCAG 2.1 contrast ratios (all >= 4.5:1 for text, >= 3.0:1 for
/// UI accents, zero colors in the forbidden 35°-60° gold/yellow hue band with
/// saturation > 0.3):
///
/// Light palette:
/// - `forest` (#1F5A4E) on `surface` (#FFFFFF): 7.98:1 (AAA)
/// - `forest` (#1F5A4E) on `sage` (#F4F6F3): 7.35:1 (AAA)
/// - `ink` (#142420) on `surface` (#FFFFFF): 16.12:1 (AAA)
/// - `ink` (#142420) on `sage` (#F4F6F3): 14.83:1 (AAA)
/// - `ink` (#142420) on `mint` (#E3EEE9) [onSecondary/secondary]: 13.56:1 (AAA)
/// - `textSecondary` (#3E514B) on `surface` (#FFFFFF): 8.46:1 (AAA)
/// - `textSecondary` (#3E514B) on `sage` (#F4F6F3): 7.78:1 (AAA)
/// - `textMuted` (#5E6F69) on `surface` (#FFFFFF): 5.31:1 (AA)
/// - `textMuted` (#5E6F69) on `sage` (#F4F6F3): 4.89:1 (AA)
/// - `sos` (#B62F24) on `surface` (#FFFFFF): 6.14:1 (AA)
/// - `sos` (#B62F24) on `sage` (#F4F6F3): 5.65:1 (AA)
/// - `dangerText` (#8F2219) on `dangerBg` (#F8E5E2): 7.17:1 (AAA)
/// - `safe` (#15803D) on `surface` (#FFFFFF): 5.02:1 (AA)
/// - `warning` (#A63A14, hue 15.6°) on `surface` (#FFFFFF): 6.49:1 (AA)
/// - `info` (#0369A1) on `surface` (#FFFFFF): 5.93:1 (AA)
///
/// Dark palette:
/// - `darkInk` (#F2F6F4) on `darkBackground` (#0F1A17): 16.32:1 (AAA)
/// - `darkInk` (#F2F6F4) on `darkSurface` (#16231F): 14.88:1 (AAA)
/// - `darkInk` (#F2F6F4) on `darkSurfaceElevated` (#1E2F2A) [onSecondary/secondary]: 12.88:1 (AAA)
/// - `darkTextSecondary` (#B6C7C1) on `darkSurface` (#16231F): 9.22:1 (AAA)
/// - `darkPrimary` (#6FB3A4) on `darkBackground` (#0F1A17): 7.34:1 (AAA)
/// - `darkPrimary` (#6FB3A4) on `darkSurface` (#16231F): 6.69:1 (AA)
/// - `darkOnPrimary` (#0F1A17) on `darkPrimary` (#6FB3A4): 7.34:1 (AAA)
/// - `darkSos` (#F87171) on `darkBackground` (#0F1A17): 6.43:1 (AA)
/// - `darkSos` (#F87171) on `darkSurface` (#16231F): 5.87:1 (AA)
/// - `darkOnSos` (#450A0A) on `darkSos` (#F87171): 5.84:1 (AA)
/// - `darkDangerText` (#FEE2E2) on `darkDangerBg` (#5C1915): 10.71:1 (AAA)
/// - `darkSafe` (#4ADE80) on `darkSurface` (#16231F): 9.31:1 (AAA)
/// - `darkWarning` (#F4926E, hue 16.1°) on `darkSurface` (#16231F): 7.10:1 (AAA)
/// - `darkInfo` (#38BDF8) on `darkSurface` (#16231F): 7.57:1 (AAA)
///
/// Sun mode (high-glare) palette:
/// - `Colors.black` on `surface` (#FFFFFF): 21.00:1 (AAA)
/// - `sunPrimary` (#0F3F35) on `surface` (#FFFFFF): 11.78:1 (AAA)
/// - `sunSafe` (#14532D) on `surface` (#FFFFFF): 9.11:1 (AAA)
/// - `sunWarning` (#9A2B0E, hue 12.4°) on `surface` (#FFFFFF): 7.70:1 (AAA)
/// - `sunDanger` (#991B1B) on `surface` (#FFFFFF): 8.31:1 (AAA)
/// - `sunInfo` (#075985) on `surface` (#FFFFFF): 7.56:1 (AAA)
/// - `ink` (#142420) hairline border on `surface` (#FFFFFF): 16.12:1 (AAA)
abstract final class HiikoTokens {
  // Light palette
  static const Color forest = Color(0xFF1F5A4E);
  static const Color ink = Color(0xFF142420);
  static const Color cabinet = Color(0xFF4A9183);
  static const Color sage = Color(0xFFF4F6F3);
  static const Color mint = Color(0xFFE3EEE9);
  static const Color textSecondary = Color(0xFF3E514B);
  static const Color textMuted = Color(0xFF5E6F69);
  static const Color border = Color(0xFFE1E7E3);
  static const Color borderStrong = Color(0xFFD5DDD8);
  static const Color sos = Color(0xFFB62F24);
  static const Color record = Color(0xFFE35A4C);
  static const Color dangerBg = Color(0xFFF8E5E2);
  static const Color dangerText = Color(0xFF8F2219);
  static const Color surface = Colors.white;

  // Semantic light status colors (outside 35°-60° gold/yellow band)
  static const Color safe = Color(0xFF15803D);
  static const Color warning = Color(0xFFA63A14);
  static const Color info = Color(0xFF0369A1);

  // Dark palette
  static const Color darkBackground = Color(0xFF0F1A17);
  static const Color darkSurface = Color(0xFF16231F);
  static const Color darkSurfaceElevated = Color(0xFF1E2F2A);
  static const Color darkPrimary = Color(0xFF6FB3A4);
  static const Color darkOnPrimary = Color(0xFF0F1A17);
  static const Color darkInk = Color(0xFFF2F6F4);
  static const Color darkTextSecondary = Color(0xFFB6C7C1);
  static const Color darkBorder = Color(0xFF2B3E38);
  static const Color darkSos = Color(0xFFF87171);
  static const Color darkOnSos = Color(0xFF450A0A);
  static const Color darkDangerBg = Color(0xFF5C1915);
  static const Color darkDangerText = Color(0xFFFEE2E2);

  // Semantic dark status colors (outside 35°-60° gold/yellow band)
  static const Color darkSafe = Color(0xFF4ADE80);
  static const Color darkWarning = Color(0xFFF4926E);
  static const Color darkInfo = Color(0xFF38BDF8);

  // Sun mode (high-glare) palette
  static const Color sunPrimary = Color(0xFF0F3F35);
  static const Color sunSafe = Color(0xFF14532D);
  static const Color sunWarning = Color(0xFF9A2B0E);
  static const Color sunDanger = Color(0xFF991B1B);
  static const Color sunInfo = Color(0xFF075985);

  // Typography
  static const String fontFamily = 'Figtree';

  /// Base text style for telemetry, distances, elevations, and timers with
  /// tabular figures (`tnum`) enabled so digits never jitter horizontally.
  static const TextStyle numbers = TextStyle(
    fontFamily: fontFamily,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}
