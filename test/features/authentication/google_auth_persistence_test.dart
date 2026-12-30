import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
// ignore: depend_on_referenced_packages
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:googleapis_auth/googleapis_auth.dart' as google_auth;
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/core/errors/auth_failure.dart';
import 'package:expense_journal_budget/core/storage/cache_config.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/features/authentication/auth_controller.dart';
import 'package:expense_journal_budget/features/authentication/auth_state.dart';
import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/services/google_auth_service.dart';

class _FakeGoogleSignInPlatform extends GoogleSignInPlatform {
  _FakeGoogleSignInPlatform() : super();

  int initCalls = 0;
  int attemptLightweightCalls = 0;
  int authenticateCalls = 0;
  int signOutCalls = 0;
  int disconnectCalls = 0;
  int silentAuthCalls = 0;
  int promptedAuthCalls = 0;
  final List<String> clearedTokens = <String>[];

  GoogleSignInUserData? platformUser = const GoogleSignInUserData(
    id: 'uid-real-1',
    email: 'deepak@gmail.com',
    displayName: 'Deepak',
    photoUrl: 'https://example.com/avatar.png',
  );
  bool scopeGranted = true;
  bool throwSocketOnSilentAuth = false;
  bool throwOnDisconnect = false;
  Object? nextAuthenticateError;
  Completer<void>? pendingSignOutCompleter;
  int signOutAwaitCompleted = 0;
  String nextAccessToken = 'oauth-token-1';

  @override
  Future<void> init(InitParameters params) async {
    initCalls++;
  }

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) {
    attemptLightweightCalls++;
    return Future<AuthenticationResults?>.value(null);
  }

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    authenticateCalls++;
    if (nextAuthenticateError != null) {
      final Object err = nextAuthenticateError!;
      nextAuthenticateError = null;
      throw err;
    }
    final GoogleSignInUserData? user = platformUser;
    if (user == null) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: 'Cancelled by user',
      );
    }
    scopeGranted = true;
    return AuthenticationResults(
      user: user,
      authenticationTokens: const AuthenticationTokenData(
        idToken: 'fake-id-token',
      ),
    );
  }

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    if (params.request.promptIfUnauthorized) {
      promptedAuthCalls++;
      scopeGranted = true;
    } else {
      silentAuthCalls++;
    }
    if (throwSocketOnSilentAuth && !params.request.promptIfUnauthorized) {
      throw const SocketException('Offline');
    }
    if (!scopeGranted) {
      return null;
    }
    return ClientAuthorizationTokenData(accessToken: nextAccessToken);
  }

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async => null;

  @override
  Future<void> clearAuthorizationToken(
    ClearAuthorizationTokenParams params,
  ) async {
    clearedTokens.add(params.accessToken);
    nextAccessToken = 'oauth-token-refreshed';
  }

  @override
  Future<void> signOut(SignOutParams params) async {
    final Completer<void>? gate = pendingSignOutCompleter;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    signOutCalls++;
    signOutAwaitCompleted++;
  }

  @override
  Future<void> disconnect(DisconnectParams params) async {
    disconnectCalls++;
    if (throwOnDisconnect) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'Network unavailable during revoke',
      );
    }
    scopeGranted = false;
  }
}

class _TestableGoogleAuthService extends GoogleAuthService {
  _TestableGoogleAuthService({required GoogleSignInPlatform platform})
    : super(platform: platform);

  bool online = true;
  String driveEmailResult = 'deepak@gmail.com';

  @override
  Future<String> verifyDriveAccess({bool allowPrompt = false}) async {
    return driveEmailResult;
  }

  @override
  Future<bool> hasNetworkConnectivity() async => online;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group('Persistent Google Sign-In across closures & restarts', () {
    late DateTime fakeNow;
    late _FakeGoogleSignInPlatform fakePlatform;
    late SharedPreferences prefs;

    setUp(() async {
      GoogleAuthService.resetForTesting();
      fakePlatform = _FakeGoogleSignInPlatform();
      GoogleSignInPlatform.instance = fakePlatform;
      fakeNow = DateTime.utc(2026, 12, 12, 10, 0, 0);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'onboarding_complete': true,
      });
      prefs = await SharedPreferences.getInstance();
    });

