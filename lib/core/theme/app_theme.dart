import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_design_tokens.dart';
import 'app_palettes.dart';

ThemeData buildLightTheme({double logicalWidth = 390}) {
  return buildThemeForPalette(
    AppPalettes.resolve(
      paletteId: AppPalettes.defaultPaletteId,
      brightness: Brightness.light,
    ),
    logicalWidth: logicalWidth,
  );
}

ThemeData buildThemeForPalette(
  ResolvedAppPalette palette, {
  double logicalWidth = 390,
}) {
  final ColorScheme scheme = ColorScheme(
    brightness: palette.brightness,
    primary: palette.primary,
    onPrimary: Colors.white,
    primaryContainer: palette.pillSurface,
    onPrimaryContainer: palette.pillText,
    secondary: palette.secondary,
    onSecondary: Colors.white,
    secondaryContainer: palette.warningSurface,
    onSecondaryContainer: palette.warning,
    tertiary: palette.accent,
    onTertiary: Colors.white,
    tertiaryContainer: palette.successSurface,
    onTertiaryContainer: palette.success,
    error: palette.error,
    onError: Colors.white,
    errorContainer: palette.errorSurface,
    onErrorContainer: palette.error,
    surface: palette.surface,
    onSurface: palette.textPrimary,
    onSurfaceVariant: palette.textSecondary,
    outline: palette.border,
    outlineVariant: palette.divider,
    shadow: const Color(0xFF1C1917),
    scrim: const Color(0x66000000),
    inverseSurface: palette.isDark
        ? const Color(0xFFE7E5E4)
        : const Color(0xFF322F2D),
    onInverseSurface: palette.isDark ? const Color(0xFF1C1917) : Colors.white,
    inversePrimary: palette.pillText,
    surfaceTint: palette.primary,
  );

  final AppThemeExtension ext = AppThemeExtension(
    gradientStart: palette.primary,
    gradientMiddle: palette.secondary,
    gradientEnd: palette.gradientEnd,
    pressed: Color.lerp(palette.primary, Colors.black, 0.18) ?? palette.primary,
    accentOrange: palette.accent,
    amber: palette.warning,
    activeMonth: palette.primary,
    pageBackground: palette.background,
    card: palette.surface,
    textPrimary: palette.textPrimary,
    textSecondary: palette.textSecondary,
    mutedSurface: palette.mutedSurface,
    border: palette.border,
    divider: palette.divider,
    labels: palette.labels,
    onGradientSecondary: const Color(0xFFFAF6F4),
    income: palette.success,
    incomeSurface: palette.successSurface,
    error: palette.error,
    errorSurface: palette.errorSurface,
    timeChipText: palette.infoChipText,
    timeChipSurface: palette.infoChipSurface,
    orangePillText: palette.pillText,
    orangePillSurface: palette.pillSurface,
    amberPillText: palette.warning,
    amberPillSurface: palette.warningSurface,
    chartPalette: palette.chartPalette,
  );

  final TextTheme textTheme = AppTypography.textTheme(
    palette.textPrimary,
    logicalWidth: logicalWidth,
  );
  final RoundedSuperellipseBorder cardShape = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.circular(AppRadius.card),
    side: BorderSide(color: palette.border),
  );
  final RoundedSuperellipseBorder controlShape = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.circular(AppRadius.tile),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: palette.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    canvasColor: palette.surface,
    cardColor: palette.surface,
    popupMenuTheme: PopupMenuThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      textStyle: AppTypography.textTheme(
        palette.textPrimary,
        logicalWidth: logicalWidth,
      ).bodyMedium,
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: AppTypography.textTheme(
        palette.textPrimary,
        logicalWidth: logicalWidth,
      ).bodyMedium,
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll<Color>(palette.surface),
        surfaceTintColor: const WidgetStatePropertyAll<Color>(
          Colors.transparent,
        ),
      ),
    ),
    fontFamily: AppTypography.family,
    textTheme: textTheme,
    visualDensity: VisualDensity.standard,
    iconTheme: IconThemeData(size: 22, color: palette.textSecondary),
    extensions: <ThemeExtension<dynamic>>[ext],
    appBarTheme: AppBarThemeData(
      backgroundColor: palette.background,
      foregroundColor: palette.textPrimary,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: textTheme.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: cardShape,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: palette.mutedSurface,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.x4,
        vertical: AppSpacing.x3,
      ),
      hintStyle: AppTypography.textTheme(
        palette.labels,
        logicalWidth: logicalWidth,
      ).bodyMedium,
      labelStyle: AppTypography.textTheme(
        palette.textSecondary,
        logicalWidth: logicalWidth,
      ).bodyMedium,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.tile),
        borderSide: BorderSide(color: palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.tile),
        borderSide: BorderSide(color: palette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.tile),
        borderSide: BorderSide(color: palette.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.tile),
        borderSide: BorderSide(color: palette.error),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.mutedSurface,
      selectedColor: palette.pillSurface,
      disabledColor: palette.divider,
      secondarySelectedColor: palette.pillSurface,
      labelStyle: AppTypography.textTheme(
        palette.textSecondary,
        logicalWidth: logicalWidth,
      ).labelMedium!,
      secondaryLabelStyle: AppTypography.textTheme(
        palette.pillText,
        logicalWidth: logicalWidth,
      ).labelMedium!,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.x2),
      side: BorderSide(color: palette.border),
      shape: const StadiumBorder(),
      showCheckmark: false,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: palette.primary,
        foregroundColor: Colors.white,
        disabledBackgroundColor: palette.border,
        disabledForegroundColor: palette.labels,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.x4),
        shape: controlShape,
        textStyle: AppTypography.textTheme(
          Colors.white,
          logicalWidth: logicalWidth,
        ).labelLarge,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.x4,
          vertical: AppSpacing.x2,
        ),
        shape: controlShape,
        textStyle: AppTypography.textTheme(
          Colors.white,
          logicalWidth: logicalWidth,
        ).labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.pillText,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.x3,
          vertical: AppSpacing.x2,
        ),
        side: BorderSide(color: palette.border),
        shape: controlShape,
        textStyle: AppTypography.textTheme(
          palette.pillText,
          logicalWidth: logicalWidth,
        ).labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.pillText,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.x3,
          vertical: AppSpacing.x1,
        ),
        shape: controlShape,
        textStyle: AppTypography.textTheme(
          palette.pillText,
          logicalWidth: logicalWidth,
        ).labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: palette.pillSurface,
      elevation: 0,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>(
        (Set<WidgetState> states) => AppTypography.textTheme(
          states.contains(WidgetState.selected)
              ? palette.pillText
              : palette.textSecondary,
          logicalWidth: logicalWidth,
        ).labelSmall,
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: palette.surface,
      selectedIconTheme: IconThemeData(color: palette.pillText),
      unselectedIconTheme: IconThemeData(color: palette.labels),
      selectedLabelTextStyle: AppTypography.textTheme(
        palette.pillText,
        logicalWidth: logicalWidth,
      ).labelMedium,
      unselectedLabelTextStyle: AppTypography.textTheme(
        palette.labels,
        logicalWidth: logicalWidth,
      ).labelMedium,
      indicatorColor: palette.pillSurface,
      useIndicator: true,
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.x4),
      minVerticalPadding: AppSpacing.x2,
      iconColor: palette.pillText,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.tile),
      ),
      titleTextStyle: AppTypography.textTheme(
        palette.textPrimary,
        logicalWidth: logicalWidth,
      ).bodyMedium,
      subtitleTextStyle: AppTypography.textTheme(
        palette.textSecondary,
        logicalWidth: logicalWidth,
      ).bodySmall,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: palette.surface,
      showDragHandle: true,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      titleTextStyle: AppTypography.textTheme(
        palette.textPrimary,
        logicalWidth: logicalWidth,
      ).titleLarge,
      contentTextStyle: AppTypography.textTheme(
        palette.textSecondary,
        logicalWidth: logicalWidth,
      ).bodyMedium,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: palette.isDark
          ? const Color(0xFF292524)
          : const Color(0xFF1C1917),
      contentTextStyle: AppTypography.textTheme(
        Colors.white,
        logicalWidth: logicalWidth,
      ).bodyMedium,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.tile),
      ),
      insetPadding: const EdgeInsets.all(AppSpacing.x4),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith<Color?>(
        (Set<WidgetState> states) => states.contains(WidgetState.selected)
            ? palette.primary
            : palette.labels,
      ),
      trackColor: WidgetStateProperty.resolveWith<Color?>(
        (Set<WidgetState> states) => states.contains(WidgetState.selected)
            ? palette.pillSurface
            : palette.mutedSurface,
      ),
      trackOutlineColor: WidgetStatePropertyAll<Color>(palette.border),
    ),
    dividerTheme: DividerThemeData(
      color: palette.divider,
      thickness: 1,
      space: 1,
    ),
  );
}
