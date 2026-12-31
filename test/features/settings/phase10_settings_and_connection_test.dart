import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as google_auth;
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/core/errors/app_failure.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/utils/spreadsheet_url_parser.dart';
import 'package:expense_journal_budget/features/authentication/presentation/auth_screens.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/data/spreadsheet_connection_provider.dart';
import 'package:expense_journal_budget/features/settings/presentation/google_sheets_connection_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/privacy_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/settings_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/repositories/expense_repository.dart';
import 'package:expense_journal_budget/repositories/spreadsheet_connection_repository.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';
import 'package:expense_journal_budget/services/google_drive_service.dart';
import 'package:expense_journal_budget/services/google_sheets_service.dart';

class _DummyAuthClient implements google_auth.AuthClient {
  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGoogleAccount implements GoogleSignInAccount {
  @override
  String get id => 'acc-1';

  @override
  String get email => 'deepak@example.com';

  @override
  String? get displayName => 'Deepak';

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

class _FakeDriveService extends GoogleDriveService {
  _FakeDriveService({this.metadata, this.error});

  drive.File? metadata;
  Object? error;
  int trashCalls = 0;
  int permanentDeleteCalls = 0;

  @override
  Future<drive.File> getFileMetadata(
    google_auth.AuthClient client,
    String id,
  ) async {
    if (error != null) throw error!;
    return metadata!;
  }

  @override
  Future<void> trashFile(google_auth.AuthClient client, String id) async {
    trashCalls++;
  }

  @override
  Future<void> deleteFilePermanently(
    google_auth.AuthClient client,
    String id,
  ) async {
    permanentDeleteCalls++;
  }
}

class _FakeSheetsService extends GoogleSheetsService {
  _FakeSheetsService({this.inspection});

  WorkbookInspectionResult? inspection;
  bool inspectCalled = false;
  bool repairCalled = false;

  @override
  Future<WorkbookInspectionResult> inspectWorkbook(
    google_auth.AuthClient client,
    String spreadsheetId,
  ) async {
    inspectCalled = true;
    return inspection ?? WorkbookInspectionResult(spreadsheetId: spreadsheetId);
  }

  @override
  Future<void> repairWorkbookWithConsent(
    google_auth.AuthClient client,
    String spreadsheetId,
    WorkbookInspectionResult inspection,
  ) async {
    repairCalled = true;
  }
}

class _SwitchFakeExpenseRepo extends ExpenseRepository {
  _SwitchFakeExpenseRepo({
    required super.auth,
    this.failOnIds = const <String>{},
  });

  final Set<String> failOnIds;

  @override
  Future<ExpenseSnapshot> loadSnapshot() async {
    if (failOnIds.contains(spreadsheetId)) {
      throw const AppFailure(
        AppFailureKind.permission,
        'Permission denied for target sheet',
        statusCode: 403,
      );
    }
    return const ExpenseSnapshot(
      transactions: <ExpenseTransaction>[],
      categories: <ExpenseCategory>[],
      settings: <String, String>{'currency': 'INR'},
      budgets: <String, int>{},
    );
  }
}

class _SeededDataController extends ExpenseDataController {
  _SeededDataController(this._initial);

  final ExpenseDataState _initial;

  @override
  ExpenseDataState build() {
    super.build();
    return _initial;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh({bool force = true}) async {}
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Phase 10 URL/ID Parser Tests', () {
    test('extractId parses Docs URLs, Drive URLs, raw IDs, and rejects invalid inputs', () {
      const String validId = '1AbCdEfGhIjKlMnOpQrStUvWxYz_0123456789abcd';

      expect(
        SpreadsheetUrlParser.extractId(
          'https://docs.google.com/spreadsheets/d/$validId/edit#gid=0',
        ),
        validId,
      );
      expect(
        SpreadsheetUrlParser.extractId(
          'https://docs.google.com/spreadsheets/u/1/d/$validId/view?usp=sharing',
        ),
        validId,
      );
      expect(
        SpreadsheetUrlParser.extractId(
          'https://drive.google.com/open?id=$validId',
        ),
        validId,
      );
      expect(SpreadsheetUrlParser.extractId('  $validId  '), validId);
      expect(SpreadsheetUrlParser.extractId(''), isNull);
      expect(
        SpreadsheetUrlParser.extractId('https://example.com/sheet'),
        isNull,
      );
      expect(SpreadsheetUrlParser.extractId('short-id'), isNull);

      expect(SpreadsheetUrlParser.maskId(validId), '1AbC…abcd');
      expect(SpreadsheetUrlParser.maskId(null), 'Not connected');
    });
  });

  group('Phase 10 Connection State Machine & Safety Tests', () {
    test(
      'returns honest drive.file missing status when files.get returns 404',
      () async {
        final _FakeDriveService driveSvc = _FakeDriveService(
          error: const AppFailure(
            AppFailureKind.missing,
            'File not found',
            statusCode: 404,
          ),
        );
        final repo = SpreadsheetConnectionRepository(
          _FakeAuthService(),
          driveService: driveSvc,
          sheetsService: _FakeSheetsService(),
          cacheManager: InMemoryCacheManager(),
        );

        final result = await repo.inspectExistingSpreadsheetInput(
          '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
        );
        expect(result.status, SpreadsheetConnectionStatus.missing);
        expect(result.warning, contains('drive.file'));
      },
    );

    test('detects .xlsx mimeType without calling Sheets API', () async {
      final _FakeDriveService driveSvc = _FakeDriveService(
        metadata: drive.File(
          id: '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
          name: 'Expenses_2026.xlsx',
          mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          capabilities: drive.FileCapabilities(canEdit: true),
        ),
      );
      final _FakeSheetsService sheetsSvc = _FakeSheetsService();
      final repo = SpreadsheetConnectionRepository(
        _FakeAuthService(),
        driveService: driveSvc,
        sheetsService: sheetsSvc,
        cacheManager: InMemoryCacheManager(),
      );

      final result = await repo.inspectExistingSpreadsheetInput(
        '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
      );
      expect(result.status, SpreadsheetConnectionStatus.xlsxNotSupported);
      expect(sheetsSvc.inspectCalled, isFalse);
      expect(result.warning, contains('Save as Google Sheets'));
    });

    test(
      'rejects read-only spreadsheet when capabilities.canEdit is false',
      () async {
        final _FakeDriveService driveSvc = _FakeDriveService(
          metadata: drive.File(
            id: '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
            name: 'Shared Budget',
            mimeType: spreadsheetMimeType,
            capabilities: drive.FileCapabilities(canEdit: false),
          ),
        );
        final _FakeSheetsService sheetsSvc = _FakeSheetsService();
        final repo = SpreadsheetConnectionRepository(
          _FakeAuthService(),
          driveService: driveSvc,
          sheetsService: sheetsSvc,
        );

        final result = await repo.inspectExistingSpreadsheetInput(
          '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
        );
        expect(result.status, SpreadsheetConnectionStatus.readOnlyNoEdit);
        expect(sheetsSvc.inspectCalled, isFalse);
      },
    );

    test('missing sheets triggers needsRepair WITHOUT mutating until explicit consent', () async {
      final _FakeDriveService driveSvc = _FakeDriveService(
        metadata: drive.File(
          id: '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
          name: 'Existing Workbook',
          mimeType: spreadsheetMimeType,
          capabilities: drive.FileCapabilities(canEdit: true),
          owners: <drive.User>[drive.User(displayName: 'Deepak Owner')],
        ),
      );
      final _FakeSheetsService sheetsSvc = _FakeSheetsService(
        inspection: const WorkbookInspectionResult(
          spreadsheetId: '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
          missingWorksheets: <String>['Budgets'],
          existingOtherTabs: <String>['MyCustomTab'],
        ),
      );
      final repo = SpreadsheetConnectionRepository(
        _FakeAuthService(),
        driveService: driveSvc,
        sheetsService: sheetsSvc,
      );

      final result = await repo.inspectExistingSpreadsheetInput(
        '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
      );
      expect(result.status, SpreadsheetConnectionStatus.needsRepair);
      expect(sheetsSvc.inspectCalled, isTrue);
      expect(sheetsSvc.repairCalled, isFalse);
      expect(result.owner, 'Deepak Owner');

      await repo.repairWorkbookWithConsent(result.id!, result.inspection!);
      expect(sheetsSvc.repairCalled, isTrue);
    });

    test('delete blocks user-owned spreadsheets and supports Trash vs Permanent for app-created files', () async {
      final cache = InMemoryCacheManager();
      final userOwnedDrive = _FakeDriveService(
        metadata: drive.File(
          id: 'sheet-user-owned',
          name: 'User Sheet',
          appProperties: const <String, String>{},
        ),
      );
      final userRepo = SpreadsheetConnectionRepository(
        _FakeAuthService(),
        driveService: userOwnedDrive,
        cacheManager: cache,
      );

      await expectLater(
        userRepo.deleteAppCreatedSpreadsheet(id: 'sheet-user-owned'),
        throwsA(isA<StateError>()),
      );
      expect(userOwnedDrive.trashCalls, 0);
      expect(userOwnedDrive.permanentDeleteCalls, 0);

      final appDrive = _FakeDriveService(
        metadata: drive.File(
          id: 'sheet-app-owned',
          name: 'Expense_Tracker_Data',
          appProperties: const <String, String>{
            expenseAppTagKey: expenseAppTagValue,
          },
        ),
      );
      final appRepo = SpreadsheetConnectionRepository(
        _FakeAuthService(),
        driveService: appDrive,
        cacheManager: cache,
      );
      await appRepo.deleteAppCreatedSpreadsheet(
        id: 'sheet-app-owned',
        permanent: false,
      );
      expect(appDrive.trashCalls, 1);
      expect(appDrive.permanentDeleteCalls, 0);

      await appRepo.deleteAppCreatedSpreadsheet(
        id: 'sheet-app-owned',
        permanent: true,
      );
      expect(appDrive.permanentDeleteCalls, 1);
    });

    test('safeSwitchSpreadsheet rolls back automatically if loading the target sheet fails', () async {
      final InMemoryCacheManager cache = InMemoryCacheManager();
      await cache.setSpreadsheetId('sheet-old');
      await cache.setSpreadsheetName('Old Workbook');
      await cache.saveAccountConnection(
        const AccountSpreadsheetConnection(
          accountId: 'acc-1',
          accountEmail: 'deepak@example.com',
          spreadsheetId: 'sheet-old',
          spreadsheetName: 'Old Workbook',
          ownerName: 'Deepak',
          isAppCreated: true,
          financialYear: 2026,
        ),
      );

      final authSvc = _FakeAuthService();
      final repo = _SwitchFakeExpenseRepo(
        auth: authSvc,
        failOnIds: const <String>{'sheet-bad'},
      );
      repo.setConnectionId('sheet-old');
      final connRepo = SpreadsheetConnectionRepository(
        authSvc,
        driveService: _FakeDriveService(),
        sheetsService: _FakeSheetsService(),
        cacheManager: cache,
      );

      const ExpenseDataState initial = ExpenseDataState(
        spreadsheetId: 'sheet-old',
        spreadsheetName: 'Old Workbook',
        spreadsheetOwner: 'Deepak',
        isAppCreatedSpreadsheet: true,
        accountId: 'acc-1',
        accountEmail: 'deepak@example.com',
        initialized: true,
        hasLoadedOnce: true,
      );

      final container = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(cache),
          googleAuthServiceProvider.overrideWithValue(authSvc),
          expenseRepositoryProvider.overrideWithValue(repo),
          spreadsheetConnectionRepositoryProvider.overrideWithValue(connRepo),
          expenseDataProvider.overrideWith(
            () => _SeededDataController(initial),
          ),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container
            .read(expenseDataProvider.notifier)
            .safeSwitchSpreadsheet(
              targetSpreadsheetId: 'sheet-bad',
              targetName: 'Broken Sheet',
            ),
        throwsA(isA<AppFailure>()),
      );

      // Rolled back cleanly to sheet-old!
      expect(repo.spreadsheetId, 'sheet-old');
      expect(cache.spreadsheetId, 'sheet-old');
      expect(container.read(expenseDataProvider).spreadsheetId, 'sheet-old');
      expect(
        container.read(expenseDataProvider).spreadsheetName,
        'Old Workbook',
      );
    });
  });

