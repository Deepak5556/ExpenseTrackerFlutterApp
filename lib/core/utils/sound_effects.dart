import 'package:flutter/services.dart';

/// Plays lightweight UI and notification sound assets + haptic feedback via
/// platform channels, respecting device volume, silent mode, and haptic toggles.
abstract final class SoundEffects {
  static const MethodChannel _channel = MethodChannel(
    'com.app.tracker.expense_journal_budget/sound',
  );

  /// Optional test spy hook invoked when [playAsset] or [playDeleteFeedback] runs.
  static Future<void> Function(String assetPath, String category)?
  debugOnPlayAsset;
  static Future<void> Function()? debugOnDeleteVibration;

  static Future<void> playAsset(
    String assetPath, {
    String category = 'ui',
  }) async {
    final hook = debugOnPlayAsset;
    if (hook != null) {
      await hook(assetPath, category);
      return;
    }
    try {
      await _channel.invokeMethod<bool>('playAsset', <String, String>{
        'asset': assetPath,
        'category': category,
      });
    } catch (_) {
      // Safe no-op in widget tests or hosts without platform audio handler.
    }
  }

  static Future<void> playExpenseSuccess() =>
      playAsset('assets/sounds/expense_success.wav');

  static Future<void> playNotificationSoundPreview(String assetPath) =>
      playAsset(assetPath, category: 'notification');

  static Future<void> playDeleteFeedback({
    required bool soundEnabled,
    required bool vibrationEnabled,
  }) async {
    if (vibrationEnabled) {
      final vibHook = debugOnDeleteVibration;
      if (vibHook != null) {
        await vibHook();
      } else {
        try {
          await HapticFeedback.mediumImpact();
          await _channel.invokeMethod<bool>('triggerHaptic');
        } catch (_) {}
      }
    }
    if (soundEnabled) {
      await playAsset('assets/sounds/delete_feedback.wav');
    }
  }
}
