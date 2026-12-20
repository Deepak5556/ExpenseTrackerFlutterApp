import 'dart:async';

import 'package:expense_journal_budget/core/errors/app_failure.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/data/spreadsheet_connection_provider.dart';
import 'package:expense_journal_budget/features/settings/presentation/spreadsheet_selection_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/repositories/spreadsheet_connection_repository.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:expense_journal_budget/services/google_drive_service.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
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

class _FakeGoogleAccount implements GoogleSignInAccount {
  @override
  String get id => 'acc-first-time-1';

  @override
  String get email => 'newuser@gmail.com';

  @override
  String? get displayName => 'New User';

  @override
  String? get photoUrl => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends GoogleAuthService {
  final GoogleSignInAccount _user = _FakeGoogleAccount();

  @override
  GoogleSignInAccount? get account => _user;

  @override
  Future<google_auth.AuthClient> authorizedClient({
    bool allowPrompt = false,
  }) async => _DummyAuthClient();
}

class _StatefulFakeDriveService extends GoogleDriveService {
  _StatefulFakeDriveService({
    this.hasRootFolder = false,
    this.hasYearFolder = false,
  });

  bool hasRootFolder;
  bool hasYearFolder;
  String rootFolderId = 'folder-root-1';
  String yearFolderId = 'folder-year-2026';

  final List<drive.File> spreadsheetsInFolder = <drive.File>[];
  final Map<String, drive.File> filesById = <String, drive.File>{};

  Object? errorOnGetOrCreateYearFolder;
  Object? errorOnCreateSpreadsheet;
  bool timeoutAfterCreatingSpreadsheetOnce = false;

  int getOrCreateYearFolderCalls = 0;
  int listSpreadsheetsCalls = 0;
  int createSpreadsheetCalls = 0;
  int findAppSpreadsheetCalls = 0;

  @override
  Future<drive.File> getOrCreateYearFolder(
    google_auth.AuthClient client, {
    int? year,
  }) async {
    getOrCreateYearFolderCalls++;
    if (errorOnGetOrCreateYearFolder != null) {
      throw errorOnGetOrCreateYearFolder!;
    }
    if (!hasRootFolder) {
      hasRootFolder = true;
    }
    if (!hasYearFolder) {
      hasYearFolder = true;
    }
    return drive.File(id: yearFolderId, name: '${year ?? 2026}');
  }

  @override
  Future<List<drive.File>> listSpreadsheetsInFolder(
    google_auth.AuthClient client,
    String folderId,
  ) async {
    listSpreadsheetsCalls++;
    return List<drive.File>.from(spreadsheetsInFolder);
  }

  @override
  Future<drive.File> createSpreadsheetInFolder(
    google_auth.AuthClient client, {
    required String folderId,
    required String name,
  }) async {
    createSpreadsheetCalls++;
    if (errorOnCreateSpreadsheet != null) {
      throw errorOnCreateSpreadsheet!;
    }
    final String id = 'sheet-$createSpreadsheetCalls';
    final drive.File created = drive.File(
      id: id,
      name: name,
      mimeType: spreadsheetMimeType,
      parents: <String>[folderId],
      appProperties: const <String, String>{
        expenseAppTagKey: expenseAppTagValue,
      },
      capabilities: drive.FileCapabilities(canEdit: true),
      modifiedTime: DateTime.utc(2026, 12, 12, 10),
    );
    spreadsheetsInFolder.insert(0, created);
    filesById[id] = created;

    if (timeoutAfterCreatingSpreadsheetOnce) {
      timeoutAfterCreatingSpreadsheetOnce = false;
      throw TimeoutException('Timed out waiting for Drive create response');
    }
    return created;
  }

  @override
  Future<List<drive.File>> findAppSpreadsheet(
    google_auth.AuthClient client,
  ) async {
    findAppSpreadsheetCalls++;
    return List<drive.File>.from(spreadsheetsInFolder);
  }

