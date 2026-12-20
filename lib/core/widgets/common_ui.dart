import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';
import '../theme/app_icons.dart';
import 'design_system_widgets.dart';

/// Shared primary CTA button following the unified Kanakupillai design system.
class CommonPrimaryButton extends StatelessWidget {
  const CommonPrimaryButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.fullWidth = true,
    this.backgroundColor,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool fullWidth;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final ButtonStyle? style = backgroundColor == null
        ? null
        : FilledButton.styleFrom(backgroundColor: backgroundColor);
    final Widget button = icon != null && !loading
        ? FilledButton.icon(
            onPressed: loading ? null : onPressed,
            style: style,
            icon: Icon(icon, size: 18),
            label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          )
        : FilledButton(
            onPressed: loading ? null : onPressed,
            style: style,
            child: loading
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          );

    if (!fullWidth) return button;
    return SizedBox(width: double.infinity, child: button);
  }
}

/// Shared secondary outlined action button with 48dp touch height.
class CommonSecondaryButton extends StatelessWidget {
  const CommonSecondaryButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.fullWidth = false,
    this.foregroundColor,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool fullWidth;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final ButtonStyle? style = foregroundColor == null
        ? null
        : OutlinedButton.styleFrom(
            foregroundColor: foregroundColor,
            side: BorderSide(color: foregroundColor!.withValues(alpha: 0.45)),
          );
    final Widget button = icon != null
        ? OutlinedButton.icon(
            onPressed: onPressed,
            style: style,
            icon: Icon(icon, size: 18),
            label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          )
        : OutlinedButton(
            onPressed: onPressed,
            style: style,
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          );
    if (!fullWidth) return button;
    return SizedBox(width: double.infinity, child: button);
  }
}

/// Consistent section label header above cards and field groups.
class CommonSectionHeader extends StatelessWidget {
  const CommonSectionHeader({
    required this.title,
    this.trailing,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: context.appColors.labels,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Shared card wrapper composing [SurfaceCard] with optional header.
class CommonCard extends StatelessWidget {
  const CommonCard({
    required this.child,
    this.title,
    this.trailing,
    this.padding = const EdgeInsets.all(AppSpacing.x4),
    this.margin = EdgeInsets.zero,
    this.onTap,
    super.key,
  });

  final Widget child;
  final String? title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: padding,
      margin: margin,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (title != null) ...<Widget>[
            CommonSectionHeader(title: title!, trailing: trailing),
            const SizedBox(height: AppSpacing.x3),
          ],
          child,
        ],
      ),
    );
  }
}

/// Single-icon tappable selector field matching the unified input styling.
class CommonSelectorField extends StatelessWidget {
  const CommonSelectorField({
    required this.valueText,
    required this.onTap,
    this.label,
    this.placeholder = 'Select',
    this.isPlaceholder = false,
    this.leadingIcon,
    this.leadingIconWidget,
    this.errorText,
    this.enabled = true,
    this.trailingIcon = AppIcons.chevronDown,
    super.key,
  });

  final String? label;
  final String valueText;
  final String placeholder;
  final bool isPlaceholder;
  final IconData? leadingIcon;
  final Widget? leadingIconWidget;
  final String? errorText;
  final bool enabled;
  final IconData trailingIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (label != null) ...<Widget>[
          CommonSectionHeader(title: label!),
          const SizedBox(height: AppSpacing.x1),
        ],
        Material(
          color: colors.mutedSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.tile),
            side: BorderSide(
              color: errorText != null ? colors.error : colors.border,
              width: errorText != null ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.x3,
                  vertical: AppSpacing.x2,
                ),
                child: Row(
                  children: <Widget>[
                    if (leadingIconWidget != null) ...<Widget>[
                      leadingIconWidget!,
                      const SizedBox(width: AppSpacing.x2),
                    ] else if (leadingIcon != null) ...<Widget>[
                      Icon(
                        leadingIcon,
                        size: 20,
                        color: isPlaceholder
                            ? colors.labels
                            : colors.brandStart,
                      ),
                      const SizedBox(width: AppSpacing.x2),
                    ],
                    Expanded(
                      child: Text(
                        isPlaceholder ? placeholder : valueText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: isPlaceholder
                              ? colors.labels
                              : colors.textPrimary,
                          fontWeight: isPlaceholder
                              ? FontWeight.w400
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.x1),
                    Icon(trailingIcon, size: 20, color: colors.labels),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (errorText != null) ...<Widget>[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.x2),
            child: Text(
              errorText!,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.error, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ],
    );
  }
}

/// Consistent pill search field used in modal sheets and management screens.
class CommonSearchField extends StatelessWidget {
  const CommonSearchField({
    required this.controller,
    required this.hintText,
    required this.onChanged,
    this.autofocus = false,
    super.key,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (BuildContext context, TextEditingValue value, Widget? _) {
        return TextField(
          controller: controller,
          autofocus: autofocus,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: hintText,
            fillColor: context.appColors.mutedSurface,
            prefixIcon: const Icon(AppIcons.search, size: 20),
            suffixIcon: value.text.isNotEmpty
                ? IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                    icon: const Icon(AppIcons.clear, size: 18),
                  )
                : null,
          ),
        );
      },
    );
  }
}

/// Unified modal bottom sheet opener using [AppRadius.sheet] and [AppColors.card].
Future<T?> showCommonBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool showDragHandle = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    showDragHandle: showDragHandle,
    useSafeArea: true,
    backgroundColor: context.appColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    builder: builder,
  );
}

/// Unified confirmation dialog with clear non-destructive or destructive styling.
Future<bool> showCommonConfirmDialog({
  required BuildContext context,
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    builder: (BuildContext ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: context.appColors.error)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}
