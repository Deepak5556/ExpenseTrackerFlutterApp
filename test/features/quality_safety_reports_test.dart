import 'dart:typed_data';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_design_tokens.dart';
import 'package:expense_journal_budget/features/analytics/presentation/analytics_screen.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/notifications/notification_center_controller.dart';
import 'package:expense_journal_budget/features/reports/presentation/monthly_report_screen.dart';
import 'package:expense_journal_budget/features/settings/notification_settings_controller.dart';
import 'package:expense_journal_budget/features/settings/presentation/categories_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/notification_settings_section.dart';
import 'package:expense_journal_budget/features/settings/presentation/notifications_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/settings_screen.dart';
import 'package:expense_journal_budget/models/category_model.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/transaction_model.dart' as v4;
import 'package:expense_journal_budget/repositories/category_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository_v4.dart';
import 'package:expense_journal_budget/repositories/notification_settings_repository.dart';
import 'package:expense_journal_budget/repositories/reminder_message_repository.dart';
import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';
import 'package:expense_journal_budget/services/notification_service.dart';
import 'package:expense_journal_budget/services/single_page_pdf_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class _FakeV4Repo implements ExpenseRepositoryV4 {
  final List<v4.TransactionModel> saved = <v4.TransactionModel>[];

  @override
  Future<void> append(v4.TransactionModel item) async {
    saved.add(item);
  }

  @override
  Future<void> update(v4.TransactionModel item) async {}

  @override
  Future<void> delete(v4.TransactionModel item) async {}

  @override
  Future<SheetReadResult> readAll() async => SheetReadResult(
    transactions: saved,
    settingsRows: const <List<Object?>>[],
    categoryRows: const <List<Object?>>[],
    invalidRows: 0,
  );
}

class _FakeCatRepo implements CategoryRepository {
  List<CategoryModel> categories = const <CategoryModel>[
    CategoryModel(id: 'food', name: 'Food & Dining', type: 'expense'),
    CategoryModel(id: 'travel', name: 'Travel', type: 'expense'),
  ];

  @override
  Future<List<CategoryModel>> readCategories() async => categories;

  @override
  Future<void> saveCategories(List<CategoryModel> cats) async {
    categories = cats;
  }

  @override
  Future<CategoryModel> createCategory({
    required String name,
    required String type,
    int monthlyBudgetMinor = 0,
  }) async {
    final created = CategoryModel(
      id: 'cat-${categories.length + 1}',
      name: name.trim(),
      type: type,
      monthlyBudgetMinor: monthlyBudgetMinor,
    );
    categories = <CategoryModel>[...categories, created];
    return created;
  }

  @override
  Future<CategoryModel> updateCategory(CategoryModel category) async =>
      category;

  @override
  Future<CategoryModel> archiveCategory(
    String categoryId, {
    bool archived = true,
  }) async => categories.firstWhere((c) => c.id == categoryId);

  @override
  Future<void> deleteCategory(String categoryId) async {}

  @override
  Future<int> reassignTransactionsCategory({
    required String fromCategoryId,
    required CategoryModel targetCategory,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    void Function(int processed, int total)? onProgress,
  }) async => 0;
}

class _NoopNotificationBackend implements NotificationBackend {
  @override
  String get currentTimezoneName => 'Asia/Kolkata';

  @override
  Future<void> initialize() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
  }

  @override
  Future<String> refreshLocalTimezone() async => 'Asia/Kolkata';

  @override
  Future<bool> isPermissionGranted() async => false;

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<bool> openAppNotificationSettings() async => true;

  @override
  Future<List<int>> getPendingNotificationIds() async => const <int>[];

  @override
  Future<void> cancelNotification(int id) async {}

  @override
  Future<void> syncSoundChannels(AppNotificationSound activeSound) async {}

  @override
  Future<void> scheduleNotification({
    required int id,
    required ReminderSlot slot,
    required tz.TZDateTime scheduledDate,
    required String title,
    required String body,
    String? payload,
    AppNotificationSound sound = AppNotificationSound.defaultSound,
  }) async {}
}

class _TestExpenseDataController extends ExpenseDataController {
  _TestExpenseDataController(this._initial);

  final ExpenseDataState _initial;
  int archiveCalls = 0;

