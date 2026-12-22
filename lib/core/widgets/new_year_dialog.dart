import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';

/// Centered New Year celebration modal displayed once per year per user when the
/// calendar year transitions and the new year's workspace is ready (or queued offline).
class NewYearTransitionDialog extends StatefulWidget {
  const NewYearTransitionDialog({
    required this.year,
    this.queuedOffline = false,
    super.key,
  });

  final int year;
  final bool queuedOffline;

  static Future<void> show(
    BuildContext context, {
    required int year,
    bool queuedOffline = false,
  }) => showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (BuildContext dialogContext) =>
        NewYearTransitionDialog(year: year, queuedOffline: queuedOffline),
  );

  @override
  State<NewYearTransitionDialog> createState() =>
      _NewYearTransitionDialogState();
}

class _NewYearTransitionDialogState extends State<NewYearTransitionDialog> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() {
      if (mounted) {
        setState(() => _visible = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppThemeColors colors = context.appColors;
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);
    final Duration animDuration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 380);

    return Dialog(
      backgroundColor: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: colors.border.withValues(alpha: 0.7)),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: AnimatedScale(
          scale: _visible || disableAnimations ? 1.0 : 0.92,
          duration: animDuration,
          curve: Curves.easeOutBack,
          child: AnimatedOpacity(
            opacity: _visible || disableAnimations ? 1.0 : 0.0,
            duration: animDuration,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.x6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[colors.brandStart, colors.gradientEnd],
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: colors.brandStart.withValues(alpha: 0.30),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.celebration_rounded,
                      color: Colors.white,
                      size: 34,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x4),
                  Text(
                    'Happy New Year ${widget.year}!',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x2),
                  Text(
                    'Your new financial year workspace is ready.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: colors.textSecondary, height: 1.4),
                  ),
                  const SizedBox(height: AppSpacing.x4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.x3),
                    decoration: BoxDecoration(
                      color: colors.mutedSurface,
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                      border: Border.all(
                        color: colors.border.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          widget.queuedOffline
                              ? Icons.cloud_queue_rounded
                              : Icons.folder_copy_outlined,
                          size: 18,
                          color: colors.brandStart,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.queuedOffline
                                ? 'Previous year records stay accessible. ${widget.year} Drive folders are queued and will sync automatically when you are back online.'
                                : 'ExpenseTracker/${widget.year}/ subfolders (Expense, Income, Reports, Backup) are initialized while keeping previous year records safe.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: colors.textSecondary,
                                  height: 1.35,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x5),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Continue'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
