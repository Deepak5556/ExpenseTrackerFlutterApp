import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../errors/app_error_handler.dart';
import '../errors/app_failure.dart';
import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';

String reconnectQueryForFailure(AppFailure? failure) => switch (failure?.kind) {
  AppFailureKind.network || AppFailureKind.timeout => 'offline',
  AppFailureKind.auth => 'session',
  AppFailureKind.permission => 'revoked',
  AppFailureKind.missing => 'missing',
  AppFailureKind.quota || AppFailureKind.rateLimit => 'quota',
  AppFailureKind.invalid => 'schema',
  _ => 'offline',
};

/// Non-intrusive banner indicating temporary network or Google Sheets connectivity issues.
class OfflineBanner extends StatefulWidget {
  const OfflineBanner({
    required this.message,
    this.onRetry,
    this.failure,
    this.onRecover,
    super.key,
  });

  final String message;
  final FutureOr<void> Function()? onRetry;
  final AppFailure? failure;
  final VoidCallback? onRecover;

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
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

  @override
  Widget build(BuildContext context) {
    final bool hasRouter = GoRouter.maybeOf(context) != null;
    final VoidCallback? effectiveRecover =
        widget.onRecover ??
        (hasRouter && widget.failure != null
            ? () => context.push(
                '/reconnect?reason=${reconnectQueryForFailure(widget.failure)}',
              )
            : null);

    final String safeMessage = !AppErrorHandler.looksTechnical(widget.message)
        ? widget.message
        : (widget.failure != null
              ? AppErrorHandler.fromFailure(
                  widget.failure!,
                  isSyncContext: true,
                ).shortMessage
              : AppErrorHandler.from(
                  widget.message,
                  isSyncContext: true,
                ).shortMessage);

    final AppThemeExtension colors = context.appColors;
    return Semantics(
      liveRegion: true,
      container: true,
      label: 'Sync alert: $safeMessage',
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(
          horizontal: AppSpacing.x4,
          vertical: AppSpacing.x2,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.x3,
          vertical: AppSpacing.x2,
        ),
        decoration: BoxDecoration(
          color: colors.orangePillSurface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(
            color: colors.accentOrange.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.cloud_off_rounded,
              size: 20,
              color: colors.orangePillText,
            ),
            const SizedBox(width: AppSpacing.x2),
            Expanded(
              child: Text(
                safeMessage,
                style: TextStyle(
                  color: colors.orangePillText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (effectiveRecover != null)
              TextButton(
                onPressed: _retrying ? null : effectiveRecover,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.x2,
                  ),
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: Text(
                  'Help',
                  style: TextStyle(
                    color: colors.orangePillText,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            if (widget.onRetry != null)
              TextButton(
                onPressed: _retrying ? null : _handleRetry,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.x2,
                  ),
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: _retrying
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            colors.orangePillText,
                          ),
                        ),
                      )
                    : Text(
                        'Retry',
                        style: TextStyle(
                          color: colors.orangePillText,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
          ],
        ),
      ),
    );
  }
}