  @override
  ExpenseDataState build() {
    super.build();
    return _initial;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh({bool force = false}) async {}

  @override
  Future<void> updateCategory(ExpenseCategory updated) async {
    archiveCalls++;
    state = state.copyWith(
      categories: <ExpenseCategory>[
        for (final ExpenseCategory c in state.categories)
          c.id == updated.id ? updated : c,
      ],
    );
  }
}

void main() {
  setUpAll(() async {
    tzdata.initializeTimeZones();
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Phase 1 — Centralized Unsaved-Changes Protection', () {
    testWidgets(
      'Bottom nav tab switch intercepts unsaved Add form: Stay keeps edits, Save validates and navigates to target tab',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final fakeV4 = _FakeV4Repo();
        final router = createAppRouter(initialLocation: '/add');
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              autoPromptFirstTimeNotificationsProvider.overrideWithValue(false),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(
                _NoopNotificationBackend(),
              ),
              sheetsExpenseRepositoryProvider.overrideWithValue(fakeV4),
              categoryRepositoryProvider.overrideWithValue(_FakeCatRepo()),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // Enter partial (invalid - missing amount/category) title so form becomes dirty.
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Title'),
          'Dinner',
        );
        await tester.pump();

        // Tap Analytics tab in Bottom Nav -> triggers Unsaved Changes dialog.
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-3')));
        await tester.pumpAndSettle();

        expect(find.text('Unsaved Changes'), findsOneWidget);
        expect(
          find.text('You have unsaved changes. What would you like to do?'),
          findsOneWidget,
        );

        // Stay Here preserves edits and keeps user on /add.
        await tester.tap(find.text('Stay Here'));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(TextFormField, 'Dinner'), findsOneWidget);
        expect(find.byType(AnalyticsScreen), findsNothing);

        // Attempt Save Changes while invalid -> fails validation, remains on /add cleanly.
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-3')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save Changes'));
        await tester.pumpAndSettle();
        expect(find.byType(AnalyticsScreen), findsNothing);
        expect(fakeV4.saved, isEmpty);

