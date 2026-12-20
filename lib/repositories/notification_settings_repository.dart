import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reminder_message_repository.dart';

enum NotificationPermissionState { unknown, granted, denied, permanentlyDenied }

@immutable
class NotificationPreferences {
  const NotificationPreferences({
    this.masterEnabled = false,
    this.morningEnabled = true,
    this.afternoonEnabled = true,
    this.nightEnabled = true,
    this.morningHour = 8,
    this.morningMinute = 30,
    this.afternoonHour = 13,
    this.afternoonMinute = 0,
    this.nightHour = 20,
    this.nightMinute = 30,
    this.permissionPrompted = false,
    this.permanentlyDenied = false,
    this.cycleStartDate,
    this.lastScheduledTimezone,
    this.budgetAlerts = true,
  });

  final bool masterEnabled;
  final bool morningEnabled;
  final bool afternoonEnabled;
  final bool nightEnabled;
  final int morningHour;
  final int morningMinute;
  final int afternoonHour;
  final int afternoonMinute;
  final int nightHour;
  final int nightMinute;
  final bool permissionPrompted;
  final bool permanentlyDenied;
  final DateTime? cycleStartDate;
  final String? lastScheduledTimezone;
  final bool budgetAlerts;

  TimeOfDay get morningTime =>
      TimeOfDay(hour: morningHour, minute: morningMinute);
  TimeOfDay get afternoonTime =>
      TimeOfDay(hour: afternoonHour, minute: afternoonMinute);
  TimeOfDay get nightTime => TimeOfDay(hour: nightHour, minute: nightMinute);

  bool isSlotEnabled(ReminderSlot slot) => switch (slot) {
    ReminderSlot.morning => morningEnabled,
    ReminderSlot.afternoon => afternoonEnabled,
    ReminderSlot.night => nightEnabled,
  };

  TimeOfDay timeForSlot(ReminderSlot slot) => switch (slot) {
    ReminderSlot.morning => morningTime,
    ReminderSlot.afternoon => afternoonTime,
    ReminderSlot.night => nightTime,
  };

  List<ReminderSlot> get activeSlots {
    if (!masterEnabled) return const <ReminderSlot>[];
    return <ReminderSlot>[
      if (morningEnabled) ReminderSlot.morning,
      if (afternoonEnabled) ReminderSlot.afternoon,
      if (nightEnabled) ReminderSlot.night,
    ];
  }

  NotificationPreferences copyWith({
    bool? masterEnabled,
    bool? morningEnabled,
    bool? afternoonEnabled,
    bool? nightEnabled,
    int? morningHour,
    int? morningMinute,
    int? afternoonHour,
    int? afternoonMinute,
    int? nightHour,
    int? nightMinute,
    bool? permissionPrompted,
    bool? permanentlyDenied,
    DateTime? cycleStartDate,
    String? lastScheduledTimezone,
    bool? budgetAlerts,
  }) {
    return NotificationPreferences(
      masterEnabled: masterEnabled ?? this.masterEnabled,
      morningEnabled: morningEnabled ?? this.morningEnabled,
      afternoonEnabled: afternoonEnabled ?? this.afternoonEnabled,
      nightEnabled: nightEnabled ?? this.nightEnabled,
      morningHour: morningHour ?? this.morningHour,
      morningMinute: morningMinute ?? this.morningMinute,
      afternoonHour: afternoonHour ?? this.afternoonHour,
      afternoonMinute: afternoonMinute ?? this.afternoonMinute,
      nightHour: nightHour ?? this.nightHour,
      nightMinute: nightMinute ?? this.nightMinute,
      permissionPrompted: permissionPrompted ?? this.permissionPrompted,
      permanentlyDenied: permanentlyDenied ?? this.permanentlyDenied,
      cycleStartDate: cycleStartDate ?? this.cycleStartDate,
      lastScheduledTimezone:
          lastScheduledTimezone ?? this.lastScheduledTimezone,
      budgetAlerts: budgetAlerts ?? this.budgetAlerts,
    );
  }
}

class NotificationSettingsRepository {
  NotificationSettingsRepository({this._prefs});

  SharedPreferences? _prefs;

  static const String keyMasterEnabled = 'notifications_master_enabled';
  static const String keyMorningEnabled = 'notifications_morning_enabled';
  static const String keyAfternoonEnabled = 'notifications_afternoon_enabled';
  static const String keyNightEnabled = 'notifications_night_enabled';
  static const String keyMorningMinutes = 'notifications_morning_minutes';
  static const String keyAfternoonMinutes = 'notifications_afternoon_minutes';
  static const String keyNightMinutes = 'notifications_night_minutes';
  static const String keyPermissionPrompted =
      'notifications_permission_prompted';
  static const String keyPermanentlyDenied =
      'notifications_permission_permanently_denied';
  static const String keyCycleStartDate = 'notifications_cycle_start_date';
  static const String keyLastTimezone = 'notifications_last_scheduled_timezone';
  static const String keyBudgetProgress = 'notifications_budget_progress';
  static const String _legacyWeeklySummaryKey = 'notifications_weekly_summary';

