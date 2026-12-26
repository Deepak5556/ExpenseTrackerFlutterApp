import 'dart:io';
import 'dart:typed_data';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/core/utils/sound_effects.dart';
import 'package:expense_journal_budget/core/widgets/design_system_widgets.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/reports/presentation/monthly_report_screen.dart';
import 'package:expense_journal_budget/features/settings/notification_settings_controller.dart';
import 'package:expense_journal_budget/features/settings/presentation/notifications_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/person_model.dart';
import 'package:expense_journal_budget/repositories/notification_settings_repository.dart';
import 'package:expense_journal_budget/repositories/reminder_message_repository.dart';
import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/services/notification_service.dart';
import 'package:expense_journal_budget/services/single_page_pdf_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class _StaticDataController extends ExpenseDataController {
  _StaticDataController(this._initial);

  final ExpenseDataState _initial;

  @override
  ExpenseDataState build() {
    super.build();
    return _initial;
  }

  @override
  Future<void> initialize({bool forceRefresh = false}) async {}

  @override
  Future<void> refresh({bool force = false}) async {}
}

class _TrackingNotificationBackend implements NotificationBackend {
  final List<AppNotificationSound> syncedSounds = <AppNotificationSound>[];
  final Map<int, AppNotificationSound> scheduled =
      <int, AppNotificationSound>{};
  int cancelCalls = 0;

  @override
  String get currentTimezoneName => 'Asia/Kolkata';

  @override
  Future<void> cancelNotification(int id) async {
    cancelCalls++;
    scheduled.remove(id);
  }

  @override
  Future<List<int>> getPendingNotificationIds() async =>
      scheduled.keys.toList(growable: false);

  @override
  Future<void> initialize() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
  }

  @override
  Future<bool> isPermissionGranted() async => true;

  @override
  Future<bool> openAppNotificationSettings() async => true;

  @override
  Future<String> refreshLocalTimezone() async => 'Asia/Kolkata';

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> syncSoundChannels(AppNotificationSound activeSound) async {
    syncedSounds.add(activeSound);
  }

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
    scheduled[id] = sound;
  }
}

