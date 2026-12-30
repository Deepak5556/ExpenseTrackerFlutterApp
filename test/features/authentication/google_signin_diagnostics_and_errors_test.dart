import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
// ignore: depend_on_referenced_packages
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/core/errors/app_failure.dart';
import 'package:expense_journal_budget/core/errors/auth_failure.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/features/authentication/presentation/auth_screens.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/settings/notification_settings_controller.dart';
import 'package:expense_journal_budget/features/settings/presentation/testing_screen.dart';
import 'package:expense_journal_budget/services/connectivity_monitor.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';

class _ConfigurableAuthPlatform extends GoogleSignInPlatform {
  _ConfigurableAuthPlatform() : super();

  Object? authenticateError;
  Object? scopeError;
  int signOutCalls = 0;
  String? idTokenToReturn = 'secret-id-token-xyz';
  String accessTokenToReturn = 'secret-access-token-abc';

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) => Future<AuthenticationResults?>.value(null);

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    if (authenticateError != null) {
      throw authenticateError!;
    }
    return AuthenticationResults(
      user: const GoogleSignInUserData(
        id: 'uid-tester-1',
        email: 'tester.account@gmail.com',
        displayName: 'Internal Tester',
      ),
      authenticationTokens: AuthenticationTokenData(idToken: idTokenToReturn),
    );
  }

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    if (scopeError != null) {
      throw scopeError!;
    }
    if (!params.request.promptIfUnauthorized) {
      return null;
    }
    return ClientAuthorizationTokenData(accessToken: accessTokenToReturn);
  }

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async => null;

  @override
  Future<void> clearAuthorizationToken(
    ClearAuthorizationTokenParams params,
  ) async {}

  @override
  Future<void> signOut(SignOutParams params) async {
    signOutCalls++;
  }

  @override
  Future<void> disconnect(DisconnectParams params) async {}
}

class _StubDataController extends ExpenseDataController {
  @override
  ExpenseDataState build() =>
      const ExpenseDataState(initialized: true, hasLoadedOnce: true);

  @override
  Future<void> initialize({bool forceRefresh = false}) async {}

  @override
  Future<void> refresh({bool force = false}) async {}
}