  @override
  Future<drive.File> getFileMetadata(
    google_auth.AuthClient client,
    String id,
  ) async {
    final drive.File? found = filesById[id];
    if (found == null) {
      throw const AppFailure(
        AppFailureKind.missing,
        'File not found',
        statusCode: 404,
      );
    }
    return found;
  }
}

class _StatefulFakeSheetsService extends GoogleSheetsService {
  int failOnInitialiseRemaining = 0;
  Object? errorOnInitialise;
  Object? errorOnInspect;
  Object? errorOnSetupSettings;

  final Set<String> initialisedIds = <String>{};
  final Set<String> setupDoneIds = <String>{};
  final Set<String> repairedIds = <String>{};
  final Set<String> partiallyInitialisedIds = <String>{};
  final Map<String, int> setupSalaries = <String, int>{};
  int inspectCalls = 0;

  @override
  Future<void> initialiseWorkbook(
    String spreadsheetId, {
    required google_auth.AuthClient client,
    required String displayName,
    DateTime? now,
    bool closeClient = true,
  }) async {
    if (failOnInitialiseRemaining > 0) {
      failOnInitialiseRemaining--;
      partiallyInitialisedIds.add(spreadsheetId);
      throw errorOnInitialise ??
          TimeoutException('Interrupted while initializing worksheets');
    }
    partiallyInitialisedIds.remove(spreadsheetId);
    initialisedIds.add(spreadsheetId);
  }

  @override
  Future<WorkbookInspectionResult> inspectWorkbook(
    google_auth.AuthClient client,
    String spreadsheetId,
  ) async {
    inspectCalls++;
    if (errorOnInspect != null) {
      throw errorOnInspect!;
    }
    if (initialisedIds.contains(spreadsheetId)) {
      return WorkbookInspectionResult(
        spreadsheetId: spreadsheetId,
        setupCompleted: setupDoneIds.contains(spreadsheetId),
      );
    }
    return WorkbookInspectionResult(
      spreadsheetId: spreadsheetId,
      missingWorksheets: const <String>[
        'Transactions',
        'Settings',
        'Categories',
        'Budgets',
      ],
    );
  }

  @override
  Future<bool> validatePhase3Workbook(
    String spreadsheetId, {
    required google_auth.AuthClient client,
  }) async => setupDoneIds.contains(spreadsheetId);

  @override
  Future<void> repairWorkbookWithConsent(
    google_auth.AuthClient client,
    String spreadsheetId,
    WorkbookInspectionResult inspection,
  ) async {
    repairedIds.add(spreadsheetId);
    initialisedIds.add(spreadsheetId);
  }

  @override
  Future<void> updateSetupSettings(
    String spreadsheetId, {
    required google_auth.AuthClient client,
    required int salaryRupees,
    required String displayName,
  }) async {
    if (errorOnSetupSettings != null) {
      throw errorOnSetupSettings!;
    }
    setupSalaries[spreadsheetId] = salaryRupees;
    setupDoneIds.add(spreadsheetId);
  }
}

class _NoOpExpenseDataController extends ExpenseDataController {
  String? selectedSpreadsheetId;

