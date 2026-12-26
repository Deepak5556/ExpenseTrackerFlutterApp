import 'dart:io';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/core/utils/sound_effects.dart';
import 'package:expense_journal_budget/features/analytics/presentation/paid_by_for_detail_screen.dart';
import 'package:expense_journal_budget/features/analytics/presentation/widgets/paid_by_for_summary_card.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/expenses/presentation/add_transaction_screen.dart';
import 'package:expense_journal_budget/features/settings/appearance_preferences_controller.dart';
import 'package:expense_journal_budget/features/settings/notification_settings_controller.dart';
import 'package:expense_journal_budget/features/settings/presentation/appearance_settings_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/categories_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/notification_settings_section.dart';
import 'package:expense_journal_budget/features/splits/presentation/person_split_detail_screen.dart';
import 'package:expense_journal_budget/features/splits/presentation/repayment_detail_screen.dart';
import 'package:expense_journal_budget/features/splits/presentation/splits_settlements_screen.dart';
import 'package:expense_journal_budget/features/transactions/presentation/transaction_detail_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/person_model.dart';
import 'package:expense_journal_budget/models/repayment_model.dart';
import 'package:expense_journal_budget/models/repayment_payment_model.dart';
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/repositories/notification_settings_repository.dart';
import 'package:expense_journal_budget/repositories/reminder_message_repository.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';
import 'package:expense_journal_budget/services/notification_service.dart';
import 'package:expense_journal_budget/services/reminder_scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class _InMemoryRepaymentController extends ExpenseDataController {
  _InMemoryRepaymentController(this._initial, {this.failDelete = false});

  final ExpenseDataState _initial;
  final bool failDelete;

  @override
  ExpenseDataState build() {
    super.build();
    return _initial;
  }

  @override
  Future<void> initialize({bool forceRefresh = false}) async {}

  @override
  Future<void> refresh({bool force = false}) async {}

  @override
  Future<void> deleteTransaction(String id) async {
    if (failDelete) throw StateError('Network delete error');
    final Set<String> removedRepIds = state.repayments
        .where((RepaymentModel r) => r.sourceIncomeTransactionId == id)
        .map((RepaymentModel r) => r.repaymentId)
        .toSet();
    state = state.copyWith(
      transactions: state.transactions
          .where((ExpenseTransaction t) => t.id != id)
          .toList(growable: false),
      repayments: state.repayments
          .where((RepaymentModel r) => r.sourceIncomeTransactionId != id)
          .toList(growable: false),
      repaymentPayments: state.repaymentPayments
          .where(
            (RepaymentPaymentModel p) => !removedRepIds.contains(p.repaymentId),
          )
          .toList(growable: false),
    );
  }

  @override
  Future<void> deleteCategory(String categoryId) async {
    if (failDelete) throw StateError('Category delete failed');
    state = state.copyWith(
      categories: state.categories
          .where((ExpenseCategory c) => c.id != categoryId)
          .toList(growable: false),
    );
  }
}

class _FakeAudioBackend implements NotificationBackend {
  final List<AppNotificationSound> syncedChannels = <AppNotificationSound>[];
  final List<(ReminderSlot, AppNotificationSound)> scheduled =
      <(ReminderSlot, AppNotificationSound)>[];

  @override
  String get currentTimezoneName => 'Asia/Kolkata';

  @override
  Future<void> cancelNotification(int id) async {}

  @override
  Future<List<int>> getPendingNotificationIds() async => const <int>[];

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
    syncedChannels.add(activeSound);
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
    scheduled.add((slot, sound));
  }
}

