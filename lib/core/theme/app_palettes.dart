import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// User-selected brightness mode for Kanakupillai.
enum AppThemeModePreference {
  system,
  light,
  dark;

  String get label => switch (this) {
    AppThemeModePreference.system => 'System Default',
    AppThemeModePreference.light => 'Light Mode',
    AppThemeModePreference.dark => 'Dark Mode',
  };

  ThemeMode get materialThemeMode => switch (this) {
    AppThemeModePreference.system => ThemeMode.system,
    AppThemeModePreference.light => ThemeMode.light,
    AppThemeModePreference.dark => ThemeMode.dark,
  };
}

/// Custom palette editable by the user.
@immutable
class CustomPaletteData {
  const CustomPaletteData({
    required this.primaryValue,
    required this.secondaryValue,
    required this.accentValue,
    required this.backgroundValue,
  });

  final int primaryValue;
  final int secondaryValue;
  final int accentValue;
  final int backgroundValue;

  Color get primary => Color(primaryValue);
  Color get secondary => Color(secondaryValue);
  Color get accent => Color(accentValue);
  Color get background => Color(backgroundValue);

  static const CustomPaletteData starter = CustomPaletteData(
    primaryValue: 0xFF1D4ED8,
    secondaryValue: 0xFF0284C7,
    accentValue: 0xFF0D9488,
    backgroundValue: 0xFFF4F7FB,
  );

  CustomPaletteData copyWith({
    int? primaryValue,
    int? secondaryValue,
    int? accentValue,
    int? backgroundValue,
  }) => CustomPaletteData(
    primaryValue: primaryValue ?? this.primaryValue,
    secondaryValue: secondaryValue ?? this.secondaryValue,
    accentValue: accentValue ?? this.accentValue,
    backgroundValue: backgroundValue ?? this.backgroundValue,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'primary': primaryValue,
    'secondary': secondaryValue,
    'accent': accentValue,
    'background': backgroundValue,
  };

  static CustomPaletteData? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final int? p = (raw['primary'] as num?)?.toInt();
    final int? s = (raw['secondary'] as num?)?.toInt();
    final int? a = (raw['accent'] as num?)?.toInt();
    final int? b = (raw['background'] as num?)?.toInt();
    if (p == null || s == null || a == null || b == null) return null;
    return CustomPaletteData(
      primaryValue: p,
      secondaryValue: s,
      accentValue: a,
      backgroundValue: b,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CustomPaletteData &&
      other.primaryValue == primaryValue &&
      other.secondaryValue == secondaryValue &&
      other.accentValue == accentValue &&
      other.backgroundValue == backgroundValue;

  @override
  int get hashCode =>
      Object.hash(primaryValue, secondaryValue, accentValue, backgroundValue);
}

/// Resolved concrete color tokens for a given [Brightness] and palette.
@immutable
class ResolvedAppPalette {
  const ResolvedAppPalette({
    required this.id,
    required this.name,
    required this.brightness,
    required this.primary,
    required this.secondary,
    required this.accent,
    required this.gradientEnd,
    required this.background,
    required this.surface,
    required this.mutedSurface,
    required this.textPrimary,
    required this.textSecondary,
    required this.labels,
    required this.border,
    required this.divider,
    required this.success,
    required this.successSurface,
    required this.warning,
    required this.warningSurface,
    required this.error,
    required this.errorSurface,
    required this.pillSurface,
    required this.pillText,
    required this.infoChipText,
    required this.infoChipSurface,
    required this.chartPalette,
  });

  final String id;
  final String name;
  final Brightness brightness;
  final Color primary;
  final Color secondary;
  final Color accent;
  final Color gradientEnd;
  final Color background;
  final Color surface;
  final Color mutedSurface;
  final Color textPrimary;
  final Color textSecondary;
  final Color labels;
  final Color border;
  final Color divider;
  final Color success;
  final Color successSurface;
  final Color warning;
  final Color warningSurface;
  final Color error;
  final Color errorSurface;
  final Color pillSurface;
  final Color pillText;
  final Color infoChipText;
  final Color infoChipSurface;
  final List<Color> chartPalette;

