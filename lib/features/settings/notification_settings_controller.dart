import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/storage/cache_config.dart';
import '../../repositories/notification_settings_repository.dart';
import '../../repositories/reminder_message_repository.dart';
import '../../services/notification_service.dart';
import '../../services/reminder_scheduler.dart';

/// Optional synchronous [SharedPreferences] override provided at startup.
final Provider<SharedPreferences?> notificationSharedPreferencesProvider =
    Provider<SharedPreferences?>((Ref ref) => null);

final Provider<NotificationBackend> notificationBackendProvider =
    Provider<NotificationBackend>((Ref ref) => NotificationService());

final Provider<NotificationSettingsRepository>
notificationSettingsRepositoryProvider =
    Provider<NotificationSettingsRepository>(
      (Ref ref) => NotificationSettingsRepository(
        prefs: ref.watch(notificationSharedPreferencesProvider),
      ),
    );

final Provider<ReminderMessageRepository> reminderMessageRepositoryProvider =
    Provider<ReminderMessageRepository>(
      (Ref ref) => const ReminderMessageRepository(),
    );

final Provider<ReminderScheduler> reminderSchedulerProvider =
    Provider<ReminderScheduler>(
      (Ref ref) => ReminderScheduler(
        backend: ref.watch(notificationBackendProvider),
        messageRepository: ref.watch(reminderMessageRepositoryProvider),
      ),
    );

@immutable
class NotificationSettingsState {
  const NotificationSettingsState({
    this.loaded = false,
    this.saving = false,
    this.preferences = const NotificationPreferences(),
    this.permissionState = NotificationPermissionState.unknown,
    this.scheduledCount = 0,
    this.error,
  });

  final bool loaded;
  final bool saving;
  final NotificationPreferences preferences;
  final NotificationPermissionState permissionState;
  final int scheduledCount;
  final String? error;

  bool get permissionGranted =>
      permissionState == NotificationPermissionState.granted;

  bool get shouldPromptFirstTime =>
      loaded && !preferences.permissionPrompted && !permissionGranted;

  NotificationSettingsState copyWith({
    bool? loaded,
    bool? saving,
    NotificationPreferences? preferences,
    NotificationPermissionState? permissionState,
    int? scheduledCount,
    String? error,
    bool clearError = false,
  }) => NotificationSettingsState(
    loaded: loaded ?? this.loaded,
    saving: saving ?? this.saving,
    preferences: preferences ?? this.preferences,
    permissionState: permissionState ?? this.permissionState,
    scheduledCount: scheduledCount ?? this.scheduledCount,
    error: clearError ? null : (error ?? this.error),
  );
}

final NotifierProvider<
  NotificationSettingsController,
  NotificationSettingsState
>
notificationSettingsControllerProvider =
    NotifierProvider<NotificationSettingsController, NotificationSettingsState>(
      NotificationSettingsController.new,
    );