class _StubRepo extends ExpenseRepository {
  _StubRepo() : super(auth: GoogleAuthService());
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
    tzdata.initializeTimeZones();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    SoundEffects.debugOnPlayAsset = null;
    SoundEffects.debugOnDeleteVibration = null;
  });

  group('A. Income-Based Repayment Tracking & Sheets Schema', () {
    test('RepaymentModel and RepaymentPaymentModel serialize to 9-col and 8-col Sheets rows with status transitions', () {
      const RepaymentModel rep = RepaymentModel(
        repaymentId: 'rep-inc-1',
        sourceIncomeTransactionId: 'inc-1',
        personId: 'p-a',
        originalAmountMinor: 20000,
        returnedAmountMinor: 0,
        remainingAmountMinor: 20000,
        status: RepaymentStatus.pending,
        createdAt: '2026-12-20T10:00:00Z',
        updatedAt: '2026-12-20T10:00:00Z',
      );
      expect(repaymentHeaders.length, 9);
      final List<Object?> repRow = rep.toSheetRow();
      expect(repRow.length, 9);
      final RepaymentModel decodedRep = RepaymentModel.fromSheetRow(repRow);
      expect(decodedRep.status, RepaymentStatus.pending);
      expect(decodedRep.remainingAmountMinor, 20000);

      final RepaymentModel partial = decodedRep.recalculated(
        returnedTotalMinor: 10000,
      );
      expect(partial.status, RepaymentStatus.partiallyPaid);
      expect(partial.remainingAmountMinor, 10000);

      final RepaymentModel paid = partial.recalculated(
        returnedTotalMinor: 20000,
      );
      expect(paid.status, RepaymentStatus.paid);
      expect(paid.remainingAmountMinor, 0);

      final RepaymentPaymentModel pay = RepaymentPaymentModel(
        repaymentPaymentId: 'rpay-1',
        repaymentId: 'rep-inc-1',
        personId: 'p-a',
        paymentAmountMinor: 10000,
        paymentDate: DateTime(2026, 12, 22),
        paymentMethod: 'UPI',
        notes: 'First half',
        createdAt: '2026-12-22T12:00:00Z',
      );
      expect(repaymentPaymentHeaders.length, 8);
      final List<Object?> payRow = pay.toSheetRow();
      expect(payRow.length, 8);
      final RepaymentPaymentModel decodedPay =
          RepaymentPaymentModel.fromSheetRow(payRow);
      expect(decodedPay.paymentAmountMinor, 10000);
      expect(decodedPay.notes, 'First half');
    });

    test('Controller handles Pending -> Partially Paid -> Paid -> Edit -> Delete and validation safely', () async {
      final DateTime d0 = DateTime(2026, 12, 20);
      final ExpenseTransaction sourceInc = ExpenseTransaction(
        id: 'inc-200',
        type: TransactionType.income,
        title: 'Emergency cash from Person A',
        amountMinor: 20000,
        categoryId: 'other-income',
        categoryName: 'Other income',
        occurredAt: d0,
        incomeFrom: 'Person A',
        incomeById: 'p-a',
        receivedById: PersonModel.selfId,
        incomeRelationshipType: IncomeRelationshipType.repayable,
      );

      final ProviderContainer container = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
          expenseRepositoryProvider.overrideWithValue(_StubRepo()),
          expenseDataProvider.overrideWith(
            () => _InMemoryRepaymentController(
              ExpenseDataState(
                initialized: true,
                hasLoadedOnce: true,
                people: const <PersonModel>[
                  PersonModel(id: 'p-a', name: 'Person A'),
                ],
                transactions: <ExpenseTransaction>[sourceInc],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ExpenseDataController ctrl = container.read(
        expenseDataProvider.notifier,
      );

      // Ordinary income must NOT create repayment
      await ctrl.syncLinkedRepaymentForIncome(
        incomeTransaction: sourceInc,
        isRepayable: false,
      );
      expect(container.read(expenseDataProvider).repayments, isEmpty);

      // Mark repayable -> Pending ₹200
      final RepaymentModel? created = await ctrl.syncLinkedRepaymentForIncome(
        incomeTransaction: sourceInc,
        isRepayable: true,
      );
      expect(created, isNotNull);
      expect(created!.status, RepaymentStatus.pending);
      expect(created.remainingAmountMinor, 20000);

      // Reject invalid zero/negative/exceeding payments
      await expectLater(
        () => ctrl.recordRepaymentPayment(
          repaymentId: created.repaymentId,
          amountMinor: 0,
          paymentDate: d0,
        ),
        throwsFormatException,
      );
      await expectLater(
        () => ctrl.recordRepaymentPayment(
          repaymentId: created.repaymentId,
          amountMinor: 25000,
          paymentDate: d0,
        ),
        throwsFormatException,
      );

      // Return ₹100 -> Partially Paid
      final RepaymentPaymentModel p1 = await ctrl.recordRepaymentPayment(
        repaymentId: created.repaymentId,
        amountMinor: 10000,
        paymentDate: DateTime(2026, 12, 21),
        paymentMethod: 'UPI',
      );
      expect(
        container.read(expenseDataProvider).repayments.single.status,
        RepaymentStatus.partiallyPaid,
      );
      expect(
        container
            .read(expenseDataProvider)
            .repayments
            .single
            .remainingAmountMinor,
        10000,
      );

      // Return remaining ₹100 -> Paid
      await ctrl.recordRepaymentPayment(
        repaymentId: created.repaymentId,
        amountMinor: 10000,
        paymentDate: DateTime(2026, 12, 22),
        paymentMethod: 'Cash',
      );
      expect(
        container.read(expenseDataProvider).repayments.single.status,
        RepaymentStatus.paid,
      );
      expect(
        container
            .read(expenseDataProvider)
            .repayments
            .single
            .remainingAmountMinor,
        0,
      );

      // Original income stays ₹200 untouched!
      expect(
        container.read(expenseDataProvider).transactions.single.amountMinor,
        20000,
      );

      // Edit first payment down to ₹50 -> reverts to Partially Paid with ₹50 remaining
      await ctrl.updateRepaymentPayment(p1.copyWith(paymentAmountMinor: 5000));
      expect(
        container.read(expenseDataProvider).repayments.single.status,
        RepaymentStatus.partiallyPaid,
      );
      expect(
        container
            .read(expenseDataProvider)
            .repayments
            .single
            .remainingAmountMinor,
        5000,
      );

      // Delete repayment preserves source income transaction
      await ctrl.deleteRepayment(created.repaymentId);
      expect(container.read(expenseDataProvider).repayments, isEmpty);
      expect(container.read(expenseDataProvider).repaymentPayments, isEmpty);
      expect(container.read(expenseDataProvider).transactions.length, 1);
    });

    testWidgets(
      'Unified You Owe settlement, RepaymentDetailScreen Return Payment flow, and PersonSplitDetailScreen separated sections work cleanly',
      (WidgetTester tester) async {
        final ExpenseTransaction sourceInc = ExpenseTransaction(
          id: 'inc-ui-1',
          type: TransactionType.income,
          title: 'Cash Loan',
          amountMinor: 20000,
          categoryId: 'other-income',
          categoryName: 'Other income',
          occurredAt: DateTime(2026, 12, 20),
          incomeFrom: 'Adithyan',
          incomeById: 'p-adi',
          receivedById: PersonModel.selfId,
          incomeRelationshipType: IncomeRelationshipType.repayable,
        );
        const RepaymentModel rep = RepaymentModel(
          repaymentId: 'rep-inc-ui-1',
          sourceIncomeTransactionId: 'inc-ui-1',
          personId: 'p-adi',
          originalAmountMinor: 20000,
          returnedAmountMinor: 0,
          remainingAmountMinor: 20000,
          status: RepaymentStatus.pending,
          createdAt: '2026-12-20T10:00:00Z',
          updatedAt: '2026-12-20T10:00:00Z',
        );

        final ExpenseDataState seeded = ExpenseDataState(
          initialized: true,
          hasLoadedOnce: true,
          people: const <PersonModel>[
            PersonModel(id: 'p-adi', name: 'Adithyan'),
          ],
          transactions: <ExpenseTransaction>[sourceInc],
          repayments: const <RepaymentModel>[rep],
          categories: defaultExpenseCategories,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _InMemoryRepaymentController(seeded),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const AddTransactionScreen(initialType: 'income'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _InMemoryRepaymentController(seeded),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const SplitsSettlementsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Money to Return'), findsNothing);
        expect(find.byKey(const Key('splits-total-you-owe')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('splits-total-you-owe')),
            matching: find.text('₹200'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('splits-person-card-p-adi')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('splits-person-card-p-adi')),
            matching: find.text('You owe ₹200'),
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _InMemoryRepaymentController(seeded),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const RepaymentDetailScreen(repaymentId: 'rep-inc-ui-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('repayment-return-payment-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('return-payment-amount-field')),
          '100',
        );
        await tester.tap(find.byKey(const Key('return-payment-submit-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Partially Paid'), findsWidgets);
        expect(find.text('₹100'), findsWidgets);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _InMemoryRepaymentController(seeded),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const PersonSplitDetailScreen(personId: 'p-adi'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('You owe Adithyan ₹200'), findsOneWidget);
        expect(find.text('SHARED & REPAYABLE HISTORY'), findsOneWidget);
        expect(find.text('Cash Loan'), findsNWidgets(2));
      },
    );
  });

  group('B. Analytics — Paid By & Paid For Top-3 Preview & View More', () {
    testWidgets(
      'PaidByForSummaryCard caps initial preview at top 3 people and PaidByForDetailScreen searches & sorts full list',
      (WidgetTester tester) async {
        final List<ExpenseTransaction> txs = <ExpenseTransaction>[
          for (int i = 1; i <= 5; i++)
            ExpenseTransaction(
              id: 'pbf-$i',
              type: TransactionType.expense,
              title: 'Expense $i',
              amountMinor: i * 10000,
              categoryId: 'food',
              categoryName: 'Food',
              occurredAt: DateTime(2026, 12, i),
              paidBy: 'Payer$i',
              paidFor: 'Beneficiary$i',
            ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: buildLightTheme(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: PaidByForSummaryCard(transactions: txs, currency: 'INR'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Top 3 visible (Payer5=500, Payer4=400, Payer3=300); Payer2 & Payer1 excluded from preview
        expect(find.byKey(const Key('paid-by-row-Payer5')), findsOneWidget);
        expect(find.byKey(const Key('paid-by-row-Payer3')), findsOneWidget);
        expect(find.byKey(const Key('paid-by-row-Payer2')), findsNothing);
        expect(find.byKey(const Key('paid-by-view-more-btn')), findsOneWidget);
        expect(find.byKey(const Key('paid-for-view-more-btn')), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _InMemoryRepaymentController(
                  ExpenseDataState(
                    initialized: true,
                    hasLoadedOnce: true,
                    transactions: txs,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const PaidByForDetailScreen(isPaidBy: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('paid-detail-row-Payer1')), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('paid-detail-search-field')),
          'Payer2',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('paid-detail-row-Payer2')), findsOneWidget);
        expect(find.byKey(const Key('paid-detail-row-Payer5')), findsNothing);
      },
    );
  });

  group('C. Android Recents Duplicate Guard & Resume Freeze Protection', () {
    test('MainActivity.kt guards !isTaskRoot launcher launches, AndroidManifest preserves singleTask, and app.dart debounces resume checks', () {
      final String mainActivity = File(
        'android/app/src/main/kotlin/com/app/tracker/expense_journal_budget/MainActivity.kt',
      ).readAsStringSync();
      expect(mainActivity, contains('!isTaskRoot'));
      expect(mainActivity, contains('Intent.CATEGORY_LAUNCHER'));
      expect(mainActivity, contains('super.onCreate(null)'));
      expect(mainActivity, contains('override fun onNewIntent'));

      final String appDart = File('lib/app.dart').readAsStringSync();
      expect(appDart, contains('_inFlightResume'));
      expect(appDart, contains('Duration(seconds: 5)'));
    });
  });

  group('D. Five Built-In Notification Sounds & Persistence', () {
    test('All 5 built-in notification WAV assets + delete_feedback.wav exist in assets & Android res/raw cleanly', () {
      final String keepXml = File('android/app/src/main/res/raw/keep.xml')
          .readAsStringSync();
      expect(keepXml, contains('@raw/*'));

      for (final AppNotificationSound s in AppNotificationSound.values) {
        expect(File(s.assetPath).existsSync(), isTrue);
        expect(
          File('android/app/src/main/res/raw/${s.rawResourceName}.wav')
              .existsSync(),
          isTrue,
        );
      }
      expect(File('assets/sounds/delete_feedback.wav').existsSync(), isTrue);
    });

    test('Selected sound persists in NotificationSettingsRepository and syncs channels via ReminderScheduler', () async {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final NotificationSettingsRepository repo =
          NotificationSettingsRepository(prefs: prefs);
      final NotificationPreferences loaded = await repo.load(
        fallbackNow: DateTime(2026, 12, 26),
      );
      expect(loaded.selectedSound, AppNotificationSound.cashChime);

      final _FakeAudioBackend backend = _FakeAudioBackend();
      final ReminderScheduler scheduler = ReminderScheduler(backend: backend);
      final NotificationPreferences updated = loaded.copyWith(
        masterEnabled: true,
        selectedSound: AppNotificationSound.coinDrop,
      );
      await repo.save(updated, now: DateTime(2026, 12, 26));

      final NotificationPreferences afterRestart = await repo.load(
        fallbackNow: DateTime(2026, 12, 26),
      );
      expect(afterRestart.selectedSound, AppNotificationSound.coinDrop);

      await scheduler.reschedule(
        prefs: afterRestart,
        nowLocal: DateTime(2026, 12, 26, 7, 0),
        permissionGrantedOverride: true,
      );
      expect(backend.syncedChannels, contains(AppNotificationSound.coinDrop));
      expect(backend.scheduled.first.$2, AppNotificationSound.coinDrop);
    });

    testWidgets(
      'NotificationSettingsSection renders all 5 sounds with preview playback and selection',
      (WidgetTester tester) async {
        final List<String> previewed = <String>[];
        SoundEffects.debugOnPlayAsset = (String path, String category) async {
          previewed.add('$category:$path');
        };
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final _FakeAudioBackend backend = _FakeAudioBackend();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              notificationBackendProvider.overrideWithValue(backend),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const Scaffold(
                body: SingleChildScrollView(
                  child: NotificationSettingsSection(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final AppNotificationSound s in AppNotificationSound.values) {
          expect(find.byKey(Key('notif-sound-option-${s.id}')), findsOneWidget);
          expect(
            find.byKey(Key('notif-sound-preview-${s.id}')),
            findsOneWidget,
          );
        }

        await tester.ensureVisible(
          find.byKey(const Key('notif-sound-preview-soft_bell')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('notif-sound-preview-soft_bell')),
        );
        await tester.pump();
        expect(previewed, <String>['notification:assets/sounds/soft_bell.wav']);

        await tester.ensureVisible(
          find.byKey(const Key('notif-sound-option-digital_tink')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('notif-sound-option-digital_tink')),
        );
        await tester.pumpAndSettle();
        expect(
          prefs.getString(NotificationSettingsRepository.keySelectedSound),
          'digital_tink',
        );
      },
    );
  });

  group('E. Delete Sound & Vibration Feedback & Failure Safety', () {
    test('AppearancePreferencesController persists delete sound & vibration toggles across restarts', () async {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final ProviderContainer c1 = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
          notificationSharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(c1.dispose);
      expect(c1.read(appearancePreferencesProvider).deleteSoundEnabled, isTrue);
      expect(
        c1.read(appearancePreferencesProvider).deleteVibrationEnabled,
        isTrue,
      );

      await c1
          .read(appearancePreferencesProvider.notifier)
          .setDeleteSoundEnabled(false);
      await c1
          .read(appearancePreferencesProvider.notifier)
          .setDeleteVibrationEnabled(false);

      final ProviderContainer c2 = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
          notificationSharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(c2.dispose);
      expect(
        c2.read(appearancePreferencesProvider).deleteSoundEnabled,
        isFalse,
      );
      expect(
        c2.read(appearancePreferencesProvider).deleteVibrationEnabled,
        isFalse,
      );
    });

    testWidgets(
      'AppearanceSettingsScreen renders Delete Sound & Vibration switches',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const AppearanceSettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('delete-sound-switch')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('delete-sound-switch')), findsOneWidget);
        expect(
          find.byKey(const Key('delete-vibration-switch')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Delete feedback plays ONLY on confirmed successful deletion, never on cancel or failure',
      (WidgetTester tester) async {
        int deleteSoundCount = 0;
        int deleteVibrationCount = 0;
        SoundEffects.debugOnPlayAsset = (String path, String _) async {
          if (path.endsWith('delete_feedback.wav')) deleteSoundCount++;
        };
        SoundEffects.debugOnDeleteVibration = () async {
          deleteVibrationCount++;
        };

        final ExpenseTransaction tx = ExpenseTransaction(
          id: 'tx-del-1',
          type: TransactionType.expense,
          title: 'Lunch',
          amountMinor: 25000,
          categoryId: 'food',
          categoryName: 'Food',
          occurredAt: DateTime(2026, 12, 20),
        );
        final ExpenseDataState seeded = ExpenseDataState(
          initialized: true,
          hasLoadedOnce: true,
          spreadsheetId: 'sheet-test-1',
          transactions: <ExpenseTransaction>[tx],
          categories: defaultExpenseCategories,
        );

        // 1. Failing delete must NOT trigger sound or vibration
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _InMemoryRepaymentController(seeded, failDelete: true),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const TransactionDetailScreen(transactionId: 'tx-del-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
        await tester.pumpAndSettle();
        // Cancel -> no feedback
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(deleteSoundCount, 0);
        expect(deleteVibrationCount, 0);

        // Confirm failing delete -> no feedback
        await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(deleteSoundCount, 0);
        expect(deleteVibrationCount, 0);

        // 2. Successful category delete triggers sound + vibration once
        final ExpenseDataState catSeeded = seeded.copyWith(
          categories: <ExpenseCategory>[
            ...defaultExpenseCategories,
            const ExpenseCategory(
              id: 'custom-empty',
              name: 'Spare',
              type: 'expense',
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('cat-delete-feedback-scope'),
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              expenseDataProvider.overrideWith(
                () => _InMemoryRepaymentController(catSeeded),
              ),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const CategoriesScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.dragUntilVisible(
          find.byTooltip('Delete category'),
          find.byType(ListView).first,
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Delete category'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();

        expect(deleteSoundCount, 1);
        expect(deleteVibrationCount, 1);
      },
    );
  });
}
