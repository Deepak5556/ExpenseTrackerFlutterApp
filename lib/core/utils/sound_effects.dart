import 'package:flutter/services.dart';

/// Plays lightweight UI feedback sound assets via platform audio channel.
abstract final class SoundEffects {
  static const MethodChannel _channel = MethodChannel(
    'com.app.tracker.expense_journal_budget/sound',
  );

  static Future<void> playExpenseSuccess() async {
    try {
      await _channel.invokeMethod<bool>(
        'playAsset',
        const <String, String>{'asset': 'assets/sounds/expense_success.wav'},
      );
    } catch (_) {
      // Safe no-op in widget tests or platforms without the audio handler.
    }
  }
}
