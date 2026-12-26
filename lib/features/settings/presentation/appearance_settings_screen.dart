import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_palettes.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../appearance_preferences_controller.dart';
import 'navigation_settings_screen.dart';

class AppearanceSettingsScreen extends ConsumerWidget {
  const AppearanceSettingsScreen({super.key});

  Future<void> _openCustomPaletteEditor(
    BuildContext context,
    WidgetRef ref,
    CustomPaletteData? existing,
  ) async {
    final CustomPaletteData? updated = await showDialog<CustomPaletteData>(
      context: context,
      builder: (_) => _CustomPaletteEditorDialog(
        initial: existing ?? CustomPaletteData.starter,
      ),
    );
    if (updated == null || !context.mounted) return;
    await ref
        .read(appearancePreferencesProvider.notifier)
        .saveCustomPalette(updated, activate: true);
    if (context.mounted) {
      AppFeedback.showSuccess(context, 'Custom color palette applied');
    }
  }

  Future<void> _confirmDeleteCustomPalette(
    BuildContext context,
    WidgetRef ref,
    AppearancePreferencesState state,
  ) async {
    if (state.isUsingCustomPalette) {
      AppFeedback.showError(
        context,
        'Switch to another palette before deleting your active custom theme.',
      );
      return;
    }
    final bool confirmed = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Delete Custom Palette?',
      message: 'Remove your saved custom colors? You can create a new custom palette anytime.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final bool deleted = await ref
        .read(appearancePreferencesProvider.notifier)
        .deleteCustomPalette();
    if (context.mounted) {
      if (deleted) {
        AppFeedback.showSuccess(context, 'Custom palette removed');
      } else {
        AppFeedback.showError(
          context,
          'Switch to another palette before deleting your custom theme.',
        );
      }
    }
  }

