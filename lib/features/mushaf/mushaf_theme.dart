import 'package:material_ui/material_ui.dart';

/// Mushaf-only visual tokens, ported from quran_app `app/theme.dart`.
///
/// The shared Husn identity (`HusnTheme` in `core/theme/husn_style.dart`)
/// covers primary/gold/scaffold/font — this file only adds what the mushaf
/// reader needs beyond it: dark-card surfaces, the paper ink colors and the
/// night-page inversion matrix for scanned pages.
class MushafColors {
  static const goldLight = Color(0xFFFFE9A8);
  static const goldDark = Color(0xFF8A6D2B);
  static const darkSurface = Color(0xFF1E1E28);
  static const darkCard = Color(0xFF27222B);
  static const paper = Color(0xFFFFFDF5);

  /// Warm near-black for Quran text on light surfaces.
  static const inkDark = Color(0xFF241F1A);

  /// Near-white ink, suits dark surfaces only.
  static const ink = Color(0xFFFAF7F2);

  static const muted = Color(0xFFA0988A);
}

/// Mushaf reader display theme (per-mushaf override, independent of the
/// app-wide dark mode). Persisted as its [id] in SharedPreferences.
enum MushafThemeMode {
  light,
  dark;

  String get id => name;

  static MushafThemeMode fromId(String? id) {
    for (final m in MushafThemeMode.values) {
      if (m.name == id) return m;
    }
    return MushafThemeMode.light;
  }

  /// Arabic label shown in the picker.
  String get arName {
    switch (this) {
      case MushafThemeMode.light:
        return 'فاتح';
      case MushafThemeMode.dark:
        return 'ليلي';
    }
  }

  /// Page leaf background behind the scanned image.
  Color get pageBackground {
    switch (this) {
      case MushafThemeMode.light:
        return Colors.white;
      case MushafThemeMode.dark:
        return const Color(0xFF1A1A24);
    }
  }

  bool get isDark => this == MushafThemeMode.dark;
}

/// Mushaf text + night-page helpers (same values as quran_app).
class MushafText {
  /// Night-page matrix for the mushaf scans: full color invert (white
  /// paper → black, black glyphs → white). Applied only to the page
  /// image — tap boxes and the gold recitation highlight paint above it
  /// and keep their colors.
  static const nightPageMatrix = <double>[
    -1, 0, 0, 0, 255,
    0, -1, 0, 0, 255,
    0, 0, -1, 0, 255,
    0, 0, 0, 1, 0,
  ];

  /// Traditional mushaf text. [fontFamily] selects the edition typeface
  /// (Warsh/Hafs); the theme (colors, dark mode) is shared by all
  /// editions. The default [color] suits dark surfaces only — always pass
  /// an explicit theme-aware color on light surfaces.
  static TextStyle quran(double size,
          {Color color = MushafColors.ink,
          String fontFamily = 'UthmanicWarsh'}) =>
      TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: const ['Amiri', 'Amiri Quran', 'Scheherazade New'],
        fontSize: size,
        height: 2.1,
        color: color,
      );
}