  bool get isDark => brightness == Brightness.dark;
}

/// Predefined palette definition used for previews and light/dark resolution.
@immutable
class AppPaletteDefinition {
  const AppPaletteDefinition({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.lightPrimary,
    required this.lightSecondary,
    required this.lightAccent,
    required this.lightBackground,
    required this.lightSurface,
    required this.darkPrimary,
    required this.darkSecondary,
    required this.darkAccent,
    required this.darkBackground,
    required this.darkSurface,
    this.preferDarkMode = false,
  });

  final String id;
  final String name;
  final String subtitle;
  final Color lightPrimary;
  final Color lightSecondary;
  final Color lightAccent;
  final Color lightBackground;
  final Color lightSurface;
  final Color darkPrimary;
  final Color darkSecondary;
  final Color darkAccent;
  final Color darkBackground;
  final Color darkSurface;
  final bool preferDarkMode;

  ResolvedAppPalette resolve(Brightness brightness) {
    final bool dark = brightness == Brightness.dark;
    final Color primary = dark ? darkPrimary : lightPrimary;
    final Color secondary = dark ? darkSecondary : lightSecondary;
    final Color accent = dark ? darkAccent : lightAccent;
    final Color background = dark ? darkBackground : lightBackground;
    final Color surface = dark ? darkSurface : lightSurface;

    return _buildResolvedPalette(
      id: id,
      name: name,
      brightness: brightness,
      primary: primary,
      secondary: secondary,
      accent: accent,
      background: background,
      surface: surface,
    );
  }
}

abstract final class AppPalettes {
  static const String defaultPaletteId = 'sunset_orange';
  static const String customPaletteId = 'custom';

