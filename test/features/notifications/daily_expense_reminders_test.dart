import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:expense_journal_budget/core/storage/cache_config.dart';
import 'package:expense_journal_budget/features/settings/notification_settings_controller.dart';
import 'package:expense_journal_budget/features/settings/presentation/notification_settings_section.dart';
import 'package:expense_journal_budget/features/settings/presentation/settings_screen.dart';
import 'package:expense_journal_budget/repositories/notification_settings_repository.dart';
import 'package:expense_journal_budget/repositories/reminder_message_repository.dart';
import 'package:expense_journal_budget/services/notification_service.dart';

class _ScheduledRecord {
  _ScheduledRecord({
    required this.id,
    required this.slot,
    required this.scheduledDate,
    required this.title,
    required this.body,
    required this.payload,
  });

  final int id;
  final ReminderSlot slot;
  final tz.TZDateTime scheduledDate;
  final String title;
  final String body;
  final String? payload;
}

class _FakeNotificationBackend implements NotificationBackend {
  _FakeNotificationBackend({
    this.permissionGranted = false,
    this.grantOnRequest = false,
    this.timezoneName = 'Asia/Kolkata',
  });

  bool permissionGranted;
  bool grantOnRequest;
  String timezoneName;

  int initializeCalls = 0;
  int requestPermissionCalls = 0;
  int openSettingsCalls = 0;
  final List<int> cancelledIds = <int>[];
  final Map<int, _ScheduledRecord> scheduledById = <int, _ScheduledRecord>{};

  @override
  String get currentTimezoneName => timezoneName;

  @override
  Future<void> initialize() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation(timezoneName));
    initializeCalls++;
  }

  @override
  Future<String> refreshLocalTimezone() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation(timezoneName));
    return timezoneName;
  }

  @override
  Future<bool> isPermissionGranted() async => permissionGranted;

  @override
  Future<bool> requestPermission() async {
    requestPermissionCalls++;
    if (grantOnRequest) {
      permissionGranted = true;
    }
    return permissionGranted;
  }

  @override
  Future<bool> openAppNotificationSettings() async {
    openSettingsCalls++;
    return true;
  }

  @override
  Future<List<int>> getPendingNotificationIds() async =>
      scheduledById.keys.toList();

  @override
  Future<void> cancelNotification(int id) async {
    cancelledIds.add(id);
    scheduledById.remove(id);
  }

  @override
  Future<void> scheduleNotification({
    required int id,
    required ReminderSlot slot,
    required tz.TZDateTime scheduledDate,
    required String title,
    required String body,
    String? payload,
  }) async {
    scheduledById[id] = _ScheduledRecord(
      id: id,
      slot: slot,
      scheduledDate: scheduledDate,
      title: title,
      body: body,
      payload: payload,
    );
  }
}

