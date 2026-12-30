import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../errors/app_error_handler.dart';
import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';
import '../../services/connectivity_service.dart';

/// Compact live connection indicator pill shown on offline/recovery views.
class ConnectionStatusBadge extends ConsumerWidget {
  const ConnectionStatusBadge({this.checking = false, super.key});

  final bool checking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ConnectivityState conn = ref.watch(connectivityServiceProvider);
    final AppThemeExtension colors = context.appColors;
    final bool isChecking = checking || conn.isChecking;
    final bool online = conn.isOnline;

    final Color bg = isChecking
        ? colors.orangePillSurface
        : online
        ? colors.incomeSurface
        : colors.dangerSurface;
    final Color fg = isChecking
        ? colors.orangePillText
        : online
        ? colors.income
        : colors.danger;
    final String label = isChecking
        ? 'Checking connection…'
        : online
        ? 'Back online'
        : 'Offline';

    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppMotion.stateChange,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.x3,
        vertical: AppSpacing.x1 + 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: fg.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (isChecking)
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                valueColor: AlwaysStoppedAnimation<Color>(fg),
              ),
            )
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
              letterSpacing: 0,
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-screen / full-body friendly error state used when a screen requires
/// connectivity or cannot render cached data.
class AppErrorScreen extends StatefulWidget {
  const AppErrorScreen({
    required this.error,
    this.onRetry,
    this.retryLabel = 'Try Again',
    this.secondaryLabel,
    this.onSecondaryAction,
    this.showConnectionBadge = true,
    super.key,
  });

  factory AppErrorScreen.noInternet({
    Key? key,
    VoidCallback? onRetry,
    String retryLabel = 'Try Again',
    String? secondaryLabel,
    VoidCallback? onSecondaryAction,
  }) => AppErrorScreen(
    key: key,
    error: const AppUserError.noInternet(),
    onRetry: onRetry,
    retryLabel: retryLabel,
    secondaryLabel: secondaryLabel,
    onSecondaryAction: onSecondaryAction,
  );

  final AppUserError error;
  final FutureOr<void> Function()? onRetry;
  final String retryLabel;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryAction;
  final bool showConnectionBadge;

  @override
  State<AppErrorScreen> createState() => _AppErrorScreenState();
}

class _AppErrorScreenState extends State<AppErrorScreen> {
  bool _retrying = false;

  Future<void> _handleRetry() async {
    final FutureOr<void> Function()? action = widget.onRetry;
    if (action == null || _retrying) return;
    setState(() => _retrying = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => _retrying = false);
      }
    }
  }

  IconData _iconFor(AppErrorType type) => switch (type) {
    AppErrorType.noInternet => Icons.wifi_off_rounded,
    AppErrorType.serviceUnavailable => Icons.cloud_off_rounded,
    AppErrorType.authFailed => Icons.no_accounts_rounded,
    AppErrorType.sessionExpired => Icons.lock_clock_rounded,
    AppErrorType.syncUnavailable => Icons.sync_problem_rounded,
    AppErrorType.timeout => Icons.hourglass_disabled_rounded,
    AppErrorType.invalidResponse => Icons.article_outlined,
    AppErrorType.unexpected => Icons.error_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final bool reducedMotion = MediaQuery.disableAnimationsOf(context);
    final bool isOfflineStyle =
        widget.error.type == AppErrorType.noInternet ||
        widget.error.type == AppErrorType.timeout ||
        widget.error.type == AppErrorType.syncUnavailable;
    final Color accentColor = isOfflineStyle
        ? colors.accentOrange
        : colors.error;
    final Color surfaceTint = isOfflineStyle
        ? colors.orangePillSurface
        : colors.errorSurface;

    final Widget content = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.x6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.x6,
              vertical: AppSpacing.x6 + AppSpacing.x2,
            ),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(AppRadius.card + 4),
              border: Border.all(color: colors.border),
              boxShadow: AppShadows.card,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: surfaceTint,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: accentColor.withValues(alpha: 0.22),
                      width: 2,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      _iconFor(widget.error.type),
                      size: 32,
                      color: accentColor,
                    ),
                  ),
                ),
                if (widget.showConnectionBadge &&
                    (widget.error.type == AppErrorType.noInternet ||
                        widget.error.type == AppErrorType.timeout ||
                        widget.error.type ==
                            AppErrorType.syncUnavailable)) ...<Widget>[
                  const SizedBox(height: AppSpacing.x4),
                  ConnectionStatusBadge(checking: _retrying),
                ],
                const SizedBox(height: AppSpacing.x4),
                Text(
                  widget.error.title,
                  key: const Key('app-error-screen-title'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                Text(
                  widget.error.message,
                  key: const Key('app-error-screen-message'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                    height: 1.45,
                  ),
                ),
                if (widget.onRetry != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.x6),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('app-error-screen-retry-btn'),
                      onPressed: _retrying ? null : _handleRetry,
                      icon: _retrying
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(
                        _retrying ? 'Checking…' : widget.retryLabel,
                      ),
                    ),
                  ),
                ],
                if (widget.secondaryLabel != null &&
                    widget.onSecondaryAction != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: _retrying ? null : widget.onSecondaryAction,
                      child: Text(widget.secondaryLabel!),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    if (reducedMotion) return content;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: AppMotion.page,
      curve: AppMotion.curve,
      builder: (BuildContext context, double value, Widget? child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 10),
            child: child,
          ),
        );
      },
      child: content,
    );
  }
}