  static const List<AppPaletteDefinition> predefined = <AppPaletteDefinition>[
    AppPaletteDefinition(
      id: 'kanakupillai_blue',
      name: 'Kanakupillai Blue',
      subtitle: 'Crisp fintech cobalt & sky',
      lightPrimary: Color(0xFF1D4ED8),
      lightSecondary: Color(0xFF2563EB),
      lightAccent: Color(0xFF0284C7),
      lightBackground: Color(0xFFF3F6FC),
      lightSurface: Color(0xFFFFFFFF),
      darkPrimary: Color(0xFF2563EB),
      darkSecondary: Color(0xFF3B82F6),
      darkAccent: Color(0xFF38BDF8),
      darkBackground: Color(0xFF0B1120),
      darkSurface: Color(0xFF131C31),
    ),
    AppPaletteDefinition(
      id: 'ocean_teal',
      name: 'Ocean Teal',
      subtitle: 'Calm deep sea & aqua',
      lightPrimary: Color(0xFF0F766E),
      lightSecondary: Color(0xFF0D9488),
      lightAccent: Color(0xFF0284C7),
      lightBackground: Color(0xFFF2F9F8),
      lightSurface: Color(0xFFFFFFFF),
      darkPrimary: Color(0xFF0D9488),
      darkSecondary: Color(0xFF14B8A6),
      darkAccent: Color(0xFF22D3EE),
      darkBackground: Color(0xFF081616),
      darkSurface: Color(0xFF102424),
    ),
    AppPaletteDefinition(
      id: 'emerald_green',
      name: 'Emerald Green',
      subtitle: 'Fresh wealth & growth green',
      lightPrimary: Color(0xFF15803D),
      lightSecondary: Color(0xFF16A34A),
      lightAccent: Color(0xFF0D9488),
      lightBackground: Color(0xFFF3FAF5),
      lightSurface: Color(0xFFFFFFFF),
      darkPrimary: Color(0xFF16A34A),
      darkSecondary: Color(0xFF22C55E),
      darkAccent: Color(0xFF2DD4BF),
      darkBackground: Color(0xFF08180E),
      darkSurface: Color(0xFF102618),
    ),
    AppPaletteDefinition(
      id: 'royal_purple',
      name: 'Royal Purple',
      subtitle: 'Rich violet & plum accents',
      lightPrimary: Color(0xFF6D28D9),
      lightSecondary: Color(0xFF7C3AED),
      lightAccent: Color(0xFF9333EA),
      lightBackground: Color(0xFFF7F4FD),
      lightSurface: Color(0xFFFFFFFF),
      darkPrimary: Color(0xFF7C3AED),
      darkSecondary: Color(0xFF8B5CF6),
      darkAccent: Color(0xFFC084FC),
      darkBackground: Color(0xFF120C21),
      darkSurface: Color(0xFF1D1533),
    ),
    AppPaletteDefinition(
      id: 'sunset_orange',
      name: 'Sunset Orange',
      subtitle: 'Kanakupillai Ember classic',
      lightPrimary: Color(0xFFB3260F),
      lightSecondary: Color(0xFFC23212),
      lightAccent: Color(0xFFCC4608),
      lightBackground: Color(0xFFF5F1EF),
      lightSurface: Color(0xFFFFFFFF),
      darkPrimary: Color(0xFFC93B12),
      darkSecondary: Color(0xFFEA580C),
      darkAccent: Color(0xFFFB923C),
      darkBackground: Color(0xFF17110F),
      darkSurface: Color(0xFF241A17),
    ),
    AppPaletteDefinition(
      id: 'rose_pink',
      name: 'Rose Pink',
      subtitle: 'Vibrant berry & coral rose',
      lightPrimary: Color(0xFFBE185D),
      lightSecondary: Color(0xFFDB2777),
      lightAccent: Color(0xFFE11D48),
      lightBackground: Color(0xFFFDF3F7),
      lightSurface: Color(0xFFFFFFFF),
      darkPrimary: Color(0xFFDB2777),
      darkSecondary: Color(0xFFEC4899),
      darkAccent: Color(0xFFFB7185),
      darkBackground: Color(0xFF1B0D14),
      darkSurface: Color(0xFF2A1420),
    ),
    AppPaletteDefinition(
      id: 'midnight_dark',
      name: 'Midnight Dark',
      subtitle: 'Deep indigo night canvas',
      lightPrimary: Color(0xFF1E293B),
      lightSecondary: Color(0xFF334155),
      lightAccent: Color(0xFF2563EB),
      lightBackground: Color(0xFFF1F5F9),
      lightSurface: Color(0xFFFFFFFF),
      darkPrimary: Color(0xFF2563EB),
      darkSecondary: Color(0xFF1D4ED8),
      darkAccent: Color(0xFF60A5FA),
      darkBackground: Color(0xFF070B14),
      darkSurface: Color(0xFF111827),
      preferDarkMode: true,
    ),
    AppPaletteDefinition(
      id: 'graphite_grey',
      name: 'Graphite Grey',
      subtitle: 'Minimalist slate & steel',
      lightPrimary: Color(0xFF334155),
      lightSecondary: Color(0xFF475569),
      lightAccent: Color(0xFF0F766E),
      lightBackground: Color(0xFFF4F5F7),
      lightSurface: Color(0xFFFFFFFF),
      darkPrimary: Color(0xFF475569),
      darkSecondary: Color(0xFF64748B),
      darkAccent: Color(0xFF38BDF8),
      darkBackground: Color(0xFF111317),
      darkSurface: Color(0xFF1C2026),
    ),
    AppPaletteDefinition(
      id: 'classic_light',
      name: 'Classic Light',
      subtitle: 'Clean neutral off-white & ink',
      lightPrimary: Color(0xFF1C1917),
      lightSecondary: Color(0xFF44403C),
      lightAccent: Color(0xFF2563EB),
      lightBackground: Color(0xFFFAFAFA),
      lightSurface: Color(0xFFFFFFFF),
      darkPrimary: Color(0xFF57534E),
      darkSecondary: Color(0xFF78716C),
      darkAccent: Color(0xFF60A5FA),
      darkBackground: Color(0xFF121212),
      darkSurface: Color(0xFF1E1E1E),
    ),
  ];