  Future<SharedPreferences> _getPrefs() async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<NotificationPreferences> load({required DateTime fallbackNow}) async {
    final SharedPreferences prefs = await _getPrefs();
    if (prefs.containsKey(_legacyWeeklySummaryKey)) {
      await prefs.remove(_legacyWeeklySummaryKey);
    }
    final int morningMins = prefs.getInt(keyMorningMinutes) ?? (8 * 60 + 30);
    final int afternoonMins =
        prefs.getInt(keyAfternoonMinutes) ?? (13 * 60 + 0);
    final int nightMins = prefs.getInt(keyNightMinutes) ?? (20 * 60 + 30);

    final DateTime cycleStart = _readOrInitializeCycleStart(prefs, fallbackNow);

    return NotificationPreferences(
      masterEnabled: prefs.getBool(keyMasterEnabled) ?? false,
      morningEnabled: prefs.getBool(keyMorningEnabled) ?? true,
      afternoonEnabled: prefs.getBool(keyAfternoonEnabled) ?? true,
      nightEnabled: prefs.getBool(keyNightEnabled) ?? true,
      morningHour: (morningMins ~/ 60).clamp(0, 23),
      morningMinute: (morningMins % 60).clamp(0, 59),
      afternoonHour: (afternoonMins ~/ 60).clamp(0, 23),
      afternoonMinute: (afternoonMins % 60).clamp(0, 59),
      nightHour: (nightMins ~/ 60).clamp(0, 23),
      nightMinute: (nightMins % 60).clamp(0, 59),
      permissionPrompted: prefs.getBool(keyPermissionPrompted) ?? false,
      permanentlyDenied: prefs.getBool(keyPermanentlyDenied) ?? false,
      cycleStartDate: cycleStart,
      lastScheduledTimezone: prefs.getString(keyLastTimezone),
      budgetAlerts: prefs.getBool(keyBudgetProgress) ?? true,
    );
  }

  /// Ensures `cycle_start_date` is initialized once and never reset on toggle,
  /// time updates, or app restarts.
  Future<DateTime> ensureCycleStartDate(DateTime localNow) async {
    final SharedPreferences prefs = await _getPrefs();
    final DateTime dateOnly = _readOrInitializeCycleStart(prefs, localNow);
    final String formatted = _formatDateOnly(dateOnly);
    if (prefs.getString(keyCycleStartDate) != formatted) {
      await prefs.setString(keyCycleStartDate, formatted);
    }
    return dateOnly;
  }

  DateTime _readOrInitializeCycleStart(
    SharedPreferences prefs,
    DateTime fallbackNow,
  ) {
    final String? raw = prefs.getString(keyCycleStartDate);
    if (raw != null && raw.trim().isNotEmpty) {
      final DateTime? parsed = _parseDateOnly(raw.trim());
      if (parsed != null) return parsed;
    }
    return DateTime(fallbackNow.year, fallbackNow.month, fallbackNow.day);
  }

  Future<void> save(
    NotificationPreferences value, {
    required DateTime now,
  }) async {
    final SharedPreferences prefs = await _getPrefs();
    final DateTime cycleStart =
        value.cycleStartDate ?? _readOrInitializeCycleStart(prefs, now);

    // Preserve existing cycle_start_date if already set so disabling/enabling or
    // editing times never restarts the 30-day message rotation.
    if (!prefs.containsKey(keyCycleStartDate) ||
        _parseDateOnly(prefs.getString(keyCycleStartDate) ?? '') == null) {
      await prefs.setString(keyCycleStartDate, _formatDateOnly(cycleStart));
    }

    await prefs.setBool(keyMasterEnabled, value.masterEnabled);
    await prefs.setBool(keyMorningEnabled, value.morningEnabled);
    await prefs.setBool(keyAfternoonEnabled, value.afternoonEnabled);
    await prefs.setBool(keyNightEnabled, value.nightEnabled);
    await prefs.setInt(
      keyMorningMinutes,
      value.morningHour * 60 + value.morningMinute,
    );
    await prefs.setInt(
      keyAfternoonMinutes,
      value.afternoonHour * 60 + value.afternoonMinute,
    );
    await prefs.setInt(
      keyNightMinutes,
      value.nightHour * 60 + value.nightMinute,
    );
    await prefs.setBool(keyPermissionPrompted, value.permissionPrompted);
    await prefs.setBool(keyPermanentlyDenied, value.permanentlyDenied);
    await prefs.setBool(keyBudgetProgress, value.budgetAlerts);
    if (prefs.containsKey(_legacyWeeklySummaryKey)) {
      await prefs.remove(_legacyWeeklySummaryKey);
    }
    if (value.lastScheduledTimezone != null &&
        value.lastScheduledTimezone!.isNotEmpty) {
      await prefs.setString(keyLastTimezone, value.lastScheduledTimezone!);
    }
  }

  Future<void> saveLastScheduledTimezone(String timezoneName) async {
    final SharedPreferences prefs = await _getPrefs();
    await prefs.setString(keyLastTimezone, timezoneName);
  }

  static String _formatDateOnly(DateTime date) {
    final String m = date.month.toString().padLeft(2, '0');
    final String d = date.day.toString().padLeft(2, '0');
    return '${date.year}-$m-$d';
  }

  static DateTime? _parseDateOnly(String raw) {
    final List<String> parts = raw.split('-');
    if (parts.length != 3) return null;
    final int? y = int.tryParse(parts[0]);
    final int? m = int.tryParse(parts[1]);
    final int? d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }
}