  group(
    'Phase 10 Settings, Reconnect, Connection UI & Privacy Widget Tests',
    () {
      testWidgets(
        'SettingsScreen renders all sections, masked ID, and enforces typed DELETE confirmation',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(430, 1400);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          const ExpenseDataState state = ExpenseDataState(
            spreadsheetId: '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
            spreadsheetName: 'Expense_Tracker_Data',
            spreadsheetOwner: 'Deepak',
            isAppCreatedSpreadsheet: true,
            schemaVersion: 1,
            accountId: 'acc-1',
            accountName: 'Deepak',
            accountEmail: 'deepak@example.com',
            initialized: true,
            hasLoadedOnce: true,
            settings: <String, String>{
              'salaryMinor': '5000000',
              'currency': 'INR',
              'setupMonth': '2026-11',
            },
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                expenseDataProvider.overrideWith(
                  () => _SeededDataController(state),
                ),
              ],
              child: const MaterialApp(home: SettingsScreen()),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('settings-navigation-tile')));
          await tester.pumpAndSettle();

          expect(find.text('Account Settings'), findsOneWidget);
          expect(find.text('Profile'), findsOneWidget);
          expect(find.text('Categories & Budgets'), findsOneWidget);
          expect(find.text('Google Sheets'), findsOneWidget);
          expect(find.text('Privacy'), findsOneWidget);
          expect(find.text('Account'), findsOneWidget);
          expect(find.text('Danger zone'), findsOneWidget);
          expect(find.text('1AbC…2345'), findsOneWidget);
          expect(find.text('v1'), findsOneWidget);

          await tester.ensureVisible(
            find.byKey(const Key('settings-delete-spreadsheet-btn')),
          );
          await tester.pumpAndSettle();

          await tester.tap(
            find.byKey(const Key('settings-delete-spreadsheet-btn')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('delete-spreadsheet-dialog')),
            findsOneWidget,
          );
          expect(
            find.text('Move to Google Drive Trash (Recommended)'),
            findsOneWidget,
          );

          // Confirm button disabled before typing DELETE
          FilledButton confirmBtn = tester.widget<FilledButton>(
            find.byKey(const Key('delete-spreadsheet-confirm-btn')),
          );
          expect(confirmBtn.onPressed, isNull);

          await tester.enterText(
            find.byKey(const Key('delete-spreadsheet-confirm-input')),
            'DELETE',
          );
          await tester.pump();

          confirmBtn = tester.widget<FilledButton>(
            find.byKey(const Key('delete-spreadsheet-confirm-btn')),
          );
          expect(confirmBtn.onPressed, isNotNull);
        },
      );

      testWidgets(
        'ReconnectScreen supports revoked, missing/trashed, and different account flows',
        (WidgetTester tester) async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                expenseDataProvider.overrideWith(
                  () => _SeededDataController(
                    const ExpenseDataState(
                      spreadsheetId: 's1',
                      spreadsheetName: 'MySheet',
                      accountEmail: 'deepak@example.com',
                    ),
                  ),
                ),
              ],
              child: const MaterialApp(
                home: ReconnectScreen(
                  initialReason: ReconnectReason.trashedOrDeletedFile,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Workbook missing or in Trash'), findsOneWidget);
          expect(
            find.byKey(const Key('reconnect-paste-url-btn')),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const Key('reconnect-tab-account')));
          await tester.pumpAndSettle();
          expect(find.text('Switch Google account'), findsWidgets);

          await tester.tap(find.byKey(const Key('reconnect-tab-revoked')));
          await tester.pumpAndSettle();
          expect(find.text('Restore Google Drive access'), findsOneWidget);
        },
      );

      testWidgets(
        'PrivacyScreen and GoogleSheetsConnectionScreen display accurate Option c & xlsx guidance',
        (WidgetTester tester) async {
          await tester.pumpWidget(const MaterialApp(home: PrivacyScreen()));
          await tester.pumpAndSettle();
          expect(
            find.textContaining('has no developer server'),
            findsOneWidget,
          );
          expect(
            find.text('Advertising & third-party sharing'),
            findsOneWidget,
          );
          expect(find.textContaining('AdMob'), findsOneWidget);

          final _FakeDriveService xlsxDrive = _FakeDriveService(
            metadata: drive.File(
              id: '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
              name: 'OldLedger.xlsx',
              mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              capabilities: drive.FileCapabilities(canEdit: true),
            ),
          );
          final authSvc = _FakeAuthService();
          final connRepo = SpreadsheetConnectionRepository(
            authSvc,
            driveService: xlsxDrive,
            sheetsService: _FakeSheetsService(),
            cacheManager: InMemoryCacheManager(),
          );

          await tester.pumpWidget(
            ProviderScope(
              key: const ValueKey<String>('conn-test'),
              overrides: [
                cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
                googleAuthServiceProvider.overrideWithValue(authSvc),
                spreadsheetConnectionRepositoryProvider.overrideWithValue(
                  connRepo,
                ),
                expenseDataProvider.overrideWith(
                  () => _SeededDataController(const ExpenseDataState()),
                ),
              ],
              child: const MaterialApp(home: GoogleSheetsConnectionScreen()),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const Key('connect-existing-input')),
            '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
          );
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('connect-existing-btn')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('xlsx-guidance-card')), findsOneWidget);
          expect(find.textContaining('Save as Google Sheets'), findsOneWidget);
        },
      );
    },
  );
}