  static AppPaletteDefinition byId(String id) {
    return predefined
            .where((AppPaletteDefinition p) => p.id == id)
            .firstOrNull ??
        predefined.firstWhere(
          (AppPaletteDefinition p) => p.id == defaultPaletteId,
        );
  }

  /// Resolves either a predefined palette ID or a [CustomPaletteData] into
  /// readable light or dark tokens.
  static ResolvedAppPalette resolve({
    required String paletteId,
    required Brightness brightness,
    CustomPaletteData? customData,
  }) {
    if (paletteId == customPaletteId && customData != null) {
      final bool isDark = brightness == Brightness.dark;
      final Color effectiveBg = isDark
          ? (contrastRatio(const Color(0xFFF5F5F4), customData.background) >=
                    7.0
                ? customData.background
                : const Color(0xFF121316))
          : (contrastRatio(const Color(0xFF1C1917), customData.background) >=
                    7.0
                ? customData.background
                : const Color(0xFFF7F7F8));
      final Color effectiveSurface = isDark
          ? Color.alphaBlend(Colors.white.withValues(alpha: 0.06), effectiveBg)
          : Colors.white;
      final Color effectivePrimary = _ensureDarkBackgroundForWhiteText(
        customData.primary,
      );
      final Color effectiveSecondary = _ensureDarkBackgroundForWhiteText(
        customData.secondary,
      );
      return _buildResolvedPalette(
        id: customPaletteId,
        name: 'Custom Theme',
        brightness: brightness,
        primary: effectivePrimary,
        secondary: effectiveSecondary,
        accent: customData.accent,
        background: effectiveBg,
        surface: effectiveSurface,
      );
    }
    return byId(paletteId).resolve(brightness);
  }

  /// WCAG 2.0 contrast ratio between [a] and [b] (`1.0` to `21.0`).
  static double contrastRatio(Color a, Color b) {
    final double l1 = a.computeLuminance();
    final double l2 = b.computeLuminance();
    final double lighter = math.max(l1, l2);
    final double darker = math.min(l1, l2);
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Evaluates custom palette readability for both gradient headers and body canvas.
  static PaletteContrastCheck evaluateCustomContrast(CustomPaletteData data) {
    final bool bgIsDark = data.background.computeLuminance() < 0.35;
    final Color expectedBodyText = bgIsDark
        ? const Color(0xFFF5F5F4)
        : const Color(0xFF1C1917);
    final double bodyContrast = contrastRatio(
      expectedBodyText,
      data.background,
    );
    final double primaryOnWhiteContrast = contrastRatio(
      data.primary,
      Colors.white,
    );
    final double primaryVsBgContrast = contrastRatio(
      data.primary,
      data.background,
    );

    final List<String> warnings = <String>[];
    if (bodyContrast < 4.5) {
      warnings.add(
        'Background luminance makes standard text hard to read (contrast ${bodyContrast.toStringAsFixed(1)}:1).',
      );
    }
    if (primaryOnWhiteContrast < 3.0) {
      warnings.add(
        'Primary color is very bright — white button/header labels will be adjusted or have low contrast (${primaryOnWhiteContrast.toStringAsFixed(1)}:1).',
      );
    }
    if (primaryVsBgContrast < 2.2) {
      warnings.add(
        'Primary color blends too closely into your chosen background (${primaryVsBgContrast.toStringAsFixed(1)}:1).',
      );
    }

    return PaletteContrastCheck(
      isReadable: warnings.isEmpty,
      bodyContrastRatio: bodyContrast,
      primaryContrastRatio: primaryOnWhiteContrast,
      warnings: warnings,
    );
  }

  static Color _ensureDarkBackgroundForWhiteText(Color color) {
    if (contrastRatio(color, Colors.white) >= 3.2) return color;
    final HSLColor hsl = HSLColor.fromColor(color);
    return hsl
        .withLightness((hsl.lightness * 0.55).clamp(0.15, 0.42))
        .toColor();
  }
}

@immutable
class PaletteContrastCheck {
  const PaletteContrastCheck({
    required this.isReadable,
    required this.bodyContrastRatio,
    required this.primaryContrastRatio,
    required this.warnings,
  });

