import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({
    required this.message,
    this.onRetry,
    this.failure,
    this.onRecover,
    super.key,
  });

  final String message;
  final VoidCallback? onRetry;
  final AppFailure? failure;
  final VoidCallback? onRecover;

  @override
  Widget build(BuildContext context) {
    final bool hasRouter = GoRouter.maybeOf(context) != null;
    final VoidCallback? effectiveRecover =
        onRecover ??
        (hasRouter && failure != null
            ? () => context.push(
                '/reconnect?reason=${reconnectQueryForFailure(failure)}',
              )
            : null);

    return Semantics(
      liveRegion: true,
      container: true,
      label: 'Sync alert: $message',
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
          color: AppColors.orangePillSurface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(
            color: AppColors.accentOrange.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          children: <Widget>[
            const Icon(
              Icons.cloud_off_rounded,
              size: 20,
              color: AppColors.brandStart,
            ),
            const SizedBox(width: AppSpacing.x2),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: AppColors.brandStart,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (effectiveRecover != null)
              TextButton(
                onPressed: effectiveRecover,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.x2,
                  ),
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: const Text(
                  'Help',
                  style: TextStyle(
                    color: AppColors.brandStart,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            if (onRetry != null)
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.x2,
                  ),
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: const Text(
                  'Retry',
                  style: TextStyle(
                    color: AppColors.brandStart,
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