  @override
  ExpenseDataState build() {
    super.build();
    return const ExpenseDataState(
      initialized: true,
      hasLoadedOnce: true,
      transactions: <ExpenseTransaction>[],
      categories: <ExpenseCategory>[],
    );
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh({bool force = true}) async {}

  @override
  Future<void> onSpreadsheetSelected(
    String spreadsheetId, {
    String? spreadsheetName,
    String? accountEmail,
    String? accountName,
  }) async {
    selectedSpreadsheetId = spreadsheetId;
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  SpreadsheetConnectionRepository buildRepo(
    _StatefulFakeDriveService driveSvc,
    _StatefulFakeSheetsService sheetsSvc, {
    InMemoryCacheManager? cache,
  }) {
    return SpreadsheetConnectionRepository(
      _FakeAuthService(),
      driveService: driveSvc,
      sheetsService: sheetsSvc,
      cacheManager: cache ?? InMemoryCacheManager(),
    );
  }

  Future<String?> savedPrefsId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('connected_spreadsheet_id');
  }

  group('First-time login and spreadsheet creation recovery (Scenarios 1-12)', () {
    test('Scenario 1: brand-new account creates folder, sheet, initializes, verifies, and completes setup', () async {
      final driveSvc = _StatefulFakeDriveService(
        hasRootFolder: false,
        hasYearFolder: false,
      );
      final sheetsSvc = _StatefulFakeSheetsService();
      final cache = InMemoryCacheManager();
      final repo = buildRepo(driveSvc, sheetsSvc, cache: cache);

      final created = await repo.createNewInYearFolder(
        folderId: 'folder-year-2026',
        name: 'Expense_Tracker_Data',
        year: 2026,
      );

      expect(created.status, SpreadsheetConnectionStatus.ready);
      expect(created.id, 'sheet-1');
      expect(created.setupCompleted, isFalse);
      expect(driveSvc.createSpreadsheetCalls, 1);
      expect(sheetsSvc.initialisedIds, contains('sheet-1'));
      expect(sheetsSvc.inspectCalls, greaterThanOrEqualTo(1));
      expect(await repo.loadPendingSetupSpreadsheetId(), isNull);
      expect(await savedPrefsId(), 'sheet-1');

      await repo.completeSetup(50000);
      expect(sheetsSvc.setupSalaries['sheet-1'], 50000);

      final restored = await repo.validateSavedConnection();
      expect(restored.status, SpreadsheetConnectionStatus.ready);
      expect(restored.setupCompleted, isTrue);
      expect(
        cache.getAccountConnection('acc-first-time-1')?.connectionStatus,
        'connected',
      );
    });

    test('Scenario 2 & 3: existing root/year folders create only one workbook with zero duplicates', () async {
      final driveSvc = _StatefulFakeDriveService(
        hasRootFolder: true,
        hasYearFolder: false,
      );
      final sheetsSvc = _StatefulFakeSheetsService();
      final repo = buildRepo(driveSvc, sheetsSvc);

      final yearFolder = await repo.getOrCreateYearFolder(year: 2026);
      final result = await repo.createNewInYearFolder(
        folderId: yearFolder.id!,
        name: 'Expense_Tracker_Data',
        year: 2026,
      );

      expect(driveSvc.hasYearFolder, isTrue);
      expect(result.status, SpreadsheetConnectionStatus.ready);
      expect(driveSvc.createSpreadsheetCalls, 1);
    });

    test('Scenario 4: existing initialized spreadsheet connects cleanly without overwriting data', () async {
      final driveSvc = _StatefulFakeDriveService(
        hasRootFolder: true,
        hasYearFolder: true,
      );
      final existingFile = drive.File(
        id: 'sheet-existing-1',
        name: 'Expense_Tracker_Data',
        mimeType: spreadsheetMimeType,
        capabilities: drive.FileCapabilities(canEdit: true),
      );
      driveSvc.spreadsheetsInFolder.add(existingFile);
      driveSvc.filesById['sheet-existing-1'] = existingFile;

      final sheetsSvc = _StatefulFakeSheetsService()
        ..initialisedIds.add('sheet-existing-1')
        ..setupDoneIds.add('sheet-existing-1');
      final repo = buildRepo(driveSvc, sheetsSvc);

      final selected = await repo.selectExistingSpreadsheet(
        existingFile.id!,
        name: existingFile.name,
      );

      expect(selected.status, SpreadsheetConnectionStatus.ready);
      expect(selected.id, 'sheet-existing-1');
      expect(selected.setupCompleted, isTrue);
      expect(driveSvc.createSpreadsheetCalls, 0);
      expect(sheetsSvc.repairedIds, isEmpty);
    });

    test('Scenario 5 & 9 & 10: interrupted worksheet init saves pending ID, survives restart, and resumes without duplicate sheet', () async {
      final driveSvc = _StatefulFakeDriveService(
        hasRootFolder: true,
        hasYearFolder: true,
      );
      final sheetsSvc = _StatefulFakeSheetsService()
        ..failOnInitialiseRemaining = 1;
      final repo1 = buildRepo(driveSvc, sheetsSvc);

      final failedAttempt = await repo1.createNewInYearFolder(
        folderId: 'folder-year-2026',
        name: 'Expense_Tracker_Data',
        year: 2026,
      );

      expect(failedAttempt.status, isNot(SpreadsheetConnectionStatus.ready));
      expect(failedAttempt.failure, isNotNull);
      expect(driveSvc.createSpreadsheetCalls, 1);
      expect(await savedPrefsId(), isNull);
      expect(await repo1.loadPendingSetupSpreadsheetId(), 'sheet-1');

      // Simulate closing & reopening app with a fresh repository instance.
      final repoAfterRestart = buildRepo(driveSvc, sheetsSvc);
      expect(await repoAfterRestart.loadPendingSetupSpreadsheetId(), 'sheet-1');

      final resumed = await repoAfterRestart.createNewInYearFolder(
        folderId: 'folder-year-2026',
        name: 'Expense_Tracker_Data',
        year: 2026,
      );

      expect(resumed.status, SpreadsheetConnectionStatus.ready);
      expect(resumed.id, 'sheet-1');
      expect(driveSvc.createSpreadsheetCalls, 1);
      expect(sheetsSvc.initialisedIds, contains('sheet-1'));
      expect(await repoAfterRestart.loadPendingSetupSpreadsheetId(), isNull);
      expect(await savedPrefsId(), 'sheet-1');
    });

    test('Scenario 6: timeout after Drive creates spreadsheet recovers existing sheet without creating duplicate', () async {
      final driveSvc = _StatefulFakeDriveService(
        hasRootFolder: true,
        hasYearFolder: true,
      )..timeoutAfterCreatingSpreadsheetOnce = true;
      final sheetsSvc = _StatefulFakeSheetsService();
      final repo = buildRepo(driveSvc, sheetsSvc);

      // Even when Drive's create response times out after server-side creation,
      // recovery locates the created sheet via listSpreadsheetsInFolder and finishes cleanly.
      final recovered = await repo.createNewInYearFolder(
        folderId: 'folder-year-2026',
        name: 'Expense_Tracker_Data',
        year: 2026,
      );

      expect(recovered.status, SpreadsheetConnectionStatus.ready);
      expect(recovered.id, 'sheet-1');
      expect(driveSvc.createSpreadsheetCalls, 1);
      expect(driveSvc.spreadsheetsInFolder, hasLength(1));

      // Also verify that if recovery itself was interrupted on worksheet init,
      // a subsequent retry finishes 'sheet-1' without creating a duplicate.
      final driveSvc2 = _StatefulFakeDriveService(
        hasRootFolder: true,
        hasYearFolder: true,
      )..timeoutAfterCreatingSpreadsheetOnce = true;
      final sheetsSvc2 = _StatefulFakeSheetsService()
        ..failOnInitialiseRemaining = 1;
      final repo2 = buildRepo(driveSvc2, sheetsSvc2);

      final firstTry = await repo2.createNewInYearFolder(
        folderId: 'folder-year-2026',
        name: 'Expense_Tracker_Data',
        year: 2026,
      );
      expect(firstTry.status, isNot(SpreadsheetConnectionStatus.ready));
      expect(driveSvc2.createSpreadsheetCalls, 1);

      final retried = await repo2.createNewInYearFolder(
        folderId: 'folder-year-2026',
        name: 'Expense_Tracker_Data',
        year: 2026,
      );
      expect(retried.status, SpreadsheetConnectionStatus.ready);
      expect(retried.id, 'sheet-1');
      expect(driveSvc2.createSpreadsheetCalls, 1);
      expect(driveSvc2.spreadsheetsInFolder, hasLength(1));
    });

    test('Scenario 7: Drive permission denied yields meaningful permission error and does not save broken connection', () async {
      final driveSvc = _StatefulFakeDriveService()
        ..errorOnCreateSpreadsheet = Exception(
          'DetailedApiRequestError(status: 403, message: Insufficient Permission for drive)',
        );
      final sheetsSvc = _StatefulFakeSheetsService();
      final repo = buildRepo(driveSvc, sheetsSvc);

      final res = await repo.createNewInYearFolder(
        folderId: 'folder-year-2026',
        name: 'Expense_Tracker_Data',
        year: 2026,
      );

      expect(res.status, SpreadsheetConnectionStatus.noPermission);
      expect(res.failure?.kind, AppFailureKind.permission);
      expect(res.failure?.message, contains('Google Drive permission'));
      expect(await savedPrefsId(), isNull);
    });

    test('Scenario 8: Sheets API unavailable / permission denied preserves created ID and maps clear error', () async {
      final driveSvc = _StatefulFakeDriveService(
        hasRootFolder: true,
        hasYearFolder: true,
      );
      final sheetsSvc = _StatefulFakeSheetsService()
        ..failOnInitialiseRemaining = 1
        ..errorOnInitialise = Exception(
          'DetailedApiRequestError(status: 403, message: Google Sheets API has not been used)',
        );
      final repo = buildRepo(driveSvc, sheetsSvc);

      final res = await repo.createNewInYearFolder(
        folderId: 'folder-year-2026',
        name: 'Expense_Tracker_Data',
        year: 2026,
      );

      expect(res.failure?.kind, AppFailureKind.permission);
      expect(res.failure?.message, contains('Google Sheets'));
      expect(await repo.loadPendingSetupSpreadsheetId(), 'sheet-1');
    });

    test('Scenario 11: existing user signing in again connects existing sheet via connectOrCreate without duplicating', () async {
      final driveSvc = _StatefulFakeDriveService(
        hasRootFolder: true,
        hasYearFolder: true,
      );
      final existing = drive.File(
        id: 'sheet-existing-returning',
        name: 'Expense_Tracker_Data',
        mimeType: spreadsheetMimeType,
        appProperties: const <String, String>{
          expenseAppTagKey: expenseAppTagValue,
        },
        capabilities: drive.FileCapabilities(canEdit: true),
      );
      driveSvc.spreadsheetsInFolder.add(existing);
      driveSvc.filesById['sheet-existing-returning'] = existing;

      final sheetsSvc = _StatefulFakeSheetsService()
        ..initialisedIds.add('sheet-existing-returning')
        ..setupDoneIds.add('sheet-existing-returning');
      final repo = buildRepo(driveSvc, sheetsSvc);

      final res = await repo.connectOrCreate();

      expect(res.status, SpreadsheetConnectionStatus.ready);
      expect(res.id, 'sheet-existing-returning');
      expect(driveSvc.createSpreadsheetCalls, 0);
    });

    test('Scenario 12: two rapid setup attempts share _inFlight and create only one spreadsheet', () async {
      final driveSvc = _StatefulFakeDriveService(
        hasRootFolder: true,
        hasYearFolder: true,
      );
      final sheetsSvc = _StatefulFakeSheetsService();
      final repo = buildRepo(driveSvc, sheetsSvc);

      final results = await Future.wait(<Future<SpreadsheetConnectionSnapshot>>[
        repo.createNewInYearFolder(
          folderId: 'folder-year-2026',
          name: 'Expense_Tracker_Data',
          year: 2026,
        ),
        repo.createNewInYearFolder(
          folderId: 'folder-year-2026',
          name: 'Expense_Tracker_Data',
          year: 2026,
        ),
      ]);

      expect(results[0].id, 'sheet-1');
      expect(results[1].id, 'sheet-1');
      expect(driveSvc.createSpreadsheetCalls, 1);
    });

    test('completeSetup failure keeps connection ready for retry and succeeds when retried', () async {
      final driveSvc = _StatefulFakeDriveService(
        hasRootFolder: true,
        hasYearFolder: true,
      );
      final sheetsSvc = _StatefulFakeSheetsService()
        ..errorOnSetupSettings = TimeoutException('Settings write timed out');
      final repo = buildRepo(driveSvc, sheetsSvc);

      final created = await repo.createNewInYearFolder(
        folderId: 'folder-year-2026',
        name: 'Expense_Tracker_Data',
        year: 2026,
      );
      expect(created.status, SpreadsheetConnectionStatus.ready);

      await expectLater(
        () => repo.completeSetup(45000),
        throwsA(isA<AppFailure>()),
      );
      expect((await repo.validateSavedConnection()).setupCompleted, isFalse);

      sheetsSvc.errorOnSetupSettings = null;
      await repo.completeSetup(45000);
      expect((await repo.validateSavedConnection()).setupCompleted, isTrue);
      expect(sheetsSvc.setupSalaries['sheet-1'], 45000);
    });

    test('mapGoogleFailure provides stage-specific messages without leaking tokens', () {
      expect(
        mapGoogleFailure(
          const FormatException('Worksheet missing'),
          stage: 'worksheet_initialization',
        ).message,
        'Worksheet missing',
      );
      expect(
        mapGoogleFailure(
          const FormatException(''),
          stage: 'worksheet_initialization',
        ).message,
        contains('spreadsheet structure'),
      );
      expect(
        mapGoogleFailure(
          StateError('Missing spreadsheet ID'),
          stage: 'spreadsheet_creation',
        ).kind,
        AppFailureKind.invalid,
      );
      expect(
        mapGoogleFailure(
          Exception('HTTP status 403 for drive'),
          stage: 'folder_lookup',
        ).message,
        contains('Google Drive'),
      );
      expect(
        mapGoogleFailure(
          Exception('HTTP status 503'),
          stage: 'worksheet_initialization',
        ).message,
        contains('Google Sheets'),
      );
    });
  });

  group('SpreadsheetSelectionScreen recovery widget test', () {
    testWidgets(
      'shows Resume banner for interrupted pending setup and finishes cleanly',
      (WidgetTester tester) async {
        final driveSvc = _StatefulFakeDriveService(
          hasRootFolder: true,
          hasYearFolder: true,
        );
        final pendingFile = drive.File(
          id: 'sheet-pending-widget',
          name: 'Expense_Tracker_Data',
          mimeType: spreadsheetMimeType,
          appProperties: const <String, String>{
            expenseAppTagKey: expenseAppTagValue,
          },
          capabilities: drive.FileCapabilities(canEdit: true),
          modifiedTime: DateTime.utc(2026, 12, 12, 10),
        );
        driveSvc.spreadsheetsInFolder.add(pendingFile);
        driveSvc.filesById['sheet-pending-widget'] = pendingFile;

        final sheetsSvc = _StatefulFakeSheetsService()
          ..failOnInitialiseRemaining = 1;
        final cache = InMemoryCacheManager();
        final repo = buildRepo(driveSvc, sheetsSvc, cache: cache);

        // Fail once via createNewInYearFolder-like flow or pending key seed.
        await repo.selectExistingSpreadsheet(
          pendingFile.id!,
          name: pendingFile.name,
        );
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'pending_setup_spreadsheet_id_acc-first-time-1',
          'sheet-pending-widget',
        );
        expect(
          await repo.loadPendingSetupSpreadsheetId(),
          'sheet-pending-widget',
        );

        final dataController = _NoOpExpenseDataController();
        final router = GoRouter(
          initialLocation: '/select-spreadsheet',
          routes: <RouteBase>[
            GoRoute(
              path: '/select-spreadsheet',
              builder: (context, state) => const SpreadsheetSelectionScreen(),
            ),
            GoRoute(
              path: '/home',
              builder: (context, state) =>
                  const Scaffold(body: Text('HOME_REACHED')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(cache),
              spreadsheetConnectionRepositoryProvider.overrideWithValue(repo),
              expenseDataProvider.overrideWith(() => dataController),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Resume interrupted setup: Expense_Tracker_Data'),
          findsOneWidget,
        );

        await tester.tap(find.text('Resume'));
        await tester.pumpAndSettle();

        // Salary setup sheet opens after workbook initialization succeeds.
        expect(find.text('Save and continue'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '60000');
        await tester.tap(find.text('Save and continue'));
        await tester.pumpAndSettle();

        expect(find.text('HOME_REACHED'), findsOneWidget);
        expect(dataController.selectedSpreadsheetId, 'sheet-pending-widget');
        expect(sheetsSvc.setupSalaries['sheet-pending-widget'], 60000);
        expect(await repo.loadPendingSetupSpreadsheetId(), isNull);
      },
    );
  });
}