void main() {
  late _ConfigurableAuthPlatform platform;

  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    GoogleAuthService.resetForTesting();
    platform = _ConfigurableAuthPlatform();
    GoogleSignInPlatform.instance = platform;
  });

  group('Google Sign-In Failure Classification & Safe Diagnostics', () {
    test('Maps SHA-1 / [28444] Developer Console / clientConfigurationError to AuthConfigurationFailure cleanly', () async {
      final GoogleAuthService service = GoogleAuthService(platform: platform);

      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'No credential available: [28444] Developer console is not set up correctly.',
      );
      await expectLater(
        service.authenticate,
        throwsA(isA<AuthConfigurationFailure>()),
      );
      final AuthDiagnosticSnapshot d1 = service.diagnosticsSnapshot;
      expect(d1.stage, 'authenticate');
      expect(d1.failureCategory, 'configuration');
      expect(d1.googleSignInErrorCode, 'unknownError');
      expect(d1.idTokenReceived, isFalse);

      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.clientConfigurationError,
        description: 'serverClientId mismatch',
      );
      await expectLater(
        service.authenticate,
        throwsA(isA<AuthConfigurationFailure>()),
      );
      expect(service.diagnosticsSnapshot.failureCategory, 'configuration');
    });

    test('Maps plain NoCredentialException without developer error to AuthAccountUnavailableFailure', () async {
      final GoogleAuthService service = GoogleAuthService(platform: platform);
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description:
            'No credential available: Cannot find a matching credential.',
      );

      await expectLater(
        service.authenticate,
        throwsA(isA<AuthAccountUnavailableFailure>()),
      );
      expect(
        service.diagnosticsSnapshot.failureCategory,
        'account_unavailable',
      );
    });

    test('Maps missing or empty ID token to AuthMissingIdTokenFailure without retaining invalid session', () async {
      final GoogleAuthService service = GoogleAuthService(platform: platform);
      platform.idTokenToReturn = '';

      await expectLater(
        service.authenticate,
        throwsA(isA<AuthMissingIdTokenFailure>()),
      );
      expect(service.account, isNull);
      expect(service.diagnosticsSnapshot.idTokenReceived, isFalse);
      expect(service.diagnosticsSnapshot.failureCategory, 'missing_id_token');
      expect(service.diagnosticsSnapshot.initializationCompleted, isTrue);
      expect(service.diagnosticsSnapshot.accountReturned, isTrue);
    });

    test('Maps [16] Account reauth failed and network/Play Services canceled wrappers accurately and recovers on retry', () async {
      final GoogleAuthService service = GoogleAuthService(platform: platform);

      // Simulate [16] Account reauth failed reported with canceled error code.
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: '[16] Account reauth failed.',
      );
      await expectLater(
        service.authenticate,
        throwsA(isA<AuthReauthFailure>()),
      );
      final AuthDiagnosticSnapshot reauthSnap = service.diagnosticsSnapshot;
      expect(reauthSnap.stage, 'authenticate');
      expect(reauthSnap.googleSignInErrorCode, 'canceled');
      expect(reauthSnap.failureCategory, 'reauth_failed');
      expect(reauthSnap.exceptionDescription, '[16] Account reauth failed.');
      expect(service.account, isNull);
      expect(platform.signOutCalls, 1);

      // Subsequent manual login attempt succeeds once transient reauth error clears.
      platform.authenticateError = null;
      final GoogleSignInAccount recovered = await service.authenticate();
      expect(recovered.email, 'tester.account@gmail.com');
      expect(service.diagnosticsSnapshot.failureCategory, 'none');

      // Network & Play Services errors disguised as canceled must not become AuthCancelled.
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: 'Network error StatusCode: 7 during credential fetch',
      );
      await expectLater(
        service.authenticate,
        throwsA(isA<AuthNetworkFailure>()),
      );
      expect(service.diagnosticsSnapshot.failureCategory, 'network');

      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: 'Google Play Services update required',
      );
      await expectLater(
        service.authenticate,
        throwsA(isA<AuthPlayServicesFailure>()),
      );
      expect(service.diagnosticsSnapshot.failureCategory, 'play_services');
    });

    test('Maps Credential Manager canceled error cleanly with sanitized description and Play hints', () async {
      final GoogleAuthService service = GoogleAuthService(platform: platform);
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: 'Credential cancelled token=secretToken999 user=tester.account@gmail.com',
      );

      await expectLater(service.authenticate, throwsA(isA<AuthCancelled>()));
      final AuthDiagnosticSnapshot snap = service.diagnosticsSnapshot;
      expect(snap.initializationCompleted, isTrue);
      expect(snap.stage, 'authenticate');
      expect(snap.googleSignInErrorCode, 'canceled');
      expect(snap.accountReturned, isFalse);
      expect(snap.idTokenReceived, isFalse);
      expect(snap.exceptionDescription.contains('secretToken999'), isFalse);
      expect(
        snap.exceptionDescription.contains('tester.account@gmail.com'),
        isFalse,
      );
    });

    testWidgets(
      'LoginScreen displays safe failure diagnostic summary without exposing secrets',
      (WidgetTester tester) async {
        final GoogleAuthService service = GoogleAuthService(platform: platform);
        platform.authenticateError = const GoogleSignInException(
          code: GoogleSignInExceptionCode.unknownError,
          description:
              'No credential available: [28444] Developer console error',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              googleAuthServiceProvider.overrideWithValue(service),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const LoginScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Continue with Google'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('login-auth-diagnostic-line')),
          findsOneWidget,
        );
        expect(find.textContaining('Stage: authenticate'), findsOneWidget);
        expect(find.textContaining('secret-'), findsNothing);
      },
    );

    test('Maps tester / OAuth access_denied scope failure to AuthScopeDenied cleanly', () async {
      final GoogleAuthService service = GoogleAuthService(platform: platform);
      await service.authenticate();
      expect(service.diagnosticsSnapshot.idTokenReceived, isTrue);

      platform.scopeError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'Authorization failed: access_denied (403)',
      );
      await expectLater(service.requestScopes, throwsA(isA<AuthScopeDenied>()));
      final AuthDiagnosticSnapshot snap = service.diagnosticsSnapshot;
      expect(snap.stage, 'request_scopes');
      expect(snap.scopesGranted, isFalse);
      expect(snap.failureCategory, 'scope_denied');
    });

    test('Records token-free diagnostics on success and sanitizes sensitive log messages', () async {
      final GoogleAuthService service = GoogleAuthService(platform: platform);
      await service.authenticate();
      await service.requestScopes();
      service.recordSheetsDiagnostics(ok: true);

      final AuthDiagnosticSnapshot snap = service.diagnosticsSnapshot;
      expect(snap.serverClientIdConfigured, isTrue);
      expect(snap.idTokenReceived, isTrue);
      expect(snap.scopesGranted, isTrue);
      expect(snap.sheetsAccessOk, isTrue);
      expect(snap.failureCategory, 'none');

      final String sanitized = sanitizeLogMessage(
        'Bearer ya29.supersecretTokenValue_123456 user=tester.account@gmail.com',
      );
      expect(sanitized.contains('ya29.'), isFalse);
      expect(sanitized.contains('tester.account@gmail.com'), isFalse);
    });

    testWidgets(
      'TestingScreen displays safe Authentication Diagnostics without secrets',
      (WidgetTester tester) async {
        final GoogleAuthService service = GoogleAuthService(platform: platform);
        await service.authenticate();
        await service.requestScopes();

        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              connectivityMonitorProvider.overrideWithValue(
                ConnectivityMonitor(probe: () async => true),
              ),
              expenseDataProvider.overrideWith(() => _StubDataController()),
            ],
            child: MaterialApp(
              theme: buildLightTheme(),
              home: const TestingScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('testing-auth-client-config')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('Authentication Diagnostics'), findsOneWidget);
        expect(find.textContaining('secret-id-token-xyz'), findsNothing);
        expect(find.textContaining('secret-access-token-abc'), findsNothing);
        expect(find.textContaining('tester.account@gmail.com'), findsNothing);
      },
    );
  });
}