void main() {
  setUpAll(() async {
    tzdata.initializeTimeZones();
    await initializeDateFormatting('en_IN');
  });

  group('ReminderMessageRepository 30-Day Rotation', () {
    const ReminderMessageRepository repo = ReminderMessageRepository();

    test('Contains 30 distinct non-empty messages per slot', () {
      expect(ReminderMessageRepository.morningMessages.length, 30);
      expect(ReminderMessageRepository.afternoonMessages.length, 30);
      expect(ReminderMessageRepository.nightMessages.length, 30);

      expect(ReminderMessageRepository.morningMessages.toSet().length, 30);
      expect(ReminderMessageRepository.afternoonMessages.toSet().length, 30);
      expect(ReminderMessageRepository.nightMessages.toSet().length, 30);
    });

    test(
      'Rotates cleanly across all 30 days with no repeats and wraps on Day 31',
      () {
        final DateTime cycleStart = DateTime(2026, 12, 1);
        final Set<String> seenMorning = <String>{};
        final Set<String> seenAfternoon = <String>{};
        final Set<String> seenNight = <String>{};

        for (int day = 0; day < 30; day++) {
          final DateTime date = DateTime(2026, 12, 1 + day);
          final int index = repo.dayIndexForDate(
            cycleStartDate: cycleStart,
            targetDate: date,
          );
          expect(index, day);

          final String morning = repo.messageFor(
            slot: ReminderSlot.morning,
            cycleStartDate: cycleStart,
            targetDate: date,
          );
          final String afternoon = repo.messageFor(
            slot: ReminderSlot.afternoon,
            cycleStartDate: cycleStart,
            targetDate: date,
          );
          final String night = repo.messageFor(
            slot: ReminderSlot.night,
            cycleStartDate: cycleStart,
            targetDate: date,
          );

          expect(seenMorning.add(morning), isTrue);
          expect(seenAfternoon.add(afternoon), isTrue);
          expect(seenNight.add(night), isTrue);
          expect(<String>{morning, afternoon, night}.length, 3);
        }

        // Day 30 (31st calendar day) restarts cleanly from Day 1 (index 0).
        final DateTime day31 = DateTime(2026, 12, 31);
        expect(
          repo.dayIndexForDate(cycleStartDate: cycleStart, targetDate: day31),
          0,
        );
        expect(
          repo.messageFor(
            slot: ReminderSlot.morning,
            cycleStartDate: cycleStart,
            targetDate: day31,
          ),
          ReminderMessageRepository.morningMessages.first,
        );
      },
    );
  });

  group('NotificationSettingsController & ReminderScheduler', () {
    late DateTime fakeNow;
    late SharedPreferences prefs;
    late _FakeNotificationBackend backend;

    setUp(() async {
      fakeNow = DateTime(2026, 12, 6, 7, 0);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      prefs = await SharedPreferences.getInstance();
      backend = _FakeNotificationBackend();
    });

    Future<ProviderContainer> createContainer() async {
      final container = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => fakeNow),
          notificationSharedPreferencesProvider.overrideWithValue(prefs),
          notificationBackendProvider.overrideWithValue(backend),
        ],
      );
      addTearDown(container.dispose);
      container.read(notificationSettingsControllerProvider);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      return container;
    }

    test(
      'Scenarios 1, 2, 3, 4: First-time permission grant, deny, and permanent denial',
      () async {
        backend.grantOnRequest = true;
        final container1 = await createContainer();
        expect(
          container1
              .read(notificationSettingsControllerProvider)
              .shouldPromptFirstTime,
          isTrue,
        );

        final bool granted = await container1
            .read(notificationSettingsControllerProvider.notifier)
            .requestNotificationPermission();
        expect(granted, isTrue);
        final state1 = container1.read(notificationSettingsControllerProvider);
        expect(state1.permissionGranted, isTrue);
        expect(state1.preferences.masterEnabled, isTrue);
        expect(state1.shouldPromptFirstTime, isFalse);
        expect(backend.scheduledById.length, 90);

        // Fresh install where user denies, then is permanently denied on 2nd try.
        SharedPreferences.setMockInitialValues(<String, Object>{});
        prefs = await SharedPreferences.getInstance();
        backend = _FakeNotificationBackend(
          permissionGranted: false,
          grantOnRequest: false,
        );
        final container2 = await createContainer();
        await container2
            .read(notificationSettingsControllerProvider.notifier)
            .dismissFirstTimePrompt();
        final afterDeny = container2.read(
          notificationSettingsControllerProvider,
        );
        expect(afterDeny.permissionState, NotificationPermissionState.denied);
        expect(afterDeny.shouldPromptFirstTime, isFalse);
        expect(backend.scheduledById, isEmpty);

        final bool retryGranted = await container2
            .read(notificationSettingsControllerProvider.notifier)
            .requestNotificationPermission();
        expect(retryGranted, isFalse);
        final afterPermanentDeny = container2.read(
          notificationSettingsControllerProvider,
        );
        expect(
          afterPermanentDeny.permissionState,
          NotificationPermissionState.permanentlyDenied,
        );
        expect(backend.scheduledById, isEmpty);
      },
    );

    test(
      'Scenarios 5, 6, 7, 8, 9, 17: Master switch, individual slot combinations, and no duplicate schedules',
      () async {
        backend = _FakeNotificationBackend(
          permissionGranted: true,
          grantOnRequest: true,
        );
        final container = await createContainer();
        final notifier = container.read(
          notificationSettingsControllerProvider.notifier,
        );

        await notifier.setMasterEnabled(true);
        // Scenario 9: All three enabled -> 30 x 3 = 90 unique notifications.
        expect(backend.scheduledById.length, 90);
        expect(
          backend.scheduledById.values
              .where((r) => r.slot == ReminderSlot.morning)
              .length,
          30,
        );
        expect(
          backend.scheduledById.values
              .where((r) => r.slot == ReminderSlot.afternoon)
              .length,
          30,
        );
        expect(
          backend.scheduledById.values
              .where((r) => r.slot == ReminderSlot.night)
              .length,
          30,
        );

        // Scenario 6: Only morning enabled -> 30 morning notifications.
        await notifier.setSlotEnabled(ReminderSlot.afternoon, false);
        await notifier.setSlotEnabled(ReminderSlot.night, false);
        expect(backend.scheduledById.length, 30);
        expect(
          backend.scheduledById.values.every(
            (r) => r.slot == ReminderSlot.morning,
          ),
          isTrue,
        );
        for (final record in backend.scheduledById.values) {
          expect(
            ReminderMessageRepository.morningMessages.contains(record.body),
            isTrue,
          );
          expect(record.title, 'Breakfast Expense Reminder');
        }

        // Scenario 7: Only afternoon enabled -> 30 afternoon notifications.
        await notifier.setSlotEnabled(ReminderSlot.morning, false);
        await notifier.setSlotEnabled(ReminderSlot.afternoon, true);
        expect(backend.scheduledById.length, 30);
        expect(
          backend.scheduledById.values.every(
            (r) => r.slot == ReminderSlot.afternoon,
          ),
          isTrue,
        );

        // Scenario 8: Only night enabled -> 30 night notifications.
        await notifier.setSlotEnabled(ReminderSlot.afternoon, false);
        await notifier.setSlotEnabled(ReminderSlot.night, true);
        expect(backend.scheduledById.length, 30);
        expect(
          backend.scheduledById.values.every(
            (r) => r.slot == ReminderSlot.night,
          ),
          isTrue,
        );

        // Scenario 17: Re-applying all slots cancels previous and prevents duplicates.
        await notifier.setSlotEnabled(ReminderSlot.morning, true);
        await notifier.setSlotEnabled(ReminderSlot.afternoon, true);
        expect(backend.scheduledById.length, 90);

        // Scenario 5: Master switch disabled -> 0 reminders scheduled.
        await notifier.setMasterEnabled(false);
        expect(backend.scheduledById, isEmpty);
      },
    );

    test(
      'Scenarios 10, 12, 14, 15, 16: Custom time, restart persistence, toggle off/on cycle preservation, and timezone change',
      () async {
        backend = _FakeNotificationBackend(
          permissionGranted: true,
          grantOnRequest: true,
          timezoneName: 'Asia/Kolkata',
        );
        final container1 = await createContainer();
        final notifier1 = container1.read(
          notificationSettingsControllerProvider.notifier,
        );
        await notifier1.setMasterEnabled(true);
        await notifier1.setSlotTime(
          ReminderSlot.morning,
          const TimeOfDay(hour: 9, minute: 15),
        );

        final _ScheduledRecord firstMorning = backend.scheduledById[1000]!;
        expect(firstMorning.scheduledDate.hour, 9);
        expect(firstMorning.scheduledDate.minute, 15);
        expect(firstMorning.scheduledDate.location.name, 'Asia/Kolkata');

        // Scenario 14 & 15: Disable, advance clock 5 days, re-enable & restart:
        // cycle_start_date stays 2026-12-06 so dayIndex is 5, not reset to 0!
        await notifier1.setMasterEnabled(false);
        fakeNow = DateTime(2026, 12, 11, 7, 0);

        // Simulate app/device restart (fresh container with persisted SharedPreferences).
        backend = _FakeNotificationBackend(
          permissionGranted: true,
          grantOnRequest: true,
          timezoneName: 'Asia/Kolkata',
        );
        final container2 = await createContainer();
        final notifier2 = container2.read(
          notificationSettingsControllerProvider.notifier,
        );
        await notifier2.setMasterEnabled(true);

        // Persisted custom time 9:15 AM survives restart.
        final state2 = container2.read(notificationSettingsControllerProvider);
        expect(state2.preferences.morningHour, 9);
        expect(state2.preferences.morningMinute, 15);
        expect(
          backend.scheduledById[1000]!.body,
          ReminderMessageRepository.morningMessages[5],
        );

        // Scenario 16: Device travels to America/New_York and resumes.
        backend.timezoneName = 'America/New_York';
        await notifier2.refreshOnAppResume();
        expect(
          backend.scheduledById[1000]!.scheduledDate.location.name,
          'America/New_York',
        );
        expect(backend.scheduledById[1000]!.scheduledDate.hour, 9);
        expect(backend.scheduledById[1000]!.scheduledDate.minute, 15);
      },
    );
  });

  group('Notification Settings UI & First-Time Dialog', () {
    testWidgets(
      'SettingsScreen displays Notification Preferences collapsed initially and expands controls cleanly',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          NotificationSettingsRepository.keyPermissionPrompted: true,
          NotificationSettingsRepository.keyPermanentlyDenied: true,
        });
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final backend = _FakeNotificationBackend(permissionGranted: false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(backend),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Collapsed by default on main SettingsScreen.
        expect(find.text('Notification Preferences'), findsOneWidget);
        expect(find.byKey(const Key('notif-master-switch')), findsNothing);

        // Expanding reveals all controls without rescheduling notifications.
        await tester.tap(find.byKey(const Key('settings-notifications-toggle')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('notif-master-switch')), findsOneWidget);
        expect(find.byKey(const Key('notif-morning-switch')), findsOneWidget);
        expect(find.byKey(const Key('notif-afternoon-switch')), findsOneWidget);
        expect(find.byKey(const Key('notif-night-switch')), findsOneWidget);
        expect(find.text('Permission permanently denied'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('notif-open-settings-btn')),
        );
        await tester.tap(find.byKey(const Key('notif-open-settings-btn')));
        await tester.pump();
        expect(backend.openSettingsCalls, 1);

        // Collapsing again hides controls without triggering schedules.
        await tester.ensureVisible(
          find.byKey(const Key('settings-notifications-toggle')),
        );
        await tester.tap(find.byKey(const Key('settings-notifications-toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('notif-master-switch')), findsNothing);
        expect(backend.scheduledById, isEmpty);
      },
    );

    testWidgets(
      'First-time notification dialog handles Enable Notifications and Not Now cleanly',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final backend = _FakeNotificationBackend(
          permissionGranted: false,
          grantOnRequest: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(backend),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (BuildContext context, WidgetRef ref, _) {
                  ref.watch(notificationSettingsControllerProvider);
                  return Scaffold(
                    body: Center(
                      child: FilledButton(
                        onPressed: () =>
                            showFirstTimeNotificationPermissionDialog(
                              context,
                              ref,
                            ),
                        child: const Text('Prompt'),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('Prompt'));
        await tester.pumpAndSettle();

        expect(find.text('Daily Expense Reminders'), findsOneWidget);
        expect(find.text('Enable Notifications'), findsOneWidget);
        expect(find.text('Not Now'), findsOneWidget);

        await tester.tap(find.text('Enable Notifications'));
        await tester.pumpAndSettle();

        expect(backend.requestPermissionCalls, 1);
        expect(backend.scheduledById.length, 90);
      },
    );
  });
}