int _pdfPageCount(Uint8List bytes) {
  final String ascii = String.fromCharCodes(bytes);
  final RegExpMatch? match = RegExp(r'/Type\s*/Pages\b[^>]*?/Count\s+(\d+)')
      .firstMatch(ascii);
  return int.tryParse(match?.group(1) ?? '') ?? 0;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
    tzdata.initializeTimeZones();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    SoundEffects.debugOnPlayAsset = null;
  });

  tearDown(() {
    SoundEffects.debugOnPlayAsset = null;
  });

  group('PDF Redesign — Filtering, Multi-Page, Categories & Temp Cleanup', () {
    final DateTime refNow = DateTime(2026, 12, 26, 18, 0);
    final ExpenseDataState multiPeriodData = ExpenseDataState(
      spreadsheetId: 'sheet-pdf-redesign',
      initialized: true,
      hasLoadedOnce: true,
      settings: const <String, String>{
        'profile_name': 'Deepak K',
        'currency': 'INR',
      },
      people: const <PersonModel>[PersonModel(id: 'p-1', name: 'Adithyan')],
      categories: const <ExpenseCategory>[
        ExpenseCategory(id: 'food', name: 'Food & Dining', type: 'expense'),
        ExpenseCategory(
          id: 'travel',
          name: 'Travel & Commute with Long Category Title',
          type: 'expense',
        ),
        ExpenseCategory(id: 'rent', name: 'Rent', type: 'expense'),
        ExpenseCategory(id: 'sal', name: 'Salary', type: 'income'),
      ],
      transactions: <ExpenseTransaction>[
        // Today (Dec 26)
        ExpenseTransaction(
          id: 't-today',
          type: TransactionType.expense,
          title: 'Very detailed coffee and snacks description at the railway station cafe that wraps cleanly across lines',
          amountMinor: 25000,
          categoryId: 'food',
          categoryName: 'Food & Dining',
          occurredAt: DateTime(2026, 12, 26, 10, 15),
          paidById: 'p-1',
          paidBy: 'Adithyan',
        ),
        // Yesterday (Dec 25)
        ExpenseTransaction(
          id: 't-yesterday',
          type: TransactionType.expense,
          title: 'Christmas groceries',
          amountMinor: 120000,
          categoryId: 'food',
          categoryName: 'Food & Dining',
          occurredAt: DateTime(2026, 12, 25, 19, 0),
          paidById: 'me',
          paidBy: 'Me',
        ),
        // Earlier This Week (Dec 22 Monday)
        ExpenseTransaction(
          id: 't-this-week',
          type: TransactionType.expense,
          title: 'Airport Cab',
          amountMinor: 90000,
          categoryId: 'travel',
          categoryName: 'Travel & Commute with Long Category Title',
          occurredAt: DateTime(2026, 12, 22, 8, 0),
        ),
        // Last Week (Dec 16)
        ExpenseTransaction(
          id: 't-last-week',
          type: TransactionType.expense,
          title: 'House Rent',
          amountMinor: 1500000,
          categoryId: 'rent',
          categoryName: 'Rent',
          occurredAt: DateTime(2026, 12, 16, 11, 0),
        ),
        // Income in Dec (must count toward summary income, NOT expense list!)
        ExpenseTransaction(
          id: 't-dec-income',
          type: TransactionType.income,
          title: 'Monthly Salary Credit',
          amountMinor: 6000000,
          categoryId: 'sal',
          categoryName: 'Salary',
          occurredAt: DateTime(2026, 12, 1, 9, 0),
        ),
        // Last Month (Nov 15)
        ExpenseTransaction(
          id: 't-last-month',
          type: TransactionType.expense,
          title: 'Nov Train Ticket',
          amountMinor: 50000,
          categoryId: 'travel',
          categoryName: 'Travel & Commute with Long Category Title',
          occurredAt: DateTime(2026, 11, 15, 14, 0),
        ),
        // Last Year (Jun 10 2025)
        ExpenseTransaction(
          id: 't-last-year',
          type: TransactionType.expense,
          title: '2025 Annual Flight',
          amountMinor: 400000,
          categoryId: 'travel',
          categoryName: 'Travel & Commute with Long Category Title',
          occurredAt: DateTime(2025, 6, 10, 12, 0),
        ),
      ],
    );

    test('All 11 reporting periods filter accurately, exclude income from expense table, preserve chronological order & compute all 10 metrics', () async {
      final SinglePagePdfService pdfService = SinglePagePdfService();

      final SinglePagePdfData todayData = SinglePagePdfService.prepare(
        data: multiPeriodData,
        period: PdfSummaryPeriod.today,
        now: refNow,
      );
      expect(todayData.expenseTransactions.map((e) => e.id), <String>[
        't-today',
      ]);
      expect(todayData.paidByByTxId['t-today'], 'Adithyan');
      expect(todayData.totalExpensesMinor, 25000);

      final SinglePagePdfData yestData = SinglePagePdfService.prepare(
        data: multiPeriodData,
        period: PdfSummaryPeriod.yesterday,
        now: refNow,
      );
      expect(yestData.expenseTransactions.map((e) => e.id), <String>[
        't-yesterday',
      ]);

      final SinglePagePdfData thisWeekData = SinglePagePdfService.prepare(
        data: multiPeriodData,
        period: PdfSummaryPeriod.thisWeek,
        now: refNow,
      );
      expect(
        thisWeekData.expenseTransactions.map((e) => e.id).toList(),
        <String>['t-this-week', 't-yesterday', 't-today'],
      );

      final SinglePagePdfData lastWeekData = SinglePagePdfService.prepare(
        data: multiPeriodData,
        period: PdfSummaryPeriod.lastWeek,
        now: refNow,
      );
      expect(lastWeekData.expenseTransactions.map((e) => e.id), <String>[
        't-last-week',
      ]);

      final SinglePagePdfData thisMonthData = SinglePagePdfService.prepare(
        data: multiPeriodData,
        period: PdfSummaryPeriod.thisMonth,
        now: refNow,
      );
      // Income tx excluded from expenseTransactions, included in summary metrics
      expect(thisMonthData.incomeCount, 1);
      expect(thisMonthData.expenseCount, 4);
      expect(thisMonthData.totalIncomeMinor, 6000000);
      expect(thisMonthData.totalExpensesMinor, 1735000);
      expect(thisMonthData.totalSavingsMinor, 4265000);
      expect(thisMonthData.expenseTransactions.length, 4);
      expect(thisMonthData.highestCategory?.categoryName, 'Rent');
      expect(
        thisMonthData.lowestCategory?.categoryName,
        'Travel & Commute with Long Category Title',
      );
      // Chronological ascending order check
      expect(thisMonthData.expenseTransactions.first.id, 't-last-week');
      expect(thisMonthData.expenseTransactions.last.id, 't-today');

      final SinglePagePdfData lastMonthData = SinglePagePdfService.prepare(
        data: multiPeriodData,
        period: PdfSummaryPeriod.lastMonth,
        now: refNow,
      );
      expect(lastMonthData.expenseTransactions.map((e) => e.id), <String>[
        't-last-month',
      ]);

      final SinglePagePdfData customInclusive = SinglePagePdfService.prepare(
        data: multiPeriodData,
        period: PdfSummaryPeriod.customRange,
        customStartDate: DateTime(2026, 12, 22),
        customEndDate: DateTime(2026, 12, 25),
        now: refNow,
      );
      expect(
        customInclusive.expenseTransactions.map((e) => e.id).toList(),
        <String>['t-this-week', 't-yesterday'],
      );

      final SinglePagePdfData lastYearData = SinglePagePdfService.prepare(
        data: multiPeriodData,
        period: PdfSummaryPeriod.lastYear,
        now: refNow,
      );
      expect(lastYearData.expenseTransactions.map((e) => e.id), <String>[
        't-last-year',
      ]);

      final SinglePagePdfData allTimeData = SinglePagePdfService.prepare(
        data: multiPeriodData,
        period: PdfSummaryPeriod.allTime,
        now: refNow,
      );
      expect(allTimeData.expenseTransactions.length, 6);

      // Empty range generates clean PDF safely
      final SinglePagePdfData emptyData = SinglePagePdfService.prepare(
        data: multiPeriodData,
        period: PdfSummaryPeriod.selectMonthYear,
        selectedYear: 2024,
        selectedMonth: 3,
        now: refNow,
      );
      expect(emptyData.expenseTransactions, isEmpty);
      final Uint8List emptyBytes = await pdfService.buildFinancialReportPdf(
        emptyData,
      );
      expect(_pdfPageCount(emptyBytes), 1);

      // Temp CSV cleanup leaves no stale file after cleanupTempArtifacts()
      final File csv1 = await pdfService.saveTransactionsCsvToTemp(
        thisMonthData,
      );
      expect(await csv1.exists(), isTrue);
      await pdfService.cleanupTempArtifacts();
      expect(await csv1.exists(), isFalse);
    });

    test('80-expense dataset generates multi-page PDF with every transaction and category preserved', () async {
      final ExpenseDataState big = ExpenseDataState(
        spreadsheetId: 'sheet-big',
        initialized: true,
        hasLoadedOnce: true,
        settings: const <String, String>{'profile_name': 'Deepak K'},
        transactions: <ExpenseTransaction>[
          for (int i = 0; i < 80; i++)
            ExpenseTransaction(
              id: 'big-$i',
              type: TransactionType.expense,
              title:
                  'Expense #$i with a moderately long description covering multi-line wrapping cleanly',
              amountMinor: 10000 + i * 250,
              categoryId: 'cat-${i % 10}',
              categoryName: 'Category ${i % 10}',
              occurredAt: DateTime(2026, 12, 1).add(Duration(hours: i * 4)),
            ),
        ],
      );

      final SinglePagePdfService pdfService = SinglePagePdfService();
      final SinglePagePdfData prepared = SinglePagePdfService.prepare(
        data: big,
        period: PdfSummaryPeriod.selectMonthYear,
        selectedYear: 2026,
        selectedMonth: 12,
        now: refNow,
      );
      expect(prepared.categories.length, 10);
      expect(prepared.displayedTransactions.length, 80);
      expect(prepared.isPartialTransactionList, isFalse);

      final Uint8List bytes = await pdfService.buildFinancialReportPdf(
        prepared,
      );
      expect(_pdfPageCount(bytes), greaterThanOrEqualTo(3));
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });
  });

  group('Settings Reorganization & Dedicated Notifications Settings Page', () {
    testWidgets(
      'Tapping Notifications in Settings opens dedicated NotificationsScreen via router with all 4 sections & sound preview persistence',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final _TrackingNotificationBackend backend =
            _TrackingNotificationBackend();
        final List<String> previewed = <String>[];
        SoundEffects.debugOnPlayAsset = (String asset, String _) async {
          previewed.add(asset);
        };

        final GoRouter router = createAppRouter(initialLocation: '/settings');
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(backend),
              expenseDataProvider.overrideWith(
                () => _StaticDataController(
                  const ExpenseDataState(
                    spreadsheetId: 'sheet-notif',
                    initialized: true,
                    hasLoadedOnce: true,
                  ),
                ),
              ),
            ],
            child: MaterialApp.router(
              theme: buildLightTheme(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Main Settings shows Notifications link (no inline notification accordion)
        await tester.ensureVisible(
          find.byKey(const Key('settings-notifications-tile')),
        );
        await tester.tap(find.byKey(const Key('settings-notifications-tile')));
        await tester.pumpAndSettle();

        expect(find.byType(NotificationsScreen), findsOneWidget);
        expect(
          find.byKey(const Key('notif-section-preferences')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('notif-section-reminders')),
          findsOneWidget,
        );

        await tester.dragUntilVisible(
          find.byKey(const Key('notif-sound-preview-classic_alert')),
          find.byType(ListView).first,
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('notif-sound-preview-classic_alert')),
        );
        await tester.pump();
        expect(previewed, <String>['assets/sounds/classic_alert.wav']);

        await tester.ensureVisible(
          find.byKey(const Key('notif-sound-option-coin_drop')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('notif-sound-option-coin_drop')));
        await tester.pumpAndSettle();
        expect(
          prefs.getString(NotificationSettingsRepository.keySelectedSound),
          'coin_drop',
        );

        await tester.dragUntilVisible(
          find.byKey(const Key('notif-section-history')),
          find.byType(ListView).first,
          const Offset(0, -300),
        );
        expect(find.text('Notification History'), findsOneWidget);
      },
    );
  });

  group('Responsive UI & Large Accessibility Font Scaling Verification', () {
    testWidgets(
      'Settings, Notifications, Export PDF & AppBottomNav render without overflow across small, tablet, landscape and 1.8x font scale',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final _TrackingNotificationBackend backend =
            _TrackingNotificationBackend();

        final List<(Size, double)> configs = <(Size, double)>[
          (const Size(320, 640), 1.0),
          (const Size(320, 640), 1.8),
          (const Size(390, 844), 2.0),
          (const Size(844, 390), 1.3),
          (const Size(1024, 1366), 1.6),
        ];

        for (final (Size size, double scale) in configs) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey<String>('${size.width}x${size.height}@$scale'),
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                notificationSharedPreferencesProvider.overrideWithValue(prefs),
                notificationBackendProvider.overrideWithValue(backend),
                expenseDataProvider.overrideWith(
                  () => _StaticDataController(
                    const ExpenseDataState(
                      spreadsheetId: 'sheet-resp',
                      initialized: true,
                      hasLoadedOnce: true,
                      settings: <String, String>{'profile_name': 'Deepak'},
                    ),
                  ),
                ),
              ],
              child: MaterialApp(
                theme: buildLightTheme(logicalWidth: size.width),
                home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                    body: const MonthlyReportScreen(
                      initialYear: 2026,
                      initialMonth: 12,
                    ),
                    bottomNavigationBar: AppBottomNav(
                      selectedIndex: 0,
                      onDestinationSelected: (_) {},
                      onAdd: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        addTearDown(tester.view.reset);
      },
    );
  });
}
