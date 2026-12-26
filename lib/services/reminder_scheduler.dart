import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../repositories/notification_settings_repository.dart';
import '../repositories/reminder_message_repository.dart';
import 'notification_service.dart';

@immutable
class ScheduledReminderItem {
  const ScheduledReminderItem({
    required this.id,
    required this.slot,
    required this.scheduledDate,
    required this.title,
    required this.body,
    required this.dayIndex,
  });

  final int id;
  final ReminderSlot slot;
  final tz.TZDateTime scheduledDate;
  final String title;
  final String body;
  final int dayIndex;
}

/// Schedules upcoming daily meal-expense reminders across the full 30-day
/// non-repeating message cycle without relying on a background Dart timer.
class ReminderScheduler {
  const ReminderScheduler({
    required this._backend,
    this._messageRepository = const ReminderMessageRepository(),
  });

  final NotificationBackend _backend;
  final ReminderMessageRepository _messageRepository;

  static const int scheduleHorizonDays = 30;

  /// All deterministic notification IDs owned by this scheduler so existing
  /// schedules can always be cancelled cleanly before rescheduling.
  static Iterable<int> allManagedNotificationIds() sync* {
    for (final ReminderSlot slot in ReminderSlot.values) {
      for (int offset = 0; offset < scheduleHorizonDays; offset++) {
        yield slot.notificationIdForDayOffset(offset);
      }
    }
  }

  /// Pure planner producing the exact notifications to schedule for [prefs].
  List<ScheduledReminderItem> buildSchedulePlan({
    required NotificationPreferences prefs,
    required DateTime nowLocal,
    required tz.Location location,
  }) {
    final List<ReminderSlot> slots = prefs.activeSlots;
    if (slots.isEmpty) return const <ScheduledReminderItem>[];

    final tz.TZDateTime nowInLocation = tz.TZDateTime.from(nowLocal, location);
    final DateTime cycleStart =
        prefs.cycleStartDate ??
        DateTime(nowInLocation.year, nowInLocation.month, nowInLocation.day);

    final List<ScheduledReminderItem> items = <ScheduledReminderItem>[];
    for (final ReminderSlot slot in slots) {
      final TimeOfDay time = prefs.timeForSlot(slot);
      final tz.TZDateTime todayCandidate = tz.TZDateTime(
        location,
        nowInLocation.year,
        nowInLocation.month,
        nowInLocation.day,
        time.hour,
        time.minute,
      );
      final int startDayOffset = todayCandidate.isAfter(nowInLocation) ? 0 : 1;

      for (int index = 0; index < scheduleHorizonDays; index++) {
        final tz.TZDateTime scheduledAt = tz.TZDateTime(
          location,
          nowInLocation.year,
          nowInLocation.month,
          nowInLocation.day + startDayOffset + index,
          time.hour,
          time.minute,
        );
        final int dayIndex = _messageRepository.dayIndexForDate(
          cycleStartDate: cycleStart,
          targetDate: scheduledAt,
        );
        final String message = _messageRepository.messagesForSlot(
          slot,
        )[dayIndex];
        items.add(
          ScheduledReminderItem(
            id: slot.notificationIdForDayOffset(index),
            slot: slot,
            scheduledDate: scheduledAt,
            title: slot.title,
            body: message,
            dayIndex: dayIndex,
          ),
        );
      }
    }
    return items;
  }

  Future<void> cancelAllReminders() async {
    await _backend.initialize();
    final List<int> pendingIds = await _backend.getPendingNotificationIds();
    final Set<int> managedIds = allManagedNotificationIds().toSet();
    final Set<int> idsToCancel = <int>{
      ...managedIds,
      ...pendingIds.where(managedIds.contains),
    };
    for (final int id in idsToCancel) {
      await _backend.cancelNotification(id);
    }
  }

  /// Cancels any previous reminder schedules and schedules all active slots
  /// for the next 30 days if and only if notification permission is granted and
  /// [prefs.masterEnabled] is true.
  Future<int> reschedule({
    required NotificationPreferences prefs,
    required DateTime nowLocal,
    bool? permissionGrantedOverride,
    tz.Location? locationOverride,
  }) async {
    await _backend.initialize();
    await cancelAllReminders();

    final bool hasPermission =
        permissionGrantedOverride ?? await _backend.isPermissionGranted();
    if (!hasPermission || !prefs.masterEnabled || prefs.activeSlots.isEmpty) {
      return 0;
    }

    final tz.Location location = locationOverride ?? tz.local;
    final List<ScheduledReminderItem> plan = buildSchedulePlan(
      prefs: prefs,
      nowLocal: nowLocal,
      location: location,
    );

    final AppNotificationSound sound = prefs.soundForType(
      NotificationAudioType.expenseReminders,
    );
    await _backend.syncSoundChannels(sound);

    for (final ScheduledReminderItem item in plan) {
      final String structuredPayload = jsonEncode(<String, Object?>{
        'notification_id':
            'reminder-${item.slot.name}-${item.scheduledDate.year}-${item.scheduledDate.month.toString().padLeft(2, '0')}-${item.scheduledDate.day.toString().padLeft(2, '0')}',
        'notification_type': 'expense_reminder',
        'destination': '/add?type=expense',
        'created_at': nowLocal.toUtc().toIso8601String(),
        'slot': item.slot.name,
        'day_index': item.dayIndex,
      });
      await _backend.scheduleNotification(
        id: item.id,
        slot: item.slot,
        scheduledDate: item.scheduledDate,
        title: item.title,
        body: item.body,
        payload: structuredPayload,
        sound: sound,
      );
    }
    return plan.length;
  }
}
