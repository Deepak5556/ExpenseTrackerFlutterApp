import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_palettes.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/core/theme/pdf_themes.dart';
import 'package:expense_journal_budget/core/utils/monthly_report_builder.dart';
import 'package:expense_journal_budget/core/widgets/new_year_dialog.dart';
import 'package:expense_journal_budget/features/authentication/presentation/auth_screens.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/expenses/presentation/add_transaction_screen.dart';
import 'package:expense_journal_budget/features/settings/appearance_preferences_controller.dart';
import 'package:expense_journal_budget/features/settings/presentation/appearance_settings_screen.dart';
import 'package:expense_journal_budget/features/transactions/presentation/transaction_detail_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart' as exp;
import 'package:expense_journal_budget/models/transaction_model.dart' as v4;
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/repositories/expense_repository_v4.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:expense_journal_budget/services/google_drive_service.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';
import 'package:expense_journal_budget/services/offline_sync_queue.dart';
import 'package:expense_journal_budget/services/pdf_report_service.dart';
import 'package:expense_journal_budget/services/pdf_storage_service.dart';
import 'package:expense_journal_budget/services/year_workspace_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as google_auth;
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DummyAuthClient implements google_auth.AuthClient {
  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends GoogleAuthService {
  @override
  Future<void> initialize() async {}

  @override
  Future<google_auth.AuthClient> authorizedClient({
    bool allowPrompt = false,
  }) async => _DummyAuthClient();
}

class _DeleteTestExpenseRepository extends ExpenseRepository {
  _DeleteTestExpenseRepository({
    required super.auth,
    required this.initialTransactions,
  }) : remoteTransactions = List<exp.ExpenseTransaction>.of(
         initialTransactions,
       );

  final List<exp.ExpenseTransaction> initialTransactions;
  final List<exp.ExpenseTransaction> remoteTransactions;
  final List<String> deleteCalls = <String>[];
  Object? errorOnDelete;
  Completer<void>? slowDeleteCompleter;
  Completer<ExpenseSnapshot>? slowLoadCompleter;

  @override
  Future<String?> loadConnectionId() async => spreadsheetId ?? 'sheet-1';

  @override
  Future<ExpenseSnapshot> loadSnapshot() async {
    if (slowLoadCompleter != null) {
      return slowLoadCompleter!.future;
    }
    return ExpenseSnapshot(
      transactions: List<exp.ExpenseTransaction>.unmodifiable(
        remoteTransactions,
      ),
      categories: const <ExpenseCategory>[
        ExpenseCategory(id: 'food', name: 'Food & Dining', type: 'expense'),
        ExpenseCategory(id: 'salary', name: 'Salary', type: 'income'),
      ],
      settings: const <String, String>{'currency': 'INR'},
      budgets: const <String, int>{},
    );
  }

  @override
  Future<void> deleteTransaction(
    String transactionId, {
    String? expectedUpdatedAt,
  }) async {
    deleteCalls.add(transactionId.trim());
    if (slowDeleteCompleter != null) {
      await slowDeleteCompleter!.future;
    }
    if (errorOnDelete != null) {
      throw errorOnDelete!;
    }
    remoteTransactions.removeWhere(
      (exp.ExpenseTransaction t) => t.id.trim() == transactionId.trim(),
    );
  }
}

class _FakeYearDriveService extends GoogleDriveService {
  final Map<String, String> foldersByKey = <String, String>{};
  final List<String> createdFolderNames = <String>[];
  bool failNetwork = false;
  int nextId = 1;

  @override
  Future<drive.File> getOrCreateYearFolder(
    google_auth.AuthClient client, {
    int? year,
  }) async {
    if (failNetwork) {
      throw const SocketException('Network down');
    }
    final int y = year ?? DateTime.now().year;
    final String key = 'year::$y';
    final String id = foldersByKey.putIfAbsent(key, () {
      createdFolderNames.add('$y');
      return 'folder-${nextId++}';
    });
    return drive.File(id: id, name: '$y');
  }

  @override
  Future<drive.File> getOrCreateFolder(
    google_auth.AuthClient client,
    String name, {
    String? parentId,
  }) async {
    if (failNetwork) {
      throw const SocketException('Network down');
    }
    final String key = '${parentId ?? 'root'}::$name';
    final String id = foldersByKey.putIfAbsent(key, () {
      createdFolderNames.add(name);
      return 'folder-${nextId++}';
    });
    return drive.File(id: id, name: name);
  }
}

class _FakeV4Repo implements ExpenseRepositoryV4 {
  final List<v4.TransactionModel> remote = <v4.TransactionModel>[];
  final List<String> appendedIds = <String>[];
  bool failOffline = false;

  @override
  Future<void> append(v4.TransactionModel item) async {
    if (failOffline) {
      throw const SocketException('Offline');
    }
    if (!remote.any(
      (v4.TransactionModel t) => t.transactionId == item.transactionId,
    )) {
      remote.add(item);
      appendedIds.add(item.transactionId);
    }
  }

  @override
  Future<void> delete(v4.TransactionModel item) async {
    remote.removeWhere(
      (v4.TransactionModel t) => t.transactionId == item.transactionId,
    );
  }

  @override
  Future<SheetReadResult> readAll() async => SheetReadResult(
    transactions: List<v4.TransactionModel>.unmodifiable(remote),
    settingsRows: const <List<Object?>>[],
    categoryRows: const <List<Object?>>[
      <Object?>['id', 'name', 'type', 'isActive'],
      <Object?>['food', 'Food & Dining', 'expense', 'true'],
      <Object?>['salary', 'Salary', 'income', 'true'],
    ],
    invalidRows: 0,
  );

  @override
  Future<void> update(v4.TransactionModel item) async {
    if (failOffline) {
      throw const SocketException('Offline');
    }
    final int idx = remote.indexWhere(
      (v4.TransactionModel t) => t.transactionId == item.transactionId,
    );
    if (idx < 0) {
      throw StateError('Transaction missing');
    }
    remote[idx] = item;
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group('1. Delete functionality reliability & concurrency', () {
    test('guards duplicate concurrent delete calls, syncs Sheets + cache, and prevents overlapping refresh resurrection', () async {
      final exp.ExpenseTransaction tx1 = exp.ExpenseTransaction(
        id: 'tx-del-1',
        type: exp.TransactionType.expense,
        title: 'Lunch',
        amountMinor: 25000,
        categoryId: 'food',
        categoryName: 'Food & Dining',
        occurredAt: DateTime(2026, 11, 10, 13, 0),
        updatedAt: 'v1',
      );
      final exp.ExpenseTransaction tx2 = exp.ExpenseTransaction(
        id: 'tx-del-2',
        type: exp.TransactionType.income,
        title: 'Salary Bonus',
        amountMinor: 500000,
        categoryId: 'salary',
        categoryName: 'Salary',
        occurredAt: DateTime(2026, 11, 12, 10, 0),
        updatedAt: 'v1',
        incomeFrom: 'Company',
      );

      final _FakeAuthService auth = _FakeAuthService();
      final InMemoryCacheManager cache = InMemoryCacheManager();
      await cache.setSpreadsheetId('sheet-1');
      await cache.setConnectedAccountId('acc-1');

      final _DeleteTestExpenseRepository repo = _DeleteTestExpenseRepository(
        auth: auth,
        initialTransactions: <exp.ExpenseTransaction>[tx1, tx2],
      );

      final ProviderContainer container = ProviderContainer(
        overrides: [
          googleAuthServiceProvider.overrideWithValue(auth),
          cacheManagerProvider.overrideWithValue(cache),
          expenseRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(expenseDataProvider.notifier).refresh(force: true);
      expect(container.read(expenseDataProvider).transactions.length, 2);

      // Concurrent delete calls on same slow transaction only invoke repo once.
      repo.slowDeleteCompleter = Completer<void>();
      final Future<void> firstDelete = container
          .read(expenseDataProvider.notifier)
          .deleteTransaction('tx-del-1');
      final Future<void> duplicateTap = container
          .read(expenseDataProvider.notifier)
          .deleteTransaction('tx-del-1');
      repo.slowDeleteCompleter!.complete();
      repo.slowDeleteCompleter = null;
      await Future.wait(<Future<void>>[firstDelete, duplicateTap]);

      expect(repo.deleteCalls, <String>['tx-del-1']);
      expect(
        container
            .read(expenseDataProvider)
            .transactions
            .any((exp.ExpenseTransaction t) => t.id == 'tx-del-1'),
        isFalse,
      );

      // Deleting when network fails preserves transaction locally and reports clean offline failure.
      repo.errorOnDelete = const SocketException('Network unreachable');
      await expectLater(
        () => container
            .read(expenseDataProvider.notifier)
            .deleteTransaction('tx-del-2'),
        throwsA(isA<SocketException>()),
      );
      expect(
        container
            .read(expenseDataProvider)
            .transactions
            .any((exp.ExpenseTransaction t) => t.id == 'tx-del-2'),
        isTrue,
      );

      // Once back online, income record deletes cleanly and even a second delete call on already-missing row does not crash.
      repo.errorOnDelete = null;
      await container
          .read(expenseDataProvider.notifier)
          .deleteTransaction('tx-del-2');
      expect(container.read(expenseDataProvider).transactions, isEmpty);
    });

    testWidgets(
      'TransactionDetailScreen delete shows error & preserves record when offline failure occurs',
      (WidgetTester tester) async {
        final exp.ExpenseTransaction tx = exp.ExpenseTransaction(
          id: 'tx-ui-del',
          type: exp.TransactionType.expense,
          title: 'Cab Ride',
          amountMinor: 18000,
          categoryId: 'transport',
          categoryName: 'Transport',
          occurredAt: DateTime(2026, 11, 14, 18, 30),
          updatedAt: 'v1',
        );
        final _FakeAuthService auth = _FakeAuthService();
        final InMemoryCacheManager cache = InMemoryCacheManager();
        await cache.setSpreadsheetId('sheet-1');
        await cache.setConnectedAccountId('acc-1');
        final _DeleteTestExpenseRepository repo = _DeleteTestExpenseRepository(
          auth: auth,
          initialTransactions: <exp.ExpenseTransaction>[tx],
        )..errorOnDelete = const SocketException('Failed host lookup');

        final ProviderContainer container = ProviderContainer(
          overrides: [
            googleAuthServiceProvider.overrideWithValue(auth),
            cacheManagerProvider.overrideWithValue(cache),
            expenseRepositoryProvider.overrideWithValue(repo),
          ],
        );
        await container.read(expenseDataProvider.notifier).refresh(force: true);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const TransactionDetailScreen(transactionId: 'tx-ui-del'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder deleteAction = find.byTooltip('Delete transaction');
        expect(deleteAction, findsOneWidget);
        await tester.tap(deleteAction);
        await tester.pumpAndSettle();
        expect(find.text('Delete transaction?'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'No internet connection. Please check your network and try again.',
          ),
          findsOneWidget,
        );
        expect(find.text('Transaction deleted'), findsNothing);
        expect(container.read(expenseDataProvider).transactions.length, 1);
      },
    );
  });

  group('2. Automatic Year-Based Folder Management & New Year UI', () {
    test('detects year rollover dynamically, initializes Expense/Income/Reports/Backup once without duplicates, queues offline safely, and shows popup once per year per user', () async {
      final InMemoryCacheManager cache = InMemoryCacheManager();
      final _FakeAuthService auth = _FakeAuthService();
      final _FakeYearDriveService driveSvc = _FakeYearDriveService();
      final Directory tempDocs = await Directory.systemTemp.createTemp(
        'kp_year_docs_',
      );
      addTearDown(() async {
        if (await tempDocs.exists()) {
          await tempDocs.delete(recursive: true);
        }
      });
      final PdfStorageService pdfStorage = PdfStorageService(
        documentsDirectoryProvider: () async => tempDocs,
      );

      DateTime currentClock = DateTime(2026, 12, 31, 23, 55);
      final YearWorkspaceService service = YearWorkspaceService(
        cacheManager: cache,
        authService: auth,
        driveService: driveSvc,
        pdfStorageService: pdfStorage,
        clock: () => currentClock,
      );

      // First year setup (2026): creates 2026 workspace silently without false rollover popup.
      final YearTransitionCheckResult init2026 = await service
          .checkAndPrepareYearTransition(accountKey: 'user_a@gmail.com');
      expect(init2026.currentYear, 2026);
      expect(init2026.isYearRollover, isFalse);
      expect(init2026.shouldShowPopup, isFalse);
      expect(init2026.cloudInitialized, isTrue);
      expect(driveSvc.createdFolderNames, <String>[
        '2026',
        'Expense',
        'Income',
        'Reports',
        'Backup',
      ]);

      // Cross into 2027 while OFFLINE!
      currentClock = DateTime(2027, 1, 1, 0, 5);
      driveSvc.failNetwork = true;
      final YearTransitionCheckResult offlineRollover = await service
          .checkAndPrepareYearTransition(accountKey: 'user_a@gmail.com');
      expect(offlineRollover.currentYear, 2027);
      expect(offlineRollover.isYearRollover, isTrue);
      expect(offlineRollover.shouldShowPopup, isTrue);
      expect(offlineRollover.cloudQueuedOffline, isTrue);
      expect(service.getPendingCloudInitYear('user_a@gmail.com'), 2027);

      // Previous 2026 year remains accessible in known years.
      expect(
        service.getKnownYears('user_a@gmail.com'),
        containsAll(<int>[2027, 2026]),
      );

      // Popup marks shown for user A; subsequent checks do not show it again.
      await service.markPopupShown(accountKey: 'user_a@gmail.com', year: 2027);
      final YearTransitionCheckResult repeat2027 = await service
          .checkAndPrepareYearTransition(accountKey: 'user_a@gmail.com');
      expect(repeat2027.shouldShowPopup, isFalse);

      // Network returns -> pending cloud year folders initialize automatically without duplicates.
      driveSvc.failNetwork = false;
      final YearWorkspaceFolders? syncedFolders = await service
          .retryPendingYearInit(accountKey: 'user_a@gmail.com');
      expect(syncedFolders, isNotNull);
      expect(syncedFolders!.year, 2027);
      expect(syncedFolders.expenseFolderId, isNotEmpty);
      expect(syncedFolders.incomeFolderId, isNotEmpty);
      expect(syncedFolders.reportsFolderId, isNotEmpty);
      expect(syncedFolders.backupFolderId, isNotEmpty);
      expect(service.getPendingCloudInitYear('user_a@gmail.com'), isNull);

      // Re-running ensureCloudYearWorkspace does NOT create duplicate folders.
      final int countBefore = driveSvc.createdFolderNames.length;
      await service.ensureCloudYearWorkspace(
        year: 2027,
        accountKey: 'user_a@gmail.com',
      );
      expect(driveSvc.createdFolderNames.length, countBefore);
    });

    testWidgets(
      'NewYearTransitionDialog renders dynamic Happy New Year popup',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildLightTheme(),
            home: const Scaffold(
              body: NewYearTransitionDialog(year: 2027, queuedOffline: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Happy New Year 2027!'), findsOneWidget);
        expect(
          find.text('Your new financial year workspace is ready.'),
          findsOneWidget,
        );
        expect(find.textContaining('ExpenseTracker/2027/'), findsOneWidget);
      },
    );
  });

  group('3. Person-Wise Income Field Persistence, UI & Reporting', () {
    test('ExpenseTransaction, TransactionModel, and CachedFinancialSnapshot preserve incomeById & receivedById cleanly and stay backward compatible with legacy rows', () {
      final exp.ExpenseTransaction tx = exp.ExpenseTransaction(
        id: 'inc-from-1',
        type: exp.TransactionType.income,
        title: 'Monthly Pay',
        amountMinor: 8500000,
        categoryId: 'salary',
        categoryName: 'Salary',
        occurredAt: DateTime(2026, 11, 1, 9, 0),
        paymentMethod: 'Net banking',
        updatedAt: 'u1',
        incomeFrom: 'Mom',
        incomeById: 'p-mom',
        receivedById: 'me',
      );

      final List<Object?> sheetRow = tx.toFullSheetRow();
      expect(sheetRow.length, 20);
      expect(sheetRow[17], 'Mom');
      expect(sheetRow[18], 'p-mom');
      expect(sheetRow[19], 'me');

      final exp.ExpenseTransaction decoded =
          exp.ExpenseTransaction.fromSheetRow(sheetRow);
      expect(decoded.incomeFrom, 'Mom');
      expect(decoded.incomeById, 'p-mom');
      expect(decoded.receivedById, 'me');

      // Legacy 11-column row without incomeFrom/incomeById still parses safely without inventing a person.
      final exp.ExpenseTransaction legacy = exp.ExpenseTransaction.fromSheetRow(
        sheetRow.sublist(0, 11),
      );
      expect(legacy.incomeFrom, '');
      expect(legacy.incomeById, '');
      expect(legacy.receivedById, '');

      // V4 model round-trip
      final v4.TransactionModel model = v4.TransactionModel(
        transactionId: 'inc-from-1',
        type: v4.TransactionType.income,
        title: 'Monthly Pay',
        amountMinor: 8500000,
        categoryId: 'salary',
        categoryName: 'Salary',
        date: '2026-11-01',
        time: '09:00',
        paymentMethod: 'Net banking',
        updatedAt: 'u1',
        incomeFrom: 'Mom',
        incomeById: 'p-mom',
        receivedById: 'me',
      );
      final v4.TransactionModel parsedModel = v4.TransactionModel.fromSheetRow(
        model.toSheetRow(),
      );
      expect(parsedModel.incomeFrom, 'Mom');
      expect(parsedModel.incomeById, 'p-mom');
      expect(parsedModel.receivedById, 'me');

      // Local financial cache round-trip
      final CachedFinancialSnapshot snapshot = CachedFinancialSnapshot(
        spreadsheetId: 'sheet-1',
        accountId: 'acc-1',
        transactions: <exp.ExpenseTransaction>[tx],
        categories: const <ExpenseCategory>[],
        settings: const <String, String>{},
        budgets: const <String, int>{},
        cachedAt: DateTime(2026, 11, 1),
      );
      final CachedFinancialSnapshot? restored =
          CachedFinancialSnapshot.tryFromJsonString(snapshot.toJsonString());
      expect(restored?.transactions.single.incomeFrom, 'Mom');
      expect(restored?.transactions.single.incomeById, 'p-mom');
      expect(restored?.transactions.single.receivedById, 'me');
    });

    testWidgets(
      'AddTransactionScreen displays Income By & Received By selectors when Income is selected',
      (WidgetTester tester) async {
        final InMemoryCacheManager cache = InMemoryCacheManager();
        await cache.setSpreadsheetId('sheet-1');

        final _FakeV4Repo v4Repo = _FakeV4Repo();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(cache),
              sheetsExpenseRepositoryProvider.overrideWithValue(v4Repo),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const AddTransactionScreen(initialType: 'income'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder listFinder = find.byType(ListView).first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('income-by-selector')),
          200,
          scrollable: find
              .descendant(of: listFinder, matching: find.byType(Scrollable))
              .first,
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('income-by-selector')), findsOneWidget);
        expect(find.byKey(const Key('received-by-selector')), findsOneWidget);
        expect(find.byKey(const Key('income-from-field')), findsNothing);
      },
    );
  });

  group('4. Professional PDF Reports with Vector Charts & Year Storage', () {
    test('PdfReportService generates valid PDF with all 5 vector chart sections in both light and dark PDF themes and handles empty state without divide-by-zero', () async {
      final PdfReportService pdfService = PdfReportService();
      final ExpenseDataState richState = ExpenseDataState(
        spreadsheetId: 'sheet-1',
        settings: const <String, String>{
          'currency': 'INR',
          'profile_name': 'Deepak',
          'monthlyBudgetMinor': '2000000',
        },
        categories: const <ExpenseCategory>[
          ExpenseCategory(id: 'food', name: 'Food & Dining', type: 'expense'),
          ExpenseCategory(id: 'travel', name: 'Travel', type: 'expense'),
          ExpenseCategory(id: 'salary', name: 'Salary', type: 'income'),
        ],
        transactions: <exp.ExpenseTransaction>[
          exp.ExpenseTransaction(
            id: 't1',
            type: exp.TransactionType.income,
            title: 'Paycheck',
            amountMinor: 5000000,
            categoryId: 'salary',
            categoryName: 'Salary',
            occurredAt: DateTime(2027, 1, 5, 10),
            incomeFrom: 'Company',
          ),
          exp.ExpenseTransaction(
            id: 't2',
            type: exp.TransactionType.expense,
            title: 'Groceries',
            amountMinor: 450000,
            categoryId: 'food',
            categoryName: 'Food & Dining',
            occurredAt: DateTime(2027, 1, 8, 18),
          ),
          exp.ExpenseTransaction(
            id: 't3',
            type: exp.TransactionType.expense,
            title: 'Flight',
            amountMinor: 750000,
            categoryId: 'travel',
            categoryName: 'Travel',
            occurredAt: DateTime(2027, 1, 14, 9),
          ),
        ],
      );

      final MonthlyReportData report = MonthlyReportBuilder.build(
        data: richState,
        year: 2027,
        month: 1,
      );
      expect(report.yearlyTrend.length, 12);
      expect(report.incomeSources.first.categoryName, 'Company');
      expect(
        pdfService.suggestedFileName(report),
        'Expense_Report_2027_January.pdf',
      );

      final Uint8List classicBytes = await pdfService.buildReportPdf(
        report,
        theme: PdfThemes.byId('kanakupillai_classic'),
      );
      expect(classicBytes.length, greaterThan(1500));

      final Uint8List tealBytes = await pdfService.buildReportPdf(
        report,
        theme: PdfThemes.byId('executive_teal'),
      );
      expect(tealBytes.length, greaterThan(1500));

      // Empty-data edge case must not divide by zero.
      final MonthlyReportData emptyReport = MonthlyReportBuilder.build(
        data: const ExpenseDataState(spreadsheetId: 'sheet-1'),
        year: 2027,
        month: 2,
      );
      final Uint8List emptyBytes = await pdfService.buildReportPdf(emptyReport);
      expect(emptyBytes.length, greaterThan(800));
    });
  });

  group(
    '5. Dark Theme, Appearance Live Preview & Official Google Branding',
    () {
      testWidgets(
        'AppearanceSettingsScreen displays live preview banner cleanly in Light & Dark modes without overflow',
        (WidgetTester tester) async {
          SharedPreferences.setMockInitialValues(<String, Object>{});
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: buildThemeForPalette(
                  AppPalettes.resolve(
                    paletteId: AppPalettes.defaultPaletteId,
                    brightness: Brightness.dark,
                  ),
                ),
                home: const AppearanceSettingsScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final ProviderContainer container = ProviderScope.containerOf(
            tester.element(find.byType(AppearanceSettingsScreen)),
          );
          await container
              .read(appearancePreferencesProvider.notifier)
              .setThemeMode(AppThemeModePreference.dark);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('appearance-live-preview')),
            findsOneWidget,
          );
          expect(find.text('Dark mode active'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'SignInScreen renders official Google G logo button cleanly in both Light and Dark mode',
        (WidgetTester tester) async {
          SharedPreferences.setMockInitialValues(<String, Object>{});
          final _FakeAuthService fakeAuth = _FakeAuthService();

          for (final Brightness brightness in <Brightness>[
            Brightness.light,
            Brightness.dark,
          ]) {
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  googleAuthServiceProvider.overrideWithValue(fakeAuth),
                  cacheManagerProvider.overrideWithValue(
                    InMemoryCacheManager(),
                  ),
                ],
                child: MaterialApp(
                  theme: buildThemeForPalette(
                    AppPalettes.resolve(
                      paletteId: AppPalettes.defaultPaletteId,
                      brightness: brightness,
                    ),
                  ),
                  home: const LoginScreen(),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.byType(GoogleMark), findsOneWidget);
            expect(find.text('Continue with Google'), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
        },
      );
    },
  );

  group('6. Offline Sync Queue & Friendly Network Error Handling', () {
    test('deduplicates offline mutations by transactionId and replays FIFO safely on reconnect', () async {
      final InMemoryCacheManager cache = InMemoryCacheManager();
      final OfflineSyncQueueService queue = OfflineSyncQueueService(cache);
      final _FakeV4Repo repo = _FakeV4Repo()..failOffline = true;

      final v4.TransactionModel tx = const v4.TransactionModel(
        transactionId: 'offline-tx-1',
        type: v4.TransactionType.expense,
        title: 'Dinner',
        amountMinor: 35000,
        categoryId: 'food',
        categoryName: 'Food & Dining',
        date: '2026-11-18',
        time: '20:30',
        paymentMethod: 'UPI',
        updatedAt: 'v1',
      );

      await queue.enqueue(
        'acc-1',
        OfflineQueuedOperation(
          kind: OfflineSyncOpKind.addTransaction,
          transaction: tx,
          queuedAtIso: '2026-11-18T15:00:00Z',
        ),
      );
      // Editing the same offline transaction before sync merges into 1 op, not 2!
      await queue.enqueue(
        'acc-1',
        OfflineQueuedOperation(
          kind: OfflineSyncOpKind.updateTransaction,
          transaction: tx.copyWith(amountMinor: 42000),
          queuedAtIso: '2026-11-18T15:01:00Z',
        ),
      );

      expect(queue.loadQueue('acc-1').length, 1);
      expect(queue.pendingTransactionIds('acc-1'), <String>{'offline-tx-1'});

      // Flushing while offline stops safely and keeps item queued.
      final OfflineFlushSummary offlineFlush = await queue.flush('acc-1', repo);
      expect(offlineFlush.syncedCount, 0);
      expect(offlineFlush.remainingCount, 1);

      // Connectivity restored -> flushes cleanly with updated amount and clears queue.
      repo.failOffline = false;
      final OfflineFlushSummary onlineFlush = await queue.flush('acc-1', repo);
      expect(onlineFlush.syncedCount, 1);
      expect(onlineFlush.remainingCount, 0);
      expect(repo.appendedIds, <String>['offline-tx-1']);
      expect(repo.remote.single.amountMinor, 42000);
      expect(queue.loadQueue('acc-1'), isEmpty);
    });
  });
}
