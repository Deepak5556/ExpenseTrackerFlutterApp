import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../errors/app_error_handler.dart';
import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';
import 'sound_effects.dart';

/// Centralized UI feedback helpers for consistent SnackBars and confirmation dialogs.
class AppFeedback {
  AppFeedback._();

  static String? _lastErrorMessage;
  static DateTime? _lastErrorShownAt;

  static void showSuccess(BuildContext context, String message) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: <Widget>[
            const Icon(
              Icons.check_circle_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: AppSpacing.x3),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: context.appColors.income,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.tile),
        ),
        margin: const EdgeInsets.all(AppSpacing.x4),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  static void showQueuedOffline(BuildContext context, String message) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: <Widget>[
            const Icon(
              Icons.cloud_queue_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: AppSpacing.x3),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: context.appColors.amberPillText,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.tile),
        ),
        margin: const EdgeInsets.all(AppSpacing.x4),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  static void showError(
    BuildContext context,
    String message, {
    VoidCallback? onRetry,
    String retryLabel = 'Try Again',
  }) {
    final String friendly = AppErrorHandler.looksTechnical(message)
        ? AppErrorHandler.from(message).shortMessage
        : message.trim();
    final DateTime now = DateTime.now();
    if (_lastErrorMessage == friendly &&
        _lastErrorShownAt != null &&
        now.difference(_lastErrorShownAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastErrorMessage = friendly;
    _lastErrorShownAt = now;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: <Widget>[
            const Icon(
              Icons.error_outline_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: AppSpacing.x3),
            Expanded(
              child: Text(
                friendly,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
        action: onRetry != null
            ? SnackBarAction(
                label: retryLabel,
                textColor: Colors.white,
                onPressed: onRetry,
              )
            : null,
        backgroundColor: context.appColors.error,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.tile),
        ),
        margin: const EdgeInsets.all(AppSpacing.x4),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// Displays a sanitized, user-friendly SnackBar derived from any thrown
  /// exception via [AppErrorHandler], keeping technical errors in debug logs.
  static void showUserError(
    BuildContext context,
    Object error, {
    String? stage,
    bool isSyncContext = false,
    String? fallbackMessage,
    VoidCallback? onRetry,
    String retryLabel = 'Try Again',
  }) {
    final AppUserError mapped = AppErrorHandler.from(
      error,
      stage: stage,
      fallbackMessage: fallbackMessage,
      isSyncContext: isSyncContext,
    );
    showError(
      context,
      mapped.message,
      onRetry: onRetry,
      retryLabel: retryLabel,
    );
  }

  static void showInfo(BuildContext context, String message) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: <Widget>[
            const Icon(
              Icons.info_outline_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: AppSpacing.x3),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: context.appColors.textPrimary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.tile),
        ),
        margin: const EdgeInsets.all(AppSpacing.x4),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  static Future<bool> showConfirmationDialog(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool isDestructive = false,
  }) async {
    final bool? result = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            style: isDestructive
                ? FilledButton.styleFrom(
                    backgroundColor: context.appColors.error,
                    foregroundColor: Colors.white,
                  )
                : null,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Displays confirmation snackbar and plays configured sound + haptic
  /// feedback strictly AFTER a deletion succeeds in storage/Sheets.
  static void showDeleteSuccess(
    BuildContext context,
    String message, {
    required bool soundEnabled,
    required bool vibrationEnabled,
  }) {
    unawaited(
      SoundEffects.playDeleteFeedback(
        soundEnabled: soundEnabled,
        vibrationEnabled: vibrationEnabled,
      ),
    );
    showSuccess(context, message);
  }
}