  final bool isReadable;
  final double bodyContrastRatio;
  final double primaryContrastRatio;
  final List<String> warnings;
}

ResolvedAppPalette _buildResolvedPalette({
  required String id,
  required String name,
  required Brightness brightness,
  required Color primary,
  required Color secondary,
  required Color accent,
  required Color background,
  required Color surface,
}) {
  final bool dark = brightness == Brightness.dark;
  final Color textPrimary = dark
      ? const Color(0xFFF5F5F4)
      : const Color(0xFF1C1917);
  final Color textSecondary = dark
      ? const Color(0xFFB8B3AE)
      : const Color(0xFF57534E);
  final Color labels = dark ? const Color(0xFFA8A29E) : const Color(0xFF665E59);
  final Color mutedSurface = dark
      ? Color.alphaBlend(Colors.white.withValues(alpha: 0.05), surface)
      : Color.alphaBlend(
          primary.withValues(alpha: 0.03),
          const Color(0xFFFAF7F6),
        );
  final Color border = dark
      ? Colors.white.withValues(alpha: 0.12)
      : Color.alphaBlend(
          primary.withValues(alpha: 0.08),
          const Color(0xFFE7E2DF),
        );
  final Color divider = dark
      ? Colors.white.withValues(alpha: 0.08)
      : const Color(0xFFF1EBE8);

  // Semantic colors stay visually clear & unambiguous across ALL user palettes.
  final Color success = dark
      ? const Color(0xFF22C55E)
      : const Color(0xFF0B7A3B);
  final Color successSurface = dark
      ? const Color(0xFF0F2D1D)
      : const Color(0xFFE7F6EE);
  final Color warning = dark
      ? const Color(0xFFF59E0B)
      : const Color(0xFFB45309);
  final Color warningSurface = dark
      ? const Color(0xFF2E2109)
      : const Color(0xFFFFF1D6);
  final Color error = dark ? const Color(0xFFF87171) : const Color(0xFFB3261E);
  final Color errorSurface = dark
      ? const Color(0xFF331414)
      : const Color(0xFFFDECEC);

  final Color pillSurface = dark
      ? primary.withValues(alpha: 0.22)
      : Color.alphaBlend(primary.withValues(alpha: 0.12), Colors.white);
  final Color pillText = dark
      ? HSLColor.fromColor(primary)
            .withLightness(0.78)
            .withSaturation(0.85)
            .toColor()
      : primary;

  final Color gradientEnd = Color.lerp(secondary, accent, 0.35) ?? secondary;

  return ResolvedAppPalette(
    id: id,
    name: name,
    brightness: brightness,
    primary: primary,
    secondary: secondary,
    accent: accent,
    gradientEnd: gradientEnd,
    background: background,
    surface: surface,
    mutedSurface: mutedSurface,
    textPrimary: textPrimary,
    textSecondary: textSecondary,
    labels: labels,
    border: border,
    divider: divider,
    success: success,
    successSurface: successSurface,
    warning: warning,
    warningSurface: warningSurface,
    error: error,
    errorSurface: errorSurface,
    pillSurface: pillSurface,
    pillText: pillText,
    infoChipText: dark ? const Color(0xFF93C5FD) : const Color(0xFF2D5BD0),
    infoChipSurface: dark ? const Color(0xFF15233D) : const Color(0xFFE8F0FE),
    chartPalette: <Color>[
      primary,
      accent,
      secondary,
      warning,
      success,
      HSLColor.fromColor(primary)
          .withHue((HSLColor.fromColor(primary).hue + 140) % 360)
          .toColor(),
      labels,
    ],
  );
}