    Future<ProviderContainer> bootApp(
      WidgetTester tester, {
      required _TestableGoogleAuthService authService,
      required SharedPreferencesCacheManager cacheManager,
    }) async {
      final container = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => fakeNow),
          cacheManagerProvider.overrideWithValue(cacheManager),
          googleAuthServiceProvider.overrideWithValue(authService),
        ],
      );
      addTearDown(container.dispose);
      container.read(authControllerProvider);
      await tester.pump();
      await tester.pump();
      return container;
    }

    Future<String> resolveRoute(
      WidgetTester tester,
      ProviderContainer container,
      SharedPreferencesCacheManager cacheManager,
    ) async {
      final GoRouter router = createAppRouter(
        initialLocation: '/splash',
        authState: () => container.read(authControllerProvider),
        cacheManager: () => cacheManager,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return router.routerDelegate.currentConfiguration.uri.path;
    }

    testWidgets(
      'First launch stays on /login without triggering account picker; login saves session; 6 subsequent cold launches go straight to /home with zero account picker; manual logout re-enables account selection',
      (WidgetTester tester) async {
        // 1. Fresh install cold launch -> /login, zero automatic Google prompts.
        final initialCache = SharedPreferencesCacheManager(prefs);
        final firstBootService = _TestableGoogleAuthService(
          platform: fakePlatform,
        );
        final firstContainer = await bootApp(
          tester,
          authService: firstBootService,
          cacheManager: initialCache,
        );

        expect(
          firstContainer.read(authControllerProvider),
          isA<AuthSignedOut>(),
        );
        expect(fakePlatform.initCalls, 1);
        expect(fakePlatform.attemptLightweightCalls, 0);
        expect(fakePlatform.authenticateCalls, 0);
        expect(
          await resolveRoute(tester, firstContainer, initialCache),
          '/login',
        );

        // 2. Explicit user login triggers interactive Google account selection once.
        await firstContainer.read(authControllerProvider.notifier).signIn();
        expect(fakePlatform.authenticateCalls, 1);
        expect(
          firstContainer.read(authControllerProvider),
          isA<AuthSignedIn>(),
        );

        await initialCache.saveAccountConnection(
          AccountSpreadsheetConnection(
            accountId: 'uid-real-1',
            accountEmail: 'deepak@gmail.com',
            spreadsheetId: 'sheet-persistent-1',
            spreadsheetName: 'Expenses_2026',
            financialYear: 2026,
            lastValidatedAt: fakeNow,
          ),
        );

        // 3. Simulate 6 close-and-reopen cycles + device restart over several days (< 10 days).
        for (int launch = 1; launch <= 6; launch++) {
          fakeNow = fakeNow.add(
            Duration(hours: launch == 1 ? 2 : 24),
          ); // cumulative ~5 days < 10 days
          GoogleAuthService.resetForTesting();
          final freshCache = SharedPreferencesCacheManager(prefs);
          final launchService = _TestableGoogleAuthService(
            platform: fakePlatform,
          );
          final launchContainer = await bootApp(
            tester,
            authService: launchService,
            cacheManager: freshCache,
          );

          final AuthState authState = launchContainer.read(
            authControllerProvider,
          );
          expect(authState, isA<AuthSignedIn>());
          expect(authState.account?.email, 'deepak@gmail.com');
          expect(authState.account?.displayName, 'Deepak');
          expect(fakePlatform.attemptLightweightCalls, 0);
          expect(fakePlatform.authenticateCalls, 1); // still only from step 2!
          expect(
            await resolveRoute(tester, launchContainer, freshCache),
            '/home',
          );

          // Restored session can silently obtain a real OAuth AuthClient without UI.
          final google_auth.AuthClient client = await launchService
              .authorizedClient();
          expect(client.credentials.accessToken.data, 'oauth-token-1');
          client.close();
        }

        // 4. Manual logout terminates session, calls SDK signOut, returns to /login,
        //    and next login triggers Google account selection again.
        GoogleAuthService.resetForTesting();
        final logoutCache = SharedPreferencesCacheManager(prefs);
        final logoutService = _TestableGoogleAuthService(
          platform: fakePlatform,
        );
        final logoutContainer = await bootApp(
          tester,
          authService: logoutService,
          cacheManager: logoutCache,
        );
        expect(
          logoutContainer.read(authControllerProvider),
          isA<AuthSignedIn>(),
        );

        await logoutContainer.read(authControllerProvider.notifier).signOut();
        expect(
          logoutContainer.read(authControllerProvider),
          isA<AuthSignedOut>(),
        );
        expect(fakePlatform.signOutCalls, 1);
        expect(prefs.getString('session_status'), 'signed_out');
        expect(prefs.getString('authenticated_account_id'), isNull);
        expect(
          await resolveRoute(tester, logoutContainer, logoutCache),
          '/login',
        );

        // Next cold launch after manual logout stays on /login with 0 auto popups.
        GoogleAuthService.resetForTesting();
        final postLogoutCache = SharedPreferencesCacheManager(prefs);
        final postLogoutService = _TestableGoogleAuthService(
          platform: fakePlatform,
        );
        final postLogoutContainer = await bootApp(
          tester,
          authService: postLogoutService,
          cacheManager: postLogoutCache,
        );
        expect(
          postLogoutContainer.read(authControllerProvider),
          isA<AuthSignedOut>(),
        );
        expect(fakePlatform.attemptLightweightCalls, 0);
        expect(
          await resolveRoute(tester, postLogoutContainer, postLogoutCache),
          '/login',
        );

        // Explicit login after manual logout prompts Google account selection again.
        await postLogoutContainer
            .read(authControllerProvider.notifier)
            .signIn();
        expect(fakePlatform.authenticateCalls, 2);
        expect(
          postLogoutContainer.read(authControllerProvider),
          isA<AuthSignedIn>(),
        );
      },
    );

    testWidgets(
      'Offline launch within 10 days keeps user logged in (even before picking a sheet) and silently upgrades when back online without UI',
      (WidgetTester tester) async {
        final seedCache = SharedPreferencesCacheManager(prefs);
        await seedCache.setAuthenticatedAccountId('uid-real-1');
        await seedCache.setConnectedAccountEmail('deepak@gmail.com');
        await seedCache.setAccountDisplayName('Deepak');
        await seedCache.setSessionStatus('active');
        await seedCache.setLoginTimestamp(fakeNow);
        await seedCache.setLastActiveTimestamp(fakeNow);

        fakeNow = fakeNow.add(const Duration(days: 2));
        fakePlatform.throwSocketOnSilentAuth = true;
        final service = _TestableGoogleAuthService(platform: fakePlatform)
          ..online = false;

        final container = await bootApp(
          tester,
          authService: service,
          cacheManager: SharedPreferencesCacheManager(prefs),
        );

        final AuthState authState = container.read(authControllerProvider);
        expect(authState, isA<AuthSignedIn>());
        expect((authState as AuthSignedIn).user, isA<CachedGoogleAccount>());
        expect(fakePlatform.attemptLightweightCalls, 0);
        // Google session stays authenticated; routes to /select-spreadsheet because no sheet is picked yet.
        expect(
          await resolveRoute(
            tester,
            container,
            SharedPreferencesCacheManager(prefs),
          ),
          '/select-spreadsheet',
        );

        // Network returns on resume -> upgrades silently via Play Services without picker.
        fakePlatform.throwSocketOnSilentAuth = false;
        service.online = true;
        final bool resumedValid = await container
            .read(authControllerProvider.notifier)
            .handleAppResumed();
        expect(resumedValid, isTrue);
        final AuthState resumedState = container.read(authControllerProvider);
        expect(resumedState, isA<AuthSignedIn>());
        expect(
          (resumedState as AuthSignedIn).user,
          isA<RestoredGoogleAccount>(),
        );
        expect(fakePlatform.attemptLightweightCalls, 0);
      },
    );

    testWidgets(
      'Handles temporary [16] Account reauth failed, awaited logout-before-login, repeated login attempts, and failed SDK disconnect consistency',
      (WidgetTester tester) async {
        final cache = SharedPreferencesCacheManager(prefs);
        final service = _TestableGoogleAuthService(platform: fakePlatform);
        final container = await bootApp(
          tester,
          authService: service,
          cacheManager: cache,
        );

        // 1. Temporary [16] Account reauth failed on first sign-in attempt:
        //    surfaces AuthReauthFailure, resets Credential Manager state, keeps
        //    AuthSignedOut (not stale AuthNeedsAuthorization), then recovers on retry.
        fakePlatform.nextAuthenticateError = const GoogleSignInException(
          code: GoogleSignInExceptionCode.canceled,
          description: '[16] Account reauth failed.',
        );
        await container.read(authControllerProvider.notifier).signIn();
        final AuthState afterReauthErr = container.read(authControllerProvider);
        expect(afterReauthErr, isA<AuthSignedOut>());
        expect((afterReauthErr as AuthSignedOut).failure, isA<AuthReauthFailure>());
        expect(service.account, isNull);
        expect(fakePlatform.signOutCalls, 1);

        // Manual retry succeeds cleanly on the next tap.
        await container.read(authControllerProvider.notifier).signIn();
        expect(container.read(authControllerProvider), isA<AuthSignedIn>());
        expect(fakePlatform.authenticateCalls, 2);

        // 2. Repeated login via reconnect() signs out stale SDK session before re-authenticating.
        await container.read(authControllerProvider.notifier).reconnect();
        expect(container.read(authControllerProvider), isA<AuthSignedIn>());
        expect(fakePlatform.signOutCalls, 2);
        expect(fakePlatform.authenticateCalls, 3);

        // 3. Explicit signOut() awaits platform signOut before emitting final AuthSignedOut,
        //    and subsequent login works immediately without race.
        final Completer<void> signOutGate = Completer<void>();
        fakePlatform.pendingSignOutCompleter = signOutGate;
        final Future<void> signOutFuture = container
            .read(authControllerProvider.notifier)
            .signOut();
        await tester.pump();
        expect(container.read(authControllerProvider), isA<AuthBusy>());
        expect(fakePlatform.signOutAwaitCompleted, 2);
        signOutGate.complete();
        fakePlatform.pendingSignOutCompleter = null;
        await signOutFuture;
        expect(fakePlatform.signOutAwaitCompleted, 3);
        expect(container.read(authControllerProvider), isA<AuthSignedOut>());
        expect(cache.sessionStatus, 'signed_out');
        expect(cache.authenticatedAccountId, isNull);

        await container.read(authControllerProvider.notifier).signIn();
        expect(container.read(authControllerProvider), isA<AuthSignedIn>());

        // 4. Even if SDK disconnect() throws, local session & in-memory account are cleared consistently.
        fakePlatform.throwOnDisconnect = true;
        await container.read(authControllerProvider.notifier).disconnect();
        expect(container.read(authControllerProvider), isA<AuthSignedOut>());
        expect(service.account, isNull);
        expect(cache.sessionStatus, 'signed_out');
        expect(cache.authenticatedAccountId, isNull);
      },
    );
  });
}
