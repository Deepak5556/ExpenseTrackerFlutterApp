import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/features/authentication/auth_state.dart';
import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/services/google_drive_service.dart';

class _FakeGoogleSignInAccount implements GoogleSignInAccount {
  _FakeGoogleSignInAccount({required this.email, required this.id});

  @override
  final String email;

  @override
  final String id;

  @override
  String get displayName => 'Test User';

  @override
  String? get photoUrl => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group('Google Drive Service Folder & Naming Logic', () {
    test('generateNextSpreadsheetName returns base name when empty', () {
      final name = GoogleDriveService.generateNextSpreadsheetName(<String>[]);
      expect(name, 'Expense_Tracker_Data');
    });

    test('generateNextSpreadsheetName returns _001 when base name exists', () {
      final name = GoogleDriveService.generateNextSpreadsheetName(<String>[
        'Expense_Tracker_Data',
      ]);
      expect(name, 'Expense_Tracker_Data_001');
    });

    test(
      'generateNextSpreadsheetName returns _002 when base and _001 exist',
      () {
        final name = GoogleDriveService.generateNextSpreadsheetName(<String>[
          'Expense_Tracker_Data',
          'Expense_Tracker_Data_001',
        ]);
        expect(name, 'Expense_Tracker_Data_002');
      },
    );

    test(
      'generateNextSpreadsheetName is case-insensitive and ignores other files',
      () {
        final name = GoogleDriveService.generateNextSpreadsheetName(<String>[
          'expense_tracker_data',
          'expense_tracker_data_001',
          'other_file_2026',
        ]);
        expect(name, 'Expense_Tracker_Data_002');
      },
    );

    test(
      'generateNextSpreadsheetName fills in gaps if earlier suffix exists',
      () {
        final name = GoogleDriveService.generateNextSpreadsheetName(<String>[
          'Expense_Tracker_Data',
          'Expense_Tracker_Data_002',
        ]);
        expect(name, 'Expense_Tracker_Data_001');
      },
    );
  });

  group('Session Restoration & Router Redirect Logic', () {
    late InMemoryCacheManager cacheManager;

    setUp(() {
      cacheManager = InMemoryCacheManager();
    });

    Widget wrapWithScope(GoRouter router) {
      return ProviderScope(
        overrides: [cacheManagerProvider.overrideWithValue(cacheManager)],
        child: MaterialApp.router(routerConfig: router),
      );
    }

    testWidgets('Directs to /login when user is signed out on /splash', (
      tester,
    ) async {
      final router = createAppRouter(
        initialLocation: '/splash',
        authState: () => const AuthSignedOut(),
        cacheManager: () => cacheManager,
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(wrapWithScope(router));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final location = router.routerDelegate.currentConfiguration.uri.path;
      expect(location, '/login');
    });

    testWidgets(
      'Directs to /select-spreadsheet when user is signed in but has no spreadsheet',
      (tester) async {
        final fakeUser = _FakeGoogleSignInAccount(
          email: 'user@example.com',
          id: '12345',
        );
        final router = createAppRouter(
          initialLocation: '/splash',
          authState: () => AuthSignedIn(
            user: fakeUser,
            grantedScopes: const ['https://www.googleapis.com/auth/drive.file'],
            tokenTestResult: 'test',
          ),
          cacheManager: () => cacheManager,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(wrapWithScope(router));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final location = router.routerDelegate.currentConfiguration.uri.path;
        expect(location, '/select-spreadsheet');
      },
    );

    testWidgets(
      'Directs to /home when user is signed in with valid matching spreadsheet',
      (tester) async {
        final fakeUser = _FakeGoogleSignInAccount(
          email: 'user@example.com',
          id: '12345',
        );
        await cacheManager.setSpreadsheetId('sheet-xyz-789');
        await cacheManager.setConnectedAccountEmail('user@example.com');

        final router = createAppRouter(
          initialLocation: '/splash',
          authState: () => AuthSignedIn(
            user: fakeUser,
            grantedScopes: const ['https://www.googleapis.com/auth/drive.file'],
            tokenTestResult: 'test',
          ),
          cacheManager: () => cacheManager,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(wrapWithScope(router));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final location = router.routerDelegate.currentConfiguration.uri.path;
        expect(location, '/home');
      },
    );

    testWidgets(
      'Directs to /select-spreadsheet when account email does not match saved spreadsheet',
      (tester) async {
        final fakeUser = _FakeGoogleSignInAccount(
          email: 'different_user@example.com',
          id: '99999',
        );
        await cacheManager.setSpreadsheetId('sheet-xyz-789');
        await cacheManager.setConnectedAccountEmail(
          'original_user@example.com',
        );

        final router = createAppRouter(
          initialLocation: '/splash',
          authState: () => AuthSignedIn(
            user: fakeUser,
            grantedScopes: const ['https://www.googleapis.com/auth/drive.file'],
            tokenTestResult: 'test',
          ),
          cacheManager: () => cacheManager,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(wrapWithScope(router));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final location = router.routerDelegate.currentConfiguration.uri.path;
        expect(location, '/select-spreadsheet');
      },
    );
  });

  group('CacheManager Account Association Persistence', () {
    test(
      'Persists and clears account email along with spreadsheet connection',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final cache = SharedPreferencesCacheManager(prefs);

        await cache.setSpreadsheetId('sheet-101');
        await cache.setSpreadsheetName('Expense_Tracker_Data');
        await cache.setConnectedAccountEmail('test@gmail.com');

        expect(cache.spreadsheetId, 'sheet-101');
        expect(cache.spreadsheetName, 'Expense_Tracker_Data');
        expect(cache.connectedAccountEmail, 'test@gmail.com');

        await cache.clearConnection();

        expect(cache.spreadsheetId, isNull);
        expect(cache.spreadsheetName, isNull);
        expect(cache.connectedAccountEmail, isNull);
      },
    );
  });
}
