import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../repositories/notification_settings_repository.dart';
import '../repositories/reminder_message_repository.dart';
import 'notification_navigation_service.dart';

/// Abstraction over platform local notifications so [ReminderScheduler] and
/// [NotificationSettingsController] can be tested deterministically.
abstract interface class NotificationBackend {
  Future<void> initialize();
  Future<String> refreshLocalTimezone();
  String get currentTimezoneName;
  Future<bool> isPermissionGranted();
  Future<bool> requestPermission();
  Future<bool> openAppNotificationSettings();
  Future<List<int>> getPendingNotificationIds();
  Future<void> cancelNotification(int id);
  Future<void> syncSoundChannels(AppNotificationSound activeSound) async {}
  Future<void> scheduleNotification({
    required int id,
    required ReminderSlot slot,
    required tz.TZDateTime scheduledDate,
    required String title,
    required String body,
    String? payload,
    AppNotificationSound sound = AppNotificationSound.defaultSound,
  });
}

class NotificationService implements NotificationBackend {
  NotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    this._timezoneResolver,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  final Future<String> Function()? _timezoneResolver;

  static const String appNotificationName = 'Kanakupillai';

  bool _initialized = false;
  bool _tzInitialized = false;
  bool _launchDetailsChecked = false;
  Future<void>? _initFuture;
  String _currentTimezoneName = 'UTC';
  final StreamController<NotificationTapSignal> _tapController =
      StreamController<NotificationTapSignal>.broadcast();

  Stream<NotificationTapSignal> get tapEvents => _tapController.stream;

  @override
  String get currentTimezoneName => _currentTimezoneName;