/// Compact reusable inline error card for forms, sheets, and partial panels.
class ErrorMessageWidget extends StatefulWidget {
  const ErrorMessageWidget({
    required this.error,
    this.onRetry,
    this.retryLabel = 'Try Again',
    this.onDismiss,
    super.key,
  });

  final AppUserError error;
  final FutureOr<void> Function()? onRetry;
  final String retryLabel;
  final VoidCallback? onDismiss;

  @override
  State<ErrorMessageWidget> createState() => _ErrorMessageWidgetState();
}

class _ErrorMessageWidgetState extends State<ErrorMessageWidget> {
  bool _retrying = false;

  Future<void> _handleRetry() async {
    final FutureOr<void> Function()? action = widget.onRetry;
    if (action == null || _retrying) return;
    setState(() => _retrying = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => _retrying = false);
      }
    }
  }

  IconData _iconFor(AppErrorType type) => switch (type) {
    AppErrorType.noInternet => Icons.wifi_off_rounded,
    AppErrorType.serviceUnavailable => Icons.cloud_off_rounded,
    AppErrorType.authFailed => Icons.no_accounts_rounded,
    AppErrorType.sessionExpired => Icons.lock_clock_rounded,
    AppErrorType.syncUnavailable => Icons.sync_problem_rounded,
    AppErrorType.timeout => Icons.schedule_rounded,
    AppErrorType.invalidResponse => Icons.info_outline_rounded,
    AppErrorType.unexpected => Icons.error_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final bool softTone =
        widget.error.type == AppErrorType.noInternet ||
        widget.error.type == AppErrorType.timeout ||
        widget.error.type == AppErrorType.syncUnavailable;
    final Color bg = softTone ? colors.orangePillSurface : colors.errorSurface;
    final Color fg = softTone ? colors.orangePillText : colors.error;

    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.x3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.tile),
          border: Border.all(color: fg.withValues(alpha: 0.28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(_iconFor(widget.error.type), color: fg, size: 20),
                ),
                const SizedBox(width: AppSpacing.x2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        widget.error.title,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: fg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.error.message,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: fg,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onDismiss != null)
                  IconButton(
                    tooltip: 'Dismiss',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onDismiss,
                    icon: Icon(Icons.close_rounded, size: 18, color: fg),
                  ),
              ],
            ),
            if (widget.onRetry != null) ...<Widget>[
              const SizedBox(height: AppSpacing.x2),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _retrying ? null : _handleRetry,
                  style: TextButton.styleFrom(
                    foregroundColor: fg,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.x2,
                    ),
                    minimumSize: const Size(48, 36),
                  ),
                  icon: _retrying
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: fg,
                          ),
                        )
                      : const Icon(Icons.refresh_rounded, size: 16),
                  label: Text(
                    _retrying ? 'Retrying…' : widget.retryLabel,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
