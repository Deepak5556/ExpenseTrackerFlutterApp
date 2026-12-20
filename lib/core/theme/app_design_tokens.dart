import 'package:material_ui/material_ui.dart';

abstract final class AppTypography {
  /// Change this one value to replace the bundled font family.
  static const String family = 'Inter';

  static const double largeTitle = 28;
  static const double titleLarge = 24;
  static const double titleMedium = 20;
  static const double titleSmall = 18;
  static const double headline = 16;
  static const double body = 15;
  static const double callout = 14;
  static const double subhead = 14;
  static const double footnote = 12.5;
  static const double caption = 12;
  static const double micro = 11;
  static const double heroAmount = 36;
  static const double kpiValue = 22;

  /// Width-aware scale multiplier that adapts gently to compact phones
  /// (< 360dp) and tablets (>= 600dp) using logical pixels while keeping
  /// accessibility [TextScaler] active.
  static double widthScaleFactor(double logicalWidth) {
    if (logicalWidth > 0 && logicalWidth < 360) return 0.94;
    if (logicalWidth >= 600) return 1.04;
    return 1.0;
  }

  static TextTheme textTheme(Color color, {double logicalWidth = 390}) {
    final double scale = widthScaleFactor(logicalWidth);
    TextStyle style(
      double size,
      FontWeight weight, {
      double tracking = 0,
      double height = 1.3,
    }) {
      final double scaledSize = double.parse((size * scale).toStringAsFixed(1));
      return TextStyle(
        color: color,
        fontFamily: family,
        fontSize: scaledSize,
        fontWeight: weight,
        height: height,
        letterSpacing: tracking,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        fontVariations: <FontVariation>[
          FontVariation('wght', weight.value.toDouble()),
          FontVariation('opsz', scaledSize),
        ],
      );
    }

    return TextTheme(
      displayLarge: style(
        largeTitle,
        FontWeight.w700,
        tracking: -0.6,
        height: 1.18,
      ),
      headlineLarge: style(
        titleLarge,
        FontWeight.w700,
        tracking: -0.3,
        height: 1.2,
      ),
      headlineMedium: style(
        titleMedium,
        FontWeight.w600,
        tracking: -0.2,
        height: 1.22,
      ),
      headlineSmall: style(titleSmall, FontWeight.w600, height: 1.24),
      titleLarge: style(headline, FontWeight.w600, height: 1.25),
      titleMedium: style(subhead, FontWeight.w600, height: 1.28),
      titleSmall: style(caption, FontWeight.w600, height: 1.28),
      bodyLarge: style(body, FontWeight.w400, height: 1.35),
      bodyMedium: style(callout, FontWeight.w400, height: 1.35),
      bodySmall: style(footnote, FontWeight.w400, height: 1.35),
      labelLarge: style(subhead, FontWeight.w600, height: 1.25),
      labelMedium: style(caption, FontWeight.w500, height: 1.25),
      labelSmall: style(micro, FontWeight.w500, tracking: 0.4, height: 1.25),
    );
  }
}

abstract final class AppSpacing {
  static const double x1 = 4;
  static const double x2 = 8;
  static const double x3 = 12;
  static const double x4 = 16;
  static const double x5 = 20;
  static const double x6 = 24;
  static const double x8 = 32;
  static const double x10 = 40;

  static const double pageCompact = 20;
  static const double pageMedium = 24;
  static const double contentMaxWidth = 1200;
  static const double cardPadding = 16;
}

abstract final class AppRadius {
  static const double card = 24;
  static const double tile = 16;
  static const double sheet = 28;
  static const double pill = 999;
}

abstract final class AppShadows {
  static const List<BoxShadow> card = <BoxShadow>[
    BoxShadow(color: Color(0x0B1C1917), blurRadius: 16, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x051C1917), blurRadius: 4, offset: Offset(0, 1)),
  ];

  static const List<BoxShadow> floating = <BoxShadow>[
    BoxShadow(
      color: Color(0x181C1917),
      blurRadius: 22,
      spreadRadius: -2,
      offset: Offset(0, 10),
    ),
    BoxShadow(color: Color(0x0D781E0A), blurRadius: 10, offset: Offset(0, 3)),
  ];

  static const List<BoxShadow> hero = <BoxShadow>[
    BoxShadow(color: Color(0x181C1917), blurRadius: 20, offset: Offset(0, 6)),
  ];
}

abstract final class AppMotion {
  static const Duration press = Duration(milliseconds: 120);
  static const Duration stateChange = Duration(milliseconds: 240);
  static const Duration chart = Duration(milliseconds: 500);
  static const Duration page = Duration(milliseconds: 300);
  static const Curve curve = Curves.easeOutCubic;
  static const double pressScale = 0.97;
  static const double listSlideDistance = 12;
}