class NotificationSettingsController
    extends Notifier<NotificationSettingsState> {
  late final NotificationSettingsRepository _repository;
  late final NotificationBackend _backend;
  late final ReminderScheduler _scheduler;
  bool _initialized = false;
  Future<void>? _initFuture;

  @override
  NotificationSettingsState build() {
    _repository = ref.watch(notificationSettingsRepositoryProvider);
    _backend = ref.watch(notificationBackendProvider);
    _scheduler = ref.watch(reminderSchedulerProvider);
    unawaited(initialize());
    return const NotificationSettingsState();
  }

  DateTime _now() => ref.read(clockProvider)();

  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _performInitialize().whenComplete(() {
      _initFuture = null;
    });
  }

  Future<void> _performInitialize() async {
    try {
      await _backend.initialize();
      final DateTime now = _now();
      NotificationPreferences prefs = await _repository.load(fallbackNow: now);
      await _repository.ensureCycleStartDate(now);

      final bool granted = await _backend.isPermissionGranted();
      final NotificationPermissionState permissionState = _resolvePermission(
        granted: granted,
        prefs: prefs,
      );

      final String tzName = _backend.currentTimezoneName;
      int scheduledCount = 0;

      if (granted && prefs.masterEnabled) {
        if (prefs.permanentlyDenied) {
          prefs = prefs.copyWith(permanentlyDenied: false);
        }
        prefs = prefs.copyWith(lastScheduledTimezone: tzName);
        await _repository.save(prefs, now: now);
        scheduledCount = await _scheduler.reschedule(
          prefs: prefs,
          nowLocal: now,
          permissionGrantedOverride: true,
        );
      } else {
        await _scheduler.cancelAllReminders();
        await _repository.save(prefs, now: now);
      }

      _initialized = true;
      state = state.copyWith(
        loaded: true,
        preferences: prefs,
        permissionState: permissionState,
        scheduledCount: scheduledCount,
        clearError: true,
      );
    } catch (_) {
      _initialized = true;
      state = state.copyWith(
        loaded: true,
        error: 'Could not initialize notification settings.',
      );
    }
  }

  NotificationPermissionState _resolvePermission({
    required bool granted,
    required NotificationPreferences prefs,
  }) {
    if (granted) return NotificationPermissionState.granted;
    if (prefs.permanentlyDenied) {
      return NotificationPermissionState.permanentlyDenied;
    }
    if (prefs.permissionPrompted) return NotificationPermissionState.denied;
    return NotificationPermissionState.unknown;
  }

  /// Handles the first-time explanation dialog when the user taps "Not Now".
  Future<void> dismissFirstTimePrompt() async {
    final DateTime now = _now();
    final NotificationPreferences updated = state.preferences.copyWith(
      permissionPrompted: true,
      masterEnabled: false,
    );
    await _applyAndReschedule(
      updated,
      now: now,
      permissionStateOverride: state.permissionGranted
          ? NotificationPermissionState.granted
          : NotificationPermissionState.denied,
    );
  }

  /// Requests native OS notification permission (first-time dialog or Settings).
  Future<bool> requestNotificationPermission({
    bool enableMasterOnGrant = true,
  }) async {
    state = state.copyWith(saving: true, clearError: true);
    try {
      final DateTime now = _now();
      final bool wasAlreadyDenied =
          state.preferences.permissionPrompted && !state.permissionGranted;
      final bool granted = await _backend.requestPermission();
      final String tzName = await _backend.refreshLocalTimezone();

      if (granted) {
        final NotificationPreferences updated = state.preferences.copyWith(
          permissionPrompted: true,
          permanentlyDenied: false,
          masterEnabled: enableMasterOnGrant
              ? true
              : state.preferences.masterEnabled,
          lastScheduledTimezone: tzName,
        );
        await _applyAndReschedule(
          updated,
          now: now,
          permissionStateOverride: NotificationPermissionState.granted,
        );
        return true;
      }

      // On Android 13+, once the user previously denied and the OS no longer
      // shows a runtime prompt (returning false immediately), guide them to
      // Android notification settings.
      final bool permanentlyDenied =
          state.preferences.permanentlyDenied || wasAlreadyDenied;
      final NotificationPreferences deniedPrefs = state.preferences.copyWith(
        permissionPrompted: true,
        permanentlyDenied: permanentlyDenied,
        masterEnabled: false,
      );
      await _applyAndReschedule(
        deniedPrefs,
        now: now,
        permissionStateOverride: permanentlyDenied
            ? NotificationPermissionState.permanentlyDenied
            : NotificationPermissionState.denied,
      );
      return false;
    } catch (_) {
      state = state.copyWith(
        saving: false,
        error: 'Unable to request notification permission.',
      );
      return false;
    }
  }

  Future<void> setMasterEnabled(bool enabled) async {
    if (enabled && !state.permissionGranted) {
      await requestNotificationPermission(enableMasterOnGrant: true);
      return;
    }
    await _applyAndReschedule(
      state.preferences.copyWith(
        masterEnabled: enabled,
        permissionPrompted: true,
      ),
      now: _now(),
    );
  }

  Future<void> setSlotEnabled(ReminderSlot slot, bool enabled) async {
    final NotificationPreferences current = state.preferences;
    final NotificationPreferences updated = switch (slot) {
      ReminderSlot.morning => current.copyWith(morningEnabled: enabled),
      ReminderSlot.afternoon => current.copyWith(afternoonEnabled: enabled),
      ReminderSlot.night => current.copyWith(nightEnabled: enabled),
    };
    await _applyAndReschedule(updated, now: _now());
  }

  Future<void> setSlotTime(ReminderSlot slot, TimeOfDay time) async {
    final NotificationPreferences current = state.preferences;
    final NotificationPreferences updated = switch (slot) {
      ReminderSlot.morning => current.copyWith(
        morningHour: time.hour,
        morningMinute: time.minute,
      ),
      ReminderSlot.afternoon => current.copyWith(
        afternoonHour: time.hour,
        afternoonMinute: time.minute,
      ),
      ReminderSlot.night => current.copyWith(
        nightHour: time.hour,
        nightMinute: time.minute,
      ),
    };
    await _applyAndReschedule(updated, now: _now());
  }

  Future<void> setBudgetAlerts(bool enabled) async {
    await _applyAndReschedule(
      state.preferences.copyWith(budgetAlerts: enabled),
      now: _now(),
    );
  }

  Future<void> setNotificationSound(AppNotificationSound sound) async {
    await _applyAndReschedule(
      state.preferences.copyWith(
        selectedSound: sound,
        clearPerTypeSounds: true,
      ),
      now: _now(),
    );
  }

  Future<void> setSoundForType(
    NotificationAudioType type,
    AppNotificationSound sound,
  ) async {
    final NotificationPreferences current = state.preferences;
    final NotificationPreferences updated = switch (type) {
      NotificationAudioType.expenseReminders => current.copyWith(
        expenseReminderSound: sound,
      ),
      NotificationAudioType.incomeReminders => current.copyWith(
        incomeReminderSound: sound,
      ),
      NotificationAudioType.repaymentReminders => current.copyWith(
        repaymentReminderSound: sound,
      ),
      NotificationAudioType.generalNotifications => current.copyWith(
        generalNotificationSound: sound,
      ),
    };
    await _applyAndReschedule(updated, now: _now());
  }

  Future<void> openSystemNotificationSettings() async {
    await _backend.openAppNotificationSettings();
  }

  /// Checks whether permission or timezone changed while the app was in the
  /// background and cleanly updates schedules without resetting the 30-day cycle.
  Future<void> refreshOnAppResume() async {
    if (!state.loaded) {
      await initialize();
      return;
    }
    try {
      final DateTime now = _now();
      final String tzName = await _backend.refreshLocalTimezone();
      final bool granted = await _backend.isPermissionGranted();
      final bool tzChanged =
          state.preferences.lastScheduledTimezone != null &&
          state.preferences.lastScheduledTimezone != tzName;

      if (!granted) {
        await _scheduler.cancelAllReminders();
        final NotificationPermissionState nextPerm =
            state.preferences.permanentlyDenied
            ? NotificationPermissionState.permanentlyDenied
            : (state.preferences.permissionPrompted
                  ? NotificationPermissionState.denied
                  : NotificationPermissionState.unknown);
        state = state.copyWith(permissionState: nextPerm, scheduledCount: 0);
        return;
      }

      NotificationPreferences prefs = state.preferences;
      final bool permissionNewlyGranted =
          state.permissionState != NotificationPermissionState.granted;
      if (prefs.permanentlyDenied) {
        prefs = prefs.copyWith(permanentlyDenied: false);
      }

      if (prefs.masterEnabled &&
          (tzChanged || permissionNewlyGranted || state.scheduledCount == 0)) {
        prefs = prefs.copyWith(lastScheduledTimezone: tzName);
        await _repository.save(prefs, now: now);
        final int count = await _scheduler.reschedule(
          prefs: prefs,
          nowLocal: now,
          permissionGrantedOverride: true,
        );
        state = state.copyWith(
          preferences: prefs,
          permissionState: NotificationPermissionState.granted,
          scheduledCount: count,
        );
      } else {
        await _repository.save(prefs, now: now);
        state = state.copyWith(
          preferences: prefs,
          permissionState: NotificationPermissionState.granted,
        );
      }
    } catch (_) {
      // Preserve existing preferences if background check fails.
    }
  }

  Future<void> _applyAndReschedule(
    NotificationPreferences updated, {
    required DateTime now,
    NotificationPermissionState? permissionStateOverride,
  }) async {
    state = state.copyWith(saving: true, clearError: true);
    try {
      final String tzName = await _backend.refreshLocalTimezone();
      final bool granted = permissionStateOverride != null
          ? permissionStateOverride == NotificationPermissionState.granted
          : await _backend.isPermissionGranted();

      final NotificationPermissionState nextPermission =
          permissionStateOverride ??
          _resolvePermission(granted: granted, prefs: updated);

      final NotificationPreferences nextPrefs = updated.copyWith(
        lastScheduledTimezone: tzName,
      );

      await _repository.save(nextPrefs, now: now);
      final int scheduledCount = await _scheduler.reschedule(
        prefs: nextPrefs,
        nowLocal: now,
        permissionGrantedOverride: granted,
      );

      state = state.copyWith(
        loaded: true,
        saving: false,
        preferences: nextPrefs,
        permissionState: nextPermission,
        scheduledCount: scheduledCount,
        clearError: true,
      );
    } catch (_) {
      state = state.copyWith(
        saving: false,
        error: 'Could not save notification preferences.',
      );
    }
  }
}