  @override
  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _performInitialize().whenComplete(() {
      _initFuture = null;
    });
  }

  Future<void> _performInitialize() async {
    _ensureTimezonesInitialized();
    await refreshLocalTimezone();
    if (_initialized) return;

    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('ic_stat_expense');
    const DarwinInitializationSettings darwinSettings =
        DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        );
    const LinuxInitializationSettings linuxSettings =
        LinuxInitializationSettings(defaultActionName: 'Open notification');
    const WindowsInitializationSettings windowsSettings =
        WindowsInitializationSettings(
          appName: appNotificationName,
          appUserModelId: 'com.app.tracker.expense_journal_budget',
          guid: '9e8c3386-573c-4f88-8b2d-84a62f8c9f41',
        );

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
      linux: linuxSettings,
      windows: windowsSettings,
    );

    try {
      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
      );
    } catch (_) {
      // Safe fallback in environments without a registered platform plugin
      // (e.g., headless unit tests).
    }
    _initialized = true;
  }

  void _handleNotificationResponse(NotificationResponse response) {
    if (_tapController.isClosed) return;
    _tapController.add(
      NotificationTapSignal(
        notificationId: response.id,
        payload: response.payload,
        actionId: response.actionId,
        fromLaunchDetails: false,
      ),
    );
  }

  /// Checks once whether Kanakupillai was cold-started from an OS notification
  /// tap and returns the tap signal if applicable.
  Future<NotificationTapSignal?> getInitialLaunchNotification() async {
    if (_launchDetailsChecked) return null;
    _launchDetailsChecked = true;
    await initialize();
    try {
      final NotificationAppLaunchDetails? details = await _plugin
          .getNotificationAppLaunchDetails();
      if (details != null &&
          details.didNotificationLaunchApp &&
          details.notificationResponse != null) {
        final NotificationResponse response = details.notificationResponse!;
        return NotificationTapSignal(
          notificationId: response.id,
          payload: response.payload,
          actionId: response.actionId,
          fromLaunchDetails: true,
        );
      }
    } catch (_) {
      // Safe no-op in tests or unsupported desktop hosts.
    }
    return null;
  }

  void _ensureTimezonesInitialized() {
    if (_tzInitialized) return;
    tzdata.initializeTimeZones();
    _tzInitialized = true;
  }

  @override
  Future<String> refreshLocalTimezone() async {
    _ensureTimezonesInitialized();
    String? resolved;
    try {
      if (_timezoneResolver != null) {
        resolved = await _timezoneResolver();
      } else {
        final TimezoneInfo tzInfo = await FlutterTimezone.getLocalTimezone();
        resolved = tzInfo.identifier;
      }
    } catch (_) {
      resolved = null;
    }

    if (resolved != null && resolved.trim().isNotEmpty) {
      try {
        final tz.Location location = tz.getLocation(resolved.trim());
        tz.setLocalLocation(location);
        _currentTimezoneName = location.name;
        return _currentTimezoneName;
      } catch (_) {
        // Fall through to safe local fallback if platform identifier isn't IANA.
      }
    }

    _currentTimezoneName = tz.local.name;
    return _currentTimezoneName;
  }

  /// Resolves a [tz.Location] safely even if an override timezone name is passed.
  tz.Location resolveLocation([String? timezoneName]) {
    _ensureTimezonesInitialized();
    if (timezoneName != null && timezoneName.trim().isNotEmpty) {
      try {
        return tz.getLocation(timezoneName.trim());
      } catch (_) {
        // Fallback cleanly to current tz.local.
      }
    }
    return tz.local;
  }

  @override
  Future<bool> isPermissionGranted() async {
    await initialize();
    if (kIsWeb) return false;
    if (defaultTargetPlatform == TargetPlatform.android) {
      final AndroidFlutterLocalNotificationsPlugin? android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android == null) return false;
      try {
        return await android.areNotificationsEnabled() ?? false;
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  @override
  Future<bool> requestPermission() async {
    await initialize();
    if (kIsWeb) return false;
    if (defaultTargetPlatform == TargetPlatform.android) {
      final AndroidFlutterLocalNotificationsPlugin? android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android == null) return false;
      try {
        final bool? granted = await android.requestNotificationsPermission();
        if (granted != null) return granted;
        return await android.areNotificationsEnabled() ?? false;
      } catch (_) {
        return false;
      }
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final IOSFlutterLocalNotificationsPlugin? ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      return await ios?.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }
    return true;
  }

  @override
  Future<bool> openAppNotificationSettings() async {
    await initialize();
    if (defaultTargetPlatform == TargetPlatform.android) {
      final AndroidFlutterLocalNotificationsPlugin? android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      try {
        return await android?.openAppNotificationSettings() ?? false;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  @override
  Future<List<int>> getPendingNotificationIds() async {
    await initialize();
    try {
      final List<PendingNotificationRequest> pending = await _plugin
          .pendingNotificationRequests();
      return pending.map((PendingNotificationRequest item) => item.id).toList();
    } catch (_) {
      return const <int>[];
    }
  }

  @override
  Future<void> cancelNotification(int id) async {
    await initialize();
    try {
      await _plugin.cancel(id: id);
    } catch (_) {
      // No-op on unsupported/headless test hosts.
    }
  }

  /// Cleans up unused historical sound-versioned channels while ensuring the
  /// active channel uses the user's selected raw sound (since Android 8+ retains
  /// the sound fixed on an existing channel).
  @override
  Future<void> syncSoundChannels(AppNotificationSound activeSound) async {
    await initialize();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final AndroidFlutterLocalNotificationsPlugin? android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return;
    for (final ReminderSlot slot in ReminderSlot.values) {
      // Remove legacy unversioned channel + any stale sound channels so
      // Android never accumulates duplicate notification channels.
      try {
        await android.deleteNotificationChannel(channelId: slot.channelId);
      } catch (_) {}
      for (final AppNotificationSound candidate
          in AppNotificationSound.values) {
        if (candidate == activeSound) continue;
        try {
          await android.deleteNotificationChannel(
            channelId: '${slot.channelId}_${candidate.id}',
          );
        } catch (_) {}
      }
      try {
        await android.createNotificationChannel(
          AndroidNotificationChannel(
            '${slot.channelId}_${activeSound.id}',
            slot.channelName,
            description: slot.channelDescription,
            importance: Importance.high,
            playSound: true,
            sound: RawResourceAndroidNotificationSound(
              activeSound.rawResourceName,
            ),
          ),
        );
      } catch (_) {}
    }
  }

  static String channelIdFor(ReminderSlot slot, AppNotificationSound sound) =>
      '${slot.channelId}_${sound.id}';

  @override
  Future<void> scheduleNotification({
    required int id,
    required ReminderSlot slot,
    required tz.TZDateTime scheduledDate,
    required String title,
    required String body,
    String? payload,
    AppNotificationSound sound = AppNotificationSound.defaultSound,
  }) async {
    await initialize();
    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          channelIdFor(slot, sound),
          slot.channelName,
          channelDescription: slot.channelDescription,
          icon: slot.androidIconResource,
          subText: appNotificationName,
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          sound: RawResourceAndroidNotificationSound(sound.rawResourceName),
          autoCancel: true,
          styleInformation: BigTextStyleInformation(body),
          visibility: NotificationVisibility.public,
        );

    const DarwinNotificationDetails darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      subtitle: appNotificationName,
    );

    final NotificationDetails details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
    );

    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: scheduledDate,
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }
}