  Future<void> _confirmResetDefaults(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final bool confirmed = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Reset appearance to defaults?',
      message: 'This restores Sunset Orange in Light Mode.',
      confirmLabel: 'Reset',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(appearancePreferencesProvider.notifier).resetAllToDefaults();
    if (context.mounted) {
      AppFeedback.showSuccess(context, 'Appearance reset to defaults');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppearancePreferencesState state = ref.watch(
      appearancePreferencesProvider,
    );
    final AppearancePreferencesController controller = ref.read(
      appearancePreferencesProvider.notifier,
    );
    final AppThemeExtension colors = context.appColors;
    final Brightness effectiveBrightness =
        state.themeMode == AppThemeModePreference.dark ||
            (state.themeMode == AppThemeModePreference.system &&
                MediaQuery.platformBrightnessOf(context) == Brightness.dark)
        ? Brightness.dark
        : Brightness.light;

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(title: const Text('Appearance & Feedback')),
      body: ResponsivePage(
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SettingsSectionCard(
              title: 'Theme Mode',
              child: SegmentedButton<AppThemeModePreference>(
                segments: <ButtonSegment<AppThemeModePreference>>[
                  for (final AppThemeModePreference mode
                      in AppThemeModePreference.values)
                    ButtonSegment<AppThemeModePreference>(
                      value: mode,
                      label: Text(
                        switch (mode) {
                          AppThemeModePreference.system => 'System',
                          AppThemeModePreference.light => 'Light',
                          AppThemeModePreference.dark => 'Dark',
                        },
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      icon: Icon(switch (mode) {
                        AppThemeModePreference.system =>
                          Icons.brightness_auto_outlined,
                        AppThemeModePreference.light =>
                          Icons.light_mode_outlined,
                        AppThemeModePreference.dark => Icons.dark_mode_outlined,
                      }),
                    ),
                ],
                selected: <AppThemeModePreference>{state.themeMode},
                onSelectionChanged: (Set<AppThemeModePreference> next) {
                  if (next.isNotEmpty) {
                    controller.setThemeMode(next.first);
                  }
                },
              ),
            ),
            SettingsSectionCard(
              title: 'Live Theme Preview',
              child: _LiveAppearancePreviewBanner(
                resolved: AppPalettes.resolve(
                  paletteId: state.paletteId,
                  brightness: effectiveBrightness,
                  customData: state.customPalette,
                ),
                paletteName: state.isUsingCustomPalette
                    ? 'Custom Theme'
                    : AppPalettes.byId(state.paletteId).name,
                brightness: effectiveBrightness,
              ),
            ),
            SettingsSectionCard(
              title: 'Color Palettes',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Select a palette to apply it instantly across every screen, button, card, and chart.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  LayoutBuilder(
                    builder: (BuildContext ctx, BoxConstraints constraints) {
                      final double w = constraints.maxWidth;
                      final int cols = w >= 660 ? 3 : (w >= 420 ? 2 : 1);
                      const double gap = AppSpacing.x2;
                      final double cardWidth = (w - (gap * (cols - 1))) / cols;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: <Widget>[
                          for (final AppPaletteDefinition def
                              in AppPalettes.predefined)
                            SizedBox(
                              width: cardWidth,
                              child: _PalettePreviewCard(
                                key: Key('palette-card-${def.id}'),
                                title: def.name,
                                subtitle: def.subtitle,
                                resolved: def.resolve(effectiveBrightness),
                                selected: state.paletteId == def.id,
                                onTap: () => controller.selectPalette(def.id),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            SettingsSectionCard(
              title: 'Custom Color Palette',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (state.customPalette != null) ...<Widget>[
                    _PalettePreviewCard(
                      key: const Key('palette-card-custom'),
                      title: 'Custom Theme',
                      subtitle: state.isUsingCustomPalette
                          ? 'Currently active · Tap Edit to customize'
                          : 'Saved custom palette · Tap to apply',
                      resolved: AppPalettes.resolve(
                        paletteId: AppPalettes.customPaletteId,
                        brightness: effectiveBrightness,
                        customData: state.customPalette,
                      ),
                      selected: state.isUsingCustomPalette,
                      onTap: () =>
                          controller.selectPalette(AppPalettes.customPaletteId),
                    ),
                    const SizedBox(height: AppSpacing.x3),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('edit-custom-palette-btn'),
                            onPressed: () => _openCustomPaletteEditor(
                              context,
                              ref,
                              state.customPalette,
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Text('Edit Custom'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.x2),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('delete-custom-palette-btn'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.error,
                              side: BorderSide(color: colors.border),
                            ),
                            onPressed: () => _confirmDeleteCustomPalette(
                              context,
                              ref,
                              state,
                            ),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                            label: const Text('Remove'),
                          ),
                        ),
                      ],
                    ),
                  ] else ...<Widget>[
                    Text(
                      'Design your own palette with custom primary, secondary, accent, and background colors with contrast validation.',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colors.textSecondary),
                    ),
                    const SizedBox(height: AppSpacing.x3),
                    FilledButton.icon(
                      key: const Key('create-custom-palette-btn'),
                      onPressed: () =>
                          _openCustomPaletteEditor(context, ref, null),
                      icon: const Icon(Icons.color_lens_outlined, size: 18),
                      label: const Text('Create Custom Palette'),
                    ),
                  ],
                ],
              ),
            ),
            SettingsSectionCard(
              title: 'Delete Feedback',
              child: Column(
                children: <Widget>[
                  SwitchListTile.adaptive(
                    key: const Key('delete-sound-switch'),
                    contentPadding: EdgeInsets.zero,
                    value: state.deleteSoundEnabled,
                    onChanged: controller.setDeleteSoundEnabled,
                    title: const Text(
                      'Enable Delete Sound',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Play a short subtle sound after deleting a record',
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile.adaptive(
                    key: const Key('delete-vibration-switch'),
                    contentPadding: EdgeInsets.zero,
                    value: state.deleteVibrationEnabled,
                    onChanged: controller.setDeleteVibrationEnabled,
                    title: const Text(
                      'Enable Delete Vibration',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Trigger gentle haptic feedback when deletion succeeds',
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.x6),
              child: OutlinedButton.icon(
                key: const Key('appearance-reset-defaults-btn'),
                onPressed: () => _confirmResetDefaults(context, ref),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('Reset Appearance to Default'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PalettePreviewCard extends StatelessWidget {
  const _PalettePreviewCard({
    required this.title,
    required this.subtitle,
    required this.resolved,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String title;
  final String subtitle;
  final ResolvedAppPalette resolved;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    return Material(
      color: resolved.surface,
      borderRadius: BorderRadius.circular(AppRadius.tile),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.x3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.tile),
            border: Border.all(
              color: selected ? colors.brandStart : resolved.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: resolved.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: colors.brandStart,
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: resolved.textSecondary),
              ),
              const SizedBox(height: AppSpacing.x2),
              Row(
                children: <Widget>[
                  _ColorDot(color: resolved.primary),
                  const SizedBox(width: 6),
                  _ColorDot(color: resolved.secondary),
                  const SizedBox(width: 6),
                  _ColorDot(color: resolved.accent),
                  const SizedBox(width: 6),
                  _ColorDot(
                    color: resolved.background,
                    border: resolved.border,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.x2),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.x2,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: resolved.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: resolved.border),
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[resolved.primary, resolved.secondary],
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Theme Card',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: resolved.textPrimary,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: resolved.pillSurface,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Style',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: resolved.pillText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color, this.border});

  final Color color;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: border ?? Colors.black12),
      ),
    );
  }
}

class _CustomPaletteEditorDialog extends StatefulWidget {
  const _CustomPaletteEditorDialog({required this.initial});

  final CustomPaletteData initial;

  @override
  State<_CustomPaletteEditorDialog> createState() =>
      _CustomPaletteEditorDialogState();
}

enum _EditingRole { primary, secondary, accent, background }

class _CustomPaletteEditorDialogState
    extends State<_CustomPaletteEditorDialog> {
  late CustomPaletteData _draft;
  _EditingRole _activeRole = _EditingRole.primary;

  static const List<Color> _accentSwatches = <Color>[
    Color(0xFFB3260F),
    Color(0xFFEA580C),
    Color(0xFF1D4ED8),
    Color(0xFF0284C7),
    Color(0xFF0F766E),
    Color(0xFF15803D),
    Color(0xFF6D28D9),
    Color(0xFFBE185D),
    Color(0xFF334155),
    Color(0xFFD97706),
    Color(0xFF0891B2),
    Color(0xFF4F46E5),
  ];

  static const List<Color> _bgSwatches = <Color>[
    Color(0xFFF5F1EF),
    Color(0xFFF3F6FC),
    Color(0xFFF2F9F8),
    Color(0xFFF7F4FD),
    Color(0xFFFAFAFA),
    Color(0xFFFDF3F7),
    Color(0xFF0F172A),
    Color(0xFF111827),
    Color(0xFF17110F),
    Color(0xFF121212),
  ];

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
  }

  Color get _activeColor => switch (_activeRole) {
    _EditingRole.primary => _draft.primary,
    _EditingRole.secondary => _draft.secondary,
    _EditingRole.accent => _draft.accent,
    _EditingRole.background => _draft.background,
  };

  void _updateActiveColor(Color c) {
    final int v = c.toARGB32();
    setState(() {
      _draft = switch (_activeRole) {
        _EditingRole.primary => _draft.copyWith(primaryValue: v),
        _EditingRole.secondary => _draft.copyWith(secondaryValue: v),
        _EditingRole.accent => _draft.copyWith(accentValue: v),
        _EditingRole.background => _draft.copyWith(backgroundValue: v),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final PaletteContrastCheck contrast = AppPalettes.evaluateCustomContrast(
      _draft,
    );
    final bool bgIsDark = _draft.background.computeLuminance() < 0.35;
    final ResolvedAppPalette preview = AppPalettes.resolve(
      paletteId: AppPalettes.customPaletteId,
      brightness: bgIsDark ? Brightness.dark : Brightness.light,
      customData: _draft,
    );
    final List<Color> swatches = _activeRole == _EditingRole.background
        ? _bgSwatches
        : _accentSwatches;

    return AlertDialog(
      title: const Text('Custom Color Palette'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Live Mini App Preview
              Container(
                padding: const EdgeInsets.all(AppSpacing.x3),
                decoration: BoxDecoration(
                  color: preview.background,
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                  border: Border.all(color: preview.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.x3,
                        vertical: AppSpacing.x2,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[preview.primary, preview.secondary],
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            'Live Preview',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          Icon(
                            Icons.auto_awesome_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.x2),
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.x2),
                      decoration: BoxDecoration(
                        color: preview.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: preview.border),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'Monthly Budget · Contrast ${contrast.bodyContrastRatio.toStringAsFixed(1)}:1',
                              style: TextStyle(
                                color: preview.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: preview.accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'Sample',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.x3),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final _EditingRole role in _EditingRole.values)
                    ChoiceChip(
                      label: Text(switch (role) {
                        _EditingRole.primary => 'Primary',
                        _EditingRole.secondary => 'Secondary',
                        _EditingRole.accent => 'Accent',
                        _EditingRole.background => 'Background',
                      }),
                      selected: _activeRole == role,
                      onSelected: (_) => setState(() => _activeRole = role),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.x3),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final Color swatch in swatches)
                    InkWell(
                      onTap: () => _updateActiveColor(swatch),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: swatch,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _activeColor.toARGB32() == swatch.toARGB32()
                                ? Theme.of(context).colorScheme.primary
                                : Colors.black26,
                            width: _activeColor.toARGB32() == swatch.toARGB32()
                                ? 2.5
                                : 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.x3),
              _ChannelSlider(
                label: 'Red',
                value: (_activeColor.r * 255.0).roundToDouble(),
                activeColor: Colors.red,
                onChanged: (double v) => _updateActiveColor(
                  Color.fromARGB(
                    255,
                    v.round(),
                    (_activeColor.g * 255.0).round(),
                    (_activeColor.b * 255.0).round(),
                  ),
                ),
              ),
              _ChannelSlider(
                label: 'Green',
                value: (_activeColor.g * 255.0).roundToDouble(),
                activeColor: Colors.green,
                onChanged: (double v) => _updateActiveColor(
                  Color.fromARGB(
                    255,
                    (_activeColor.r * 255.0).round(),
                    v.round(),
                    (_activeColor.b * 255.0).round(),
                  ),
                ),
              ),
              _ChannelSlider(
                label: 'Blue',
                value: (_activeColor.b * 255.0).roundToDouble(),
                activeColor: Colors.blue,
                onChanged: (double v) => _updateActiveColor(
                  Color.fromARGB(
                    255,
                    (_activeColor.r * 255.0).round(),
                    (_activeColor.g * 255.0).round(),
                    v.round(),
                  ),
                ),
              ),
              if (!contrast.isReadable) ...<Widget>[
                const SizedBox(height: AppSpacing.x2),
                Container(
                  key: const Key('custom-palette-contrast-warning'),
                  padding: const EdgeInsets.all(AppSpacing.x2),
                  decoration: BoxDecoration(
                    color: context.appColors.amberPillSurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    contrast.warnings.join('\n'),
                    style: TextStyle(
                      color: context.appColors.amberPillText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('custom-palette-reset-btn'),
          onPressed: () => setState(() => _draft = CustomPaletteData.starter),
          child: const Text('Reset to Default'),
        ),
        TextButton(
          key: const Key('custom-palette-cancel-btn'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel Changes'),
        ),
        FilledButton(
          key: const Key('custom-palette-save-btn'),
          onPressed: () => Navigator.of(context).pop(_draft),
          child: const Text('Save Custom Theme'),
        ),
      ],
    );
  }
}

class _ChannelSlider extends StatelessWidget {
  const _ChannelSlider({
    required this.label,
    required this.value,
    required this.activeColor,
    required this.onChanged,
  });

  final String label;
  final double value;
  final Color activeColor;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 44,
          child: Text(label, style: Theme.of(context).textTheme.labelSmall),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(0, 255),
            min: 0,
            max: 255,
            activeColor: activeColor,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 30,
          child: Text(
            '${value.round()}',
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
      ],
    );
  }
}

class _LiveAppearancePreviewBanner extends StatelessWidget {
  const _LiveAppearancePreviewBanner({
    required this.resolved,
    required this.paletteName,
    required this.brightness,
  });

  final ResolvedAppPalette resolved;
  final String paletteName;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final bool isDark = brightness == Brightness.dark;
    return Container(
      key: const Key('appearance-live-preview'),
      padding: const EdgeInsets.all(AppSpacing.x3),
      decoration: BoxDecoration(
        color: resolved.background,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: resolved.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppSpacing.x3),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[resolved.primary, resolved.secondary],
              ),
              borderRadius: BorderRadius.circular(AppRadius.tile),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        paletteName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      Text(
                        isDark ? 'Dark mode active' : 'Light mode active',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.palette_outlined,
                        color: Colors.white,
                        size: 14,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Preview',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x2),
          Container(
            padding: const EdgeInsets.all(AppSpacing.x3),
            decoration: BoxDecoration(
              color: resolved.surface,
              borderRadius: BorderRadius.circular(AppRadius.tile),
              border: Border.all(color: resolved.border),
            ),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 14,
                  backgroundColor: resolved.pillSurface,
                  child: Icon(
                    Icons.receipt_long_rounded,
                    size: 16,
                    color: resolved.pillText,
                  ),
                ),
                const SizedBox(width: AppSpacing.x2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Surface & Typography Preview',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: resolved.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        'High-contrast card text & borders',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: resolved.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: resolved.successSurface,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Text(
                    'Ready',
                    style: TextStyle(
                      color: resolved.success,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
