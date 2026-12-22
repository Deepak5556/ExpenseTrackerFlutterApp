import 'package:material_ui/material_ui.dart';

/// Static fallback colors (Sunset Orange / Ember default light palette).
/// Prefer `context.appColors` (`Theme.of(context).extension<AppThemeExtension>()`)
/// inside widgets so palette & dark/light switches apply dynamically across all screens.
abstract final class AppColors {
  static const Color brandStart = Color(0xFFB3260F);
  static const Color brandMiddle = Color(0xFFC23212);
  static const Color brandEnd = Color(0xFFC93B12);
  static const Color pressed = Color(0xFF8F1A07);
  static const Color accentOrange = Color(0xFFCC4608);
  static const Color amber = Color(0xFF9A4406);
  static const Color activeMonth = Color(0xFFB3260F);

  static const Color pageBackground = Color(0xFFF5F1EF);
  static const Color card = Color(0xFFFFFFFF);
  static const Color mutedSurface = Color(0xFFFAF7F6);
  static const Color border = Color(0xFFEDE6E3);
  static const Color divider = Color(0xFFF1EBE8);

  static const Color textPrimary = Color(0xFF1C1917);
  static const Color textSecondary = Color(0xFF57534E);
  static const Color labels = Color(0xFF665E59);
  static const Color onGradient = Color(0xFFFFFFFF);
  static const Color onGradientSecondary = Color(0xFFFCF2EE);

  static const Color income = Color(0xFF0B7A3B);
  static const Color incomeSurface = Color(0xFFE7F6EE);
  static const Color error = Color(0xFFB3261E);
  static const Color errorSurface = Color(0xFFFDECEC);
  static const Color timeChipText = Color(0xFF2D5BD0);
  static const Color timeChipSurface = Color(0xFFE8F0FE);
  static const Color orangePillText = Color(0xFFB53B08);
  static const Color orangePillSurface = Color(0xFFFFEADD);
  static const Color amberPillText = Color(0xFF9A4406);
  static const Color amberPillSurface = Color(0xFFFFF1D6);

  static const List<Color> chartPalette = <Color>[
    Color(0xFFF26A1B),
    Color(0xFFE08A0B),
    Color(0xFFC42A0E),
    Color(0xFFF5B84A),
    Color(0xFF8C3B1F),
    Color(0xFFFF9A6B),
    Color(0xFFA8A29E),
  ];

  static const LinearGradient brandGradient = LinearGradient(
    colors: <Color>[brandStart, brandMiddle, brandEnd],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const ColorScheme lightColorScheme = ColorScheme(
    brightness: Brightness.light,
    primary: brandStart,
    onPrimary: Colors.white,
    primaryContainer: orangePillSurface,
    onPrimaryContainer: orangePillText,
    secondary: accentOrange,
    onSecondary: Colors.white,
    secondaryContainer: amberPillSurface,
    onSecondaryContainer: amberPillText,
    tertiary: amber,
    onTertiary: Colors.white,
    tertiaryContainer: incomeSurface,
    onTertiaryContainer: income,
    error: error,
    onError: Colors.white,
    errorContainer: Color(0xFFF9DEDC),
    onErrorContainer: Color(0xFF410E0B),
    surface: card,
    onSurface: textPrimary,
    onSurfaceVariant: textSecondary,
    outline: border,
    outlineVariant: divider,
    shadow: Color(0xFF1C1917),
    scrim: Color(0x66000000),
    inverseSurface: Color(0xFF322F2D),
    onInverseSurface: Colors.white,
    inversePrimary: Color(0xFFFFB4A2),
    surfaceTint: brandStart,
  );
}

/// Semantic + dynamic palette colors accessed via `context.appColors`.
@immutable
class AppThemeExtension extends ThemeExtension<AppThemeExtension> {
  const AppThemeExtension({
    required this.gradientStart,
    required this.gradientMiddle,
    required this.gradientEnd,
    required this.pressed,
    required this.accentOrange,
    required this.amber,
    required this.activeMonth,
    required this.pageBackground,
    required this.card,
    required this.textPrimary,
    required this.textSecondary,
    required this.mutedSurface,
    required this.border,
    required this.divider,
    required this.labels,
    required this.onGradientSecondary,
    required this.income,
    required this.incomeSurface,
    required this.error,
    required this.errorSurface,
    required this.timeChipText,
    required this.timeChipSurface,
    required this.orangePillText,
    required this.orangePillSurface,
    required this.amberPillText,
    required this.amberPillSurface,
    required this.chartPalette,
  });

  final Color gradientStart;
  final Color gradientMiddle;
  final Color gradientEnd;
  final Color pressed;
  final Color accentOrange;
  final Color amber;
  final Color activeMonth;
  final Color pageBackground;
  final Color card;
  final Color textPrimary;
  final Color textSecondary;
  final Color mutedSurface;
  final Color border;
  final Color divider;
  final Color labels;
  final Color onGradientSecondary;
  final Color income;
  final Color incomeSurface;
  final Color error;
  final Color errorSurface;
  final Color timeChipText;
  final Color timeChipSurface;
  final Color orangePillText;
  final Color orangePillSurface;
  final Color amberPillText;
  final Color amberPillSurface;
  final List<Color> chartPalette;

  Color get brandStart => gradientStart;
  Color get danger => error;
  Color get dangerSurface => errorSurface;
  Color get warning => amberPillText;
  Color get warningSurface => amberPillSurface;