        // Fill valid amount + category then switch to Analytics via Save Changes!
        await tester.ensureVisible(
          find.widgetWithText(TextFormField, 'Amount'),
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Amount'),
          '420',
        );
        await tester.ensureVisible(
          find.byKey(const Key('category-selector-field')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('category-selector-field')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Food & Dining').last);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-3')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save Changes'));
        await tester.pumpAndSettle();

        expect(fakeV4.saved.length, 1);
        expect(fakeV4.saved.first.title, 'Dinner');
        expect(fakeV4.saved.first.amountMinor, 42000);
        expect(find.byType(AnalyticsScreen), findsOneWidget);
      },
    );
  });

  group('Phase 2 — Responsive Typography Scale', () {
    test('Width scale adapts smoothly across 320dp, 390dp, and 768dp', () {
      expect(AppTypography.widthScaleFactor(320), lessThan(1.0));
      expect(AppTypography.widthScaleFactor(390), 1.0);
      expect(AppTypography.widthScaleFactor(768), greaterThan(1.0));

      final compactTheme = AppTypography.textTheme(
        Colors.black,
        logicalWidth: 320,
      );
      final expandedTheme = AppTypography.textTheme(
        Colors.black,
        logicalWidth: 768,
      );
      expect(
        compactTheme.headlineLarge!.fontSize!,
        lessThan(expandedTheme.headlineLarge!.fontSize!),
      );
    });
  });

  group('Phase 3 — Category Safe Delete & Archive Dialogs', () {
    testWidgets(
      'Deleting unused custom category prompts exact confirmation and in-use offers Archive without deleting transactions',
      (WidgetTester tester) async {
        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-cat',
          initialized: true,
          hasLoadedOnce: true,
          categories: const <ExpenseCategory>[
            ExpenseCategory(id: 'food', name: 'Food', type: 'expense'),
            ExpenseCategory(
              id: 'custom-unused',
              name: 'Unused Tag',
              type: 'expense',
            ),
            ExpenseCategory(
              id: 'custom-used',
              name: 'Subscriptions',
              type: 'expense',
            ),
          ],
          transactions: <ExpenseTransaction>[
            ExpenseTransaction(
              id: 't1',
              type: TransactionType.expense,
              title: 'Streaming',
              amountMinor: 49900,
              categoryId: 'custom-used',
              categoryName: 'Subscriptions',
              occurredAt: DateTime(2026, 11, 5),
            ),
          ],
        );
        final controller = _TestExpenseDataController(seeded);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(() => controller),
            ],
            child: const MaterialApp(home: CategoriesScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Unused category shows exact message.
        await tester.drag(find.text('Unused Tag'), const Offset(-450, 0));
        await tester.pumpAndSettle();
        expect(
          find.text('Are you sure you want to delete this category?'),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // In-use category -> 3 options dialog -> Archive without touching transactions.
        await tester.drag(find.text('Subscriptions'), const Offset(-450, 0));
        await tester.pumpAndSettle();
        expect(find.text('Category Is In Use'), findsOneWidget);
        await tester.tap(find.byKey(const Key('cat-inuse-archive-btn')));
        await tester.pumpAndSettle();

        expect(controller.archiveCalls, 1);
        expect(controller.state.transactions.length, 1);
        expect(
          controller.state.categories
              .firstWhere((ExpenseCategory c) => c.id == 'custom-used')
              .isActive,
          isFalse,
        );
      },
    );
  });

  group('Phase 4 — Single-Page Financial Summary PDF Report', () {
    test(
      'SinglePagePdfService builds valid single-page & empty PDFs',
      () async {
        final ExpenseDataState richState = ExpenseDataState(
          spreadsheetId: 'sheet-pdf',
          initialized: true,
          hasLoadedOnce: true,
          accountName: 'Google Account Name',
          settings: const <String, String>{
            'profile_name': 'Deepak K',
            'salaryMinor': '6000000',
            'monthlyBudgetMinor': '2500000',
            'currency': 'INR',
            'setupMonth': '2026-01',
          },
          categories: const <ExpenseCategory>[
            ExpenseCategory(id: 'food', name: 'Food & Dining', type: 'expense'),
            ExpenseCategory(id: 'rent', name: 'Rent', type: 'expense'),
            ExpenseCategory(id: 'bonus', name: 'Freelance', type: 'income'),
          ],
          transactions: <ExpenseTransaction>[
            for (int i = 0; i < 45; i++)
              ExpenseTransaction(
                id: 'e-$i',
                type: TransactionType.expense,
                title: 'Expense Row ${i + 1}',
                amountMinor: 15000 + (i * 100),
                categoryId: i.isEven ? 'food' : 'rent',
                categoryName: i.isEven ? 'Food & Dining' : 'Rent',
                occurredAt: DateTime(2026, 11, (i % 28) + 1),
              ),
            ExpenseTransaction(
              id: 'inc-1',
              type: TransactionType.income,
              title: 'Design Bonus',
              amountMinor: 1000000,
              categoryId: 'bonus',
              categoryName: 'Freelance',
              occurredAt: DateTime(2026, 11, 12),
            ),
          ],
        );

        final SinglePagePdfService pdfService = SinglePagePdfService();
        final SinglePagePdfData complete = SinglePagePdfService.prepare(
          data: richState,
          period: PdfSummaryPeriod.selectMonthYear,
          selectedYear: 2026,
          selectedMonth: 11,
          now: DateTime(2026, 11, 30, 18, 0),
        );
        expect(complete.profileName, 'Deepak K');
        expect(complete.totalIncomeMinor, 1000000);
        expect(complete.totalTransactions, 46);
        expect(complete.expenseCount, 45);
        expect(complete.displayedTransactions.length, 45);
        expect(complete.isPartialTransactionList, isFalse);

        final Uint8List pdfBytes = await pdfService.buildSinglePageSummaryPdf(
          complete,
        );
        expect(pdfBytes.length, greaterThan(1000));
        expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
        final RegExpMatch? pageMatch = RegExp(
          r'/Type\s*/Pages\b[^>]*?/Count\s+(\d+)',
        ).firstMatch(String.fromCharCodes(pdfBytes));
        expect(int.tryParse(pageMatch?.group(1) ?? '') ?? 0, greaterThan(1));

        // Empty month renders safely without divide-by-zero errors.
        final SinglePagePdfData emptyMonth = SinglePagePdfService.prepare(
          data: richState,
          period: PdfSummaryPeriod.selectMonthYear,
          selectedYear: 2026,
          selectedMonth: 4,
        );
        expect(emptyMonth.totalTransactions, 0);
        final Uint8List emptyPdf = await pdfService.buildSinglePageSummaryPdf(
          emptyMonth,
        );
        expect(String.fromCharCodes(emptyPdf.take(4)), '%PDF');
      },
    );

    testWidgets(
      'MonthlyReportScreen renders controls across 320dp viewport at 1.3 text scale',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-ui',
          initialized: true,
          hasLoadedOnce: true,
          settings: <String, String>{'profile_name': 'Deepak'},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              expenseDataProvider.overrideWith(
                () => _TestExpenseDataController(seeded),
              ),
            ],
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
                child: MonthlyReportScreen(initialYear: 2026, initialMonth: 11),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('report-period-selector')), findsOneWidget);
        expect(find.byKey(const Key('report-month-selector')), findsOneWidget);
        expect(find.byKey(const Key('report-year-selector')), findsOneWidget);

        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('report-preview-btn')), findsOneWidget);
        expect(find.byKey(const Key('report-download-btn')), findsOneWidget);
        expect(find.byKey(const Key('report-share-btn')), findsOneWidget);
        expect(find.text('Profile: Deepak'), findsOneWidget);
      },
    );
  });

  group('Phase 5 & 6 — Settings Search & Redesigned Notification Center', () {
    testWidgets(
      'SettingsScreen search filters to Reports cleanly and clears back to all sections',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        const ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-s',
          initialized: true,
          hasLoadedOnce: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              autoPromptFirstTimeNotificationsProvider.overrideWithValue(false),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(
                _NoopNotificationBackend(),
              ),
              expenseDataProvider.overrideWith(
                () => _TestExpenseDataController(seeded),
              ),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('settings-search-field')),
          'PDF',
        );
        await tester.pumpAndSettle();
        expect(find.text('Export Financial Summary PDF'), findsOneWidget);
        expect(find.text('Expense Management'), findsNothing);

        await tester.enterText(
          find.byKey(const Key('settings-search-field')),
          '',
        );
        await tester.pumpAndSettle();
        expect(find.text('Expense Management'), findsOneWidget);
      },
    );

    testWidgets(
      'NotificationCenter groups items, marks all read, and confirms clear history with no Weekly Summary',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        late ProviderContainer container;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(
                _NoopNotificationBackend(),
              ),
            ],
            child: Consumer(
              builder: (BuildContext context, WidgetRef ref, Widget? _) {
                container = ProviderScope.containerOf(context);
                return const MaterialApp(home: NotificationsScreen());
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Weekly summary is completely removed.
        expect(find.textContaining('Weekly summary'), findsNothing);
        await tester.dragUntilVisible(
          find.text("You're all caught up!"),
          find.byType(ListView).first,
          const Offset(0, -300),
        );
        expect(find.text("You're all caught up!"), findsOneWidget);

        // Add notifications across categories.
        await container
            .read(notificationCenterProvider.notifier)
            .addNotification(
              category: AppNotificationCategory.expenseReminders,
              title: 'Dinner check-in',
              body: 'Remember to log evening expenses.',
            );
        await container
            .read(notificationCenterProvider.notifier)
            .addNotification(
              category: AppNotificationCategory.accountSyncUpdates,
              title: 'Google Sheets synced',
              body: 'Latest rows loaded.',
            );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('notif-unread-badge')), findsOneWidget);
        expect(find.text('2 new'), findsOneWidget);

        // Mark all read clears unread count badge.
        await tester.tap(find.byKey(const Key('notif-mark-all-read-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('notif-unread-badge')), findsNothing);

        // Clear history requires confirmation dialog -> Confirm -> shows empty state.
        await tester.ensureVisible(
          find.byKey(const Key('notif-clear-history-btn')),
        );
        await tester.tap(find.byKey(const Key('notif-clear-history-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Clear notification history?'), findsOneWidget);
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        await tester.dragUntilVisible(
          find.text("You're all caught up!"),
          find.byType(ListView).first,
          const Offset(0, -300),
        );
        expect(find.text("You're all caught up!"), findsOneWidget);
      },
    );
  });
}