  LinearGradient get brandGradient => LinearGradient(
    colors: <Color>[gradientStart, gradientMiddle, gradientEnd],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const AppThemeExtension light = AppThemeExtension(
    gradientStart: AppColors.brandStart,
    gradientMiddle: AppColors.brandMiddle,
    gradientEnd: AppColors.brandEnd,
    pressed: AppColors.pressed,
    accentOrange: AppColors.accentOrange,
    amber: AppColors.amber,
    activeMonth: AppColors.activeMonth,
    pageBackground: AppColors.pageBackground,
    card: AppColors.card,
    textPrimary: AppColors.textPrimary,
    textSecondary: AppColors.textSecondary,
    mutedSurface: AppColors.mutedSurface,
    border: AppColors.border,
    divider: AppColors.divider,
    labels: AppColors.labels,
    onGradientSecondary: AppColors.onGradientSecondary,
    income: AppColors.income,
    incomeSurface: AppColors.incomeSurface,
    error: AppColors.error,
    errorSurface: AppColors.errorSurface,
    timeChipText: AppColors.timeChipText,
    timeChipSurface: AppColors.timeChipSurface,
    orangePillText: AppColors.orangePillText,
    orangePillSurface: AppColors.orangePillSurface,
    amberPillText: AppColors.amberPillText,
    amberPillSurface: AppColors.amberPillSurface,
    chartPalette: AppColors.chartPalette,
  );

  @override
  AppThemeExtension copyWith({
    Color? gradientStart,
    Color? gradientMiddle,
    Color? gradientEnd,
    Color? pressed,
    Color? accentOrange,
    Color? amber,
    Color? activeMonth,
    Color? pageBackground,
    Color? card,
    Color? textPrimary,
    Color? textSecondary,
    Color? mutedSurface,
    Color? border,
    Color? divider,
    Color? labels,
    Color? onGradientSecondary,
    Color? income,
    Color? incomeSurface,
    Color? error,
    Color? errorSurface,
    Color? timeChipText,
    Color? timeChipSurface,
    Color? orangePillText,
    Color? orangePillSurface,
    Color? amberPillText,
    Color? amberPillSurface,
    List<Color>? chartPalette,
  }) {
    return AppThemeExtension(
      gradientStart: gradientStart ?? this.gradientStart,
      gradientMiddle: gradientMiddle ?? this.gradientMiddle,
      gradientEnd: gradientEnd ?? this.gradientEnd,
      pressed: pressed ?? this.pressed,
      accentOrange: accentOrange ?? this.accentOrange,
      amber: amber ?? this.amber,
      activeMonth: activeMonth ?? this.activeMonth,
      pageBackground: pageBackground ?? this.pageBackground,
      card: card ?? this.card,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      mutedSurface: mutedSurface ?? this.mutedSurface,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      labels: labels ?? this.labels,
      onGradientSecondary: onGradientSecondary ?? this.onGradientSecondary,
      income: income ?? this.income,
      incomeSurface: incomeSurface ?? this.incomeSurface,
      error: error ?? this.error,
      errorSurface: errorSurface ?? this.errorSurface,
      timeChipText: timeChipText ?? this.timeChipText,
      timeChipSurface: timeChipSurface ?? this.timeChipSurface,
      orangePillText: orangePillText ?? this.orangePillText,
      orangePillSurface: orangePillSurface ?? this.orangePillSurface,
      amberPillText: amberPillText ?? this.amberPillText,
      amberPillSurface: amberPillSurface ?? this.amberPillSurface,
      chartPalette: chartPalette ?? this.chartPalette,
    );
  }

  @override
  AppThemeExtension lerp(
    covariant ThemeExtension<AppThemeExtension>? other,
    double t,
  ) {
    if (other is! AppThemeExtension) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    final int paletteLength = chartPalette.length < other.chartPalette.length
        ? chartPalette.length
        : other.chartPalette.length;

    return AppThemeExtension(
      gradientStart: mix(gradientStart, other.gradientStart),
      gradientMiddle: mix(gradientMiddle, other.gradientMiddle),
      gradientEnd: mix(gradientEnd, other.gradientEnd),
      pressed: mix(pressed, other.pressed),
      accentOrange: mix(accentOrange, other.accentOrange),
      amber: mix(amber, other.amber),
      activeMonth: mix(activeMonth, other.activeMonth),
      pageBackground: mix(pageBackground, other.pageBackground),
      card: mix(card, other.card),
      textPrimary: mix(textPrimary, other.textPrimary),
      textSecondary: mix(textSecondary, other.textSecondary),
      mutedSurface: mix(mutedSurface, other.mutedSurface),
      border: mix(border, other.border),
      divider: mix(divider, other.divider),
      labels: mix(labels, other.labels),
      onGradientSecondary: mix(onGradientSecondary, other.onGradientSecondary),
      income: mix(income, other.income),
      incomeSurface: mix(incomeSurface, other.incomeSurface),
      error: mix(error, other.error),
      errorSurface: mix(errorSurface, other.errorSurface),
      timeChipText: mix(timeChipText, other.timeChipText),
      timeChipSurface: mix(timeChipSurface, other.timeChipSurface),
      orangePillText: mix(orangePillText, other.orangePillText),
      orangePillSurface: mix(orangePillSurface, other.orangePillSurface),
      amberPillText: mix(amberPillText, other.amberPillText),
      amberPillSurface: mix(amberPillSurface, other.amberPillSurface),
      chartPalette: List<Color>.generate(
        paletteLength,
        (int index) => mix(chartPalette[index], other.chartPalette[index]),
        growable: false,
      ),
    );
  }
}

typedef AppThemeColors = AppThemeExtension;

extension BuildContextAppColors on BuildContext {
  AppThemeExtension get appColors =>
      Theme.of(this).extension<AppThemeExtension>() ?? AppThemeExtension.light;
}
