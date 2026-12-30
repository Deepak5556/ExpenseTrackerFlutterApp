import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/errors/auth_failure.dart';
import '../../core/storage/cache_config.dart';
import '../../core/storage/cache_manager.dart';
import '../../services/google_auth_service.dart';
import 'auth_state.dart';

final Provider<GoogleAuthService> googleAuthServiceProvider =
    Provider<GoogleAuthService>((Ref ref) => GoogleAuthService());

final NotifierProvider<AuthController, AuthState> authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);

class AuthController extends Notifier<AuthState> {
  late final GoogleAuthService _service;
  late final CacheManager _cacheManager;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _subscription;
  bool _onboarding = false;
  bool _isRestoring = false;

  @override
  AuthState build() {
    _service = ref.read(googleAuthServiceProvider);
    _cacheManager = ref.read(cacheManagerProvider);
    ref.onDispose(() => _subscription?.cancel());
    unawaited(_restore());
    return const AuthRestoring();
  }

  DateTime _now() => ref.read(clockProvider)();

  Future<void> _restore() async {
    _isRestoring = true;
    try {
      _onboarding = !_cacheManager.onboardingComplete;
      await _service.initialize();
      _subscription ??= _service.authenticationEvents.listen(
        (GoogleSignInAuthenticationEvent event) {
          switch (event) {
            case GoogleSignInAuthenticationEventSignIn(:final user):
              if (!_isRestoring) {
                unawaited(_handleAccountChanged(user));
              }
            case GoogleSignInAuthenticationEventSignOut():
              if (!_isRestoring &&
                  state is! AuthBusy &&
                  !(state is AuthSignedOut &&
                      (state as AuthSignedOut).failure != null)) {
                state = AuthSignedOut(onboarding: _onboarding);
              }
          }
        },
        onError: (Object _) {
          // Wait: GoogleSignIn.authenticationEvents emits the same platform error
          // shortly after authenticate() throws. Preserve active failures and
          // in-flight interactive flows instead of wiping the error message.
          if (_isRestoring ||
              state is AuthBusy ||
              state is AuthReconnectRequired ||
              (state is AuthSignedOut &&
                  (state as AuthSignedOut).failure != null) ||
              (state is AuthNeedsAuthorization &&
                  (state as AuthNeedsAuthorization).failure != null)) {
            return;
          }
          state = AuthSignedOut(onboarding: _onboarding);
        },
      );

      final DateTime now = _now();
      final bool hasActiveRecord =
          _cacheManager.sessionStatus == 'active' ||
          (_cacheManager.authenticatedAccountId?.isNotEmpty ?? false);

      // Enforce 10-day inactivity timeout BEFORE restoring dashboard access.
      if ((hasActiveRecord && _cacheManager.isInactivityExpired(now)) ||
          _cacheManager.sessionStatus == 'expired' ||
          _cacheManager.hasCorruptedLastActiveTimestamp) {
        await _performAutoTimeoutLogout();
        return;
      }

      // Fresh install or manually signed-out/revoked session: never invoke
      // Android's lightweight flow automatically at launch because it can
      // display the Google One-Tap account picker without user action.
      if (!hasActiveRecord) {
        state = AuthSignedOut(onboarding: _onboarding);
        return;
      }

      final String? savedId = _cacheManager.authenticatedAccountId;
      final String? savedEmail = _cacheManager.connectedAccountEmail;
      if (savedId == null ||
          savedId.isEmpty ||
          savedEmail == null ||
          savedEmail.isEmpty) {
        state = AuthSignedOut(onboarding: _onboarding);
        return;
      }

      GoogleSignInAccount? user;
      bool offlineRestoreMiss = false;
      try {
        user = await _service.restoreSavedSession(
          accountId: savedId,
          email: savedEmail,
          displayName: _cacheManager.accountDisplayName,
          photoUrl: _cacheManager.accountPhotoUrl,
        );
      } on AuthNetworkFailure {
        offlineRestoreMiss = true;
        user = null;
      }

      if (user == null) {
        final bool restoredOffline = await _tryRestoreOfflineSession(
          now: now,
          hasActiveRecord: hasActiveRecord,
          knownOffline: offlineRestoreMiss,
        );
        if (restoredOffline) return;

        // Keep local session metadata intact when online silent restoration
        // cannot verify tokens yet so the 10-day window and sheet choice stay
        // consistent until the user explicitly signs in again.
        state = AuthSignedOut(onboarding: _onboarding);
        return;
      }

      GoogleSignInClientAuthorization? authorization;
      try {
        authorization = await _service.authorizationForScopes();
      } on AuthNetworkFailure {
        if (_hasSavedSpreadsheetForUser(user)) {
          await _persistSignedInAccount(user, now: now);
          state = AuthSignedIn(
            user: user,
            grantedScopes: googleDriveFileScopes,
            tokenTestResult: 'Offline mode',
          );
          return;
        }
        rethrow;
      }

      if (authorization == null) {
        if (hasActiveRecord) {
          await _cacheManager.clearSessionOnLogout(
            clearAccountCache: false,
            status: 'revoked',
          );
        }
        state = AuthNeedsAuthorization(
          user,
          failure: hasActiveRecord ? const AuthPermissionRevoked() : null,
          onboarding: _onboarding,
        );
        return;
      }

      await _persistSignedInAccount(user, now: now);
      state = AuthSignedIn(
        user: user,
        grantedScopes: googleDriveFileScopes,
        tokenTestResult: 'Connected',
      );
    } on AuthFailure catch (failure) {
      final GoogleSignInAccount? user = _service.account;
      state = user == null
          ? AuthSignedOut(failure: failure, onboarding: _onboarding)
          : AuthReconnectRequired(user, failure);
    } catch (_) {
      state = AuthSignedOut(
        failure: const AuthUnknownFailure(),
        onboarding: _onboarding,
      );
    } finally {
      _isRestoring = false;
    }
  }

  bool _hasSavedSpreadsheetForUser(GoogleSignInAccount user) {
    final accountConn =
        _cacheManager.getAccountConnection(user.id) ??
        _cacheManager.getAccountConnection(user.email);
    final String? scopedId = accountConn?.spreadsheetId;
    if (scopedId != null && scopedId.isNotEmpty) return true;
    final String? legacyId = _cacheManager.spreadsheetId;
    if (legacyId == null || legacyId.isEmpty) return false;
    final String? savedId = _cacheManager.authenticatedAccountId;
    final String? savedEmail = _cacheManager.connectedAccountEmail;
    if (savedId != null && savedId.isNotEmpty) {
      return savedId == user.id;
    }
    if (savedEmail != null && savedEmail.isNotEmpty) {
      return savedEmail.toLowerCase() == user.email.toLowerCase();
    }
    return true;
  }

  Future<bool> _tryRestoreOfflineSession({
    required DateTime now,
    required bool hasActiveRecord,
    required bool knownOffline,
  }) async {
    if (!hasActiveRecord || _cacheManager.isInactivityExpired(now)) {
      return false;
    }
    final String? accountId = _cacheManager.authenticatedAccountId;
    final String? email = _cacheManager.connectedAccountEmail;
    if (accountId == null ||
        accountId.isEmpty ||
        email == null ||
        email.isEmpty) {
      return false;
    }
    final bool offline =
        knownOffline || !(await _service.hasNetworkConnectivity());
    if (!offline) return false;

    final CachedGoogleAccount cachedUser = CachedGoogleAccount(
      id: accountId,
      email: email,
      displayName: _cacheManager.accountDisplayName,
      photoUrl: _cacheManager.accountPhotoUrl,
    );
    await _persistSignedInAccount(cachedUser, now: now);
    state = AuthSignedIn(
      user: cachedUser,
      grantedScopes: googleDriveFileScopes,
      tokenTestResult: 'Offline mode',
    );
    return true;
  }

  Future<void> _performAutoTimeoutLogout() async {
    try {
      await _service.initialize();
      await _service.signOut();
    } catch (_) {
      // Clear local session metadata reliably even if SDK signOut fails offline.
    }
    await _cacheManager.clearSessionOnLogout(
      clearAccountCache: true,
      status: 'signed_out',
    );
    state = AuthSignedOut(onboarding: _onboarding);
  }

  Future<void> _handleAccountChanged(GoogleSignInAccount user) async {
    final AuthState current = state;
    if (current is AuthBusy) {
      return;
    }
    if (current is AuthSignedIn && current.user.id == user.id) {
      return;
    }
    try {
      final authorization = await _service.authorizationForScopes();
      if (authorization == null) {
        state = AuthNeedsAuthorization(user, onboarding: _onboarding);
        return;
      }
      try {
        final String result = await _service.verifyDriveAccess();
        await _persistSignedInAccount(user, now: _now());
        state = AuthSignedIn(
          user: user,
          grantedScopes: googleDriveFileScopes,
          tokenTestResult: result,
        );
      } on AuthNetworkFailure {
        if (_hasSavedSpreadsheetForUser(user)) {
          await _persistSignedInAccount(user, now: _now());
          state = AuthSignedIn(
            user: user,
            grantedScopes: googleDriveFileScopes,
            tokenTestResult: 'Offline mode',
          );
        } else {
          rethrow;
        }
      }
    } catch (error) {
      state = AuthReconnectRequired(
        user,
        error is AuthFailure ? error : const AuthUnknownFailure(),
      );
    }
  }

  /// Records active user interaction timestamp while a session is active.
  Future<void> recordActivity() async {
    if (state is AuthSignedIn || _cacheManager.sessionStatus == 'active') {
      await _cacheManager.recordActivity(_now());
    }
  }

  /// Validates inactivity timeout and Google session status when the
  /// application returns to the foreground. Returns true if session remains valid.
  Future<bool> handleAppResumed() async {
    if (_isRestoring || state is AuthBusy) {
      return false;
    }
    final bool hasActiveRecord =
        _cacheManager.sessionStatus == 'active' ||
        (_cacheManager.authenticatedAccountId?.isNotEmpty ?? false);
    if (state is! AuthSignedIn &&
        state is! AuthReconnectRequired &&
        !hasActiveRecord) {
      return false;
    }

    final DateTime now = _now();
    if (_cacheManager.isInactivityExpired(now)) {
      await _performAutoTimeoutLogout();
      return false;
    }

    if (state.account is CachedGoogleAccount) {
      final CachedGoogleAccount cached = state.account as CachedGoogleAccount;
      try {
        final GoogleSignInAccount? restored = await _service
            .restoreSavedSession(
              accountId: cached.id,
              email: cached.email,
              displayName: cached.displayName,
              photoUrl: cached.photoUrl,
            );
        if (restored != null) {
          final authorization = await _service.authorizationForScopes();
          if (authorization == null) {
            await _cacheManager.clearSessionOnLogout(
              clearAccountCache: false,
              status: 'revoked',
            );
            state = AuthNeedsAuthorization(
              restored,
              failure: const AuthPermissionRevoked(),
              onboarding: _onboarding,
            );
            return false;
          }
          await _persistSignedInAccount(restored, now: now);
          state = AuthSignedIn(
            user: restored,
            grantedScopes: googleDriveFileScopes,
            tokenTestResult: 'Connected',
          );
          return true;
        } else if (await _service.hasNetworkConnectivity()) {
          await _cacheManager.clearSessionOnLogout(
            clearAccountCache: true,
            status: 'revoked',
          );
          state = AuthSignedOut(
            failure: const AuthPermissionRevoked(),
            onboarding: _onboarding,
          );
          return false;
        } else {
          await _cacheManager.recordActivity(now);
          return true;
        }
      } on AuthNetworkFailure {
        await _cacheManager.recordActivity(now);
        return true;
      } catch (_) {
        await _cacheManager.recordActivity(now);
        return true;
      }
    }

    try {
      final authorization = await _service.authorizationForScopes();
      if (authorization == null) {
        final GoogleSignInAccount? user = _service.account;
        await _cacheManager.clearSessionOnLogout(
          clearAccountCache: false,
          status: 'revoked',
        );
        if (user != null) {
          state = AuthNeedsAuthorization(
            user,
            failure: const AuthPermissionRevoked(),
            onboarding: _onboarding,
          );
        } else {
          state = AuthSignedOut(onboarding: _onboarding);
        }
        return false;
      }

      await _cacheManager.recordActivity(now);
      if (state is AuthReconnectRequired) {
        final GoogleSignInAccount? user = _service.account;
        if (user != null) {
          final String result = await _service.verifyDriveAccess();
          await _persistSignedInAccount(user, now: now);
          state = AuthSignedIn(
            user: user,
            grantedScopes: googleDriveFileScopes,
            tokenTestResult: result,
          );
        }
      }
      return true;
    } on AuthNetworkFailure {
      await _cacheManager.recordActivity(now);
      return state is AuthSignedIn;
    } on AuthFailure catch (failure) {
      final GoogleSignInAccount? user = _service.account;
      if (failure is AuthPermissionRevoked || failure is AuthTokenExpired) {
        await _cacheManager.clearSessionOnLogout(
          clearAccountCache: false,
          status: 'revoked',
        );
      }
      if (user != null) {
        state = AuthReconnectRequired(user, failure);
      } else {
        state = AuthSignedOut(failure: failure, onboarding: _onboarding);
      }
      return false;
    } catch (_) {
      // Retain current session on transient platform blips inside 7 days.
      await _cacheManager.recordActivity(now);
      return state is AuthSignedIn;
    }
  }

  Future<void> signIn() async {
    if (state is AuthBusy) return;
    final AuthState previous = state;
    final bool onboarding = previous.onboardingRequired;
    state = AuthBusy(
      onboarding: onboarding,
      step: 'Connecting your Google account…',
    );
    try {
      final GoogleSignInAccount user = await _service.authenticate();
      state = AuthBusy(
        onboarding: onboarding,
        step: 'Requesting Drive access…',
      );
      await _service.requestScopes();
      state = AuthBusy(
        onboarding: onboarding,
        step: 'Checking the connection…',
      );
      final String result = await _service.verifyDriveAccess();
      await _persistSignedInAccount(user, isNewLogin: true);
      state = AuthSignedIn(
        user: user,
        grantedScopes: googleDriveFileScopes,
        tokenTestResult: result,
      );
    } on AuthFailure catch (failure) {
      final GoogleSignInAccount? user = _service.account;
      if (user != null &&
          (failure is AuthTokenExpired || failure is AuthPermissionRevoked)) {
        state = AuthReconnectRequired(user, failure);
      } else {
        state = user == null
            ? AuthSignedOut(failure: failure, onboarding: onboarding)
            : AuthNeedsAuthorization(
                user,
                failure: failure,
                onboarding: onboarding,
              );
      }
    } catch (_) {
      state = AuthSignedOut(
        failure: const AuthUnknownFailure(),
        onboarding: onboarding,
      );
    }
  }

  Future<void> authorizeAndContinue() async {
    if (state is AuthBusy) return;
    final AuthState previous = state;
    final GoogleSignInAccount? user = previous.account;
    if (user == null) return signIn();
    state = AuthBusy(
      onboarding: previous.onboardingRequired,
      step: 'Requesting Drive access…',
    );
    try {
      await _service.requestScopes();
      final String result = await _service.verifyDriveAccess();
      await _persistSignedInAccount(user);
      state = AuthSignedIn(
        user: user,
        grantedScopes: googleDriveFileScopes,
        tokenTestResult: result,
      );
    } on AuthFailure catch (failure) {
      state = failure is AuthTokenExpired || failure is AuthPermissionRevoked
          ? AuthReconnectRequired(user, failure)
          : AuthNeedsAuthorization(
              user,
              failure: failure,
              onboarding: previous.onboardingRequired,
            );
    } catch (_) {
      state = AuthNeedsAuthorization(
        user,
        failure: const AuthUnknownFailure(),
        onboarding: previous.onboardingRequired,
      );
    }
  }

  Future<void> reconnect() async {
    if (state is AuthBusy) return;
    state = const AuthBusy(onboarding: false, step: 'Reconnecting to Google…');
    try {
      final GoogleSignInAccount user = await _service.reconnect();
      await _service.requestScopes();
      final String result = await _service.verifyDriveAccess();
      await _persistSignedInAccount(user, isNewLogin: true);
      state = AuthSignedIn(
        user: user,
        grantedScopes: googleDriveFileScopes,
        tokenTestResult: result,
      );
    } on AuthFailure catch (failure) {
      final GoogleSignInAccount? user = _service.account;
      state = user == null
          ? AuthSignedOut(failure: failure)
          : AuthReconnectRequired(user, failure);
    } catch (_) {
      final GoogleSignInAccount? user = _service.account;
      state = user == null
          ? const AuthSignedOut(failure: AuthUnknownFailure())
          : AuthReconnectRequired(user, const AuthUnknownFailure());
    }
  }

  Future<void> _persistSignedInAccount(
    GoogleSignInAccount user, {
    DateTime? now,
    bool isNewLogin = false,
  }) async {
    final String? previousAccountId = _cacheManager.authenticatedAccountId;
    final String? previousEmail = _cacheManager.connectedAccountEmail;
    final bool switchedAccount =
        (previousAccountId != null &&
            previousAccountId.isNotEmpty &&
            previousAccountId != user.id) ||
        (previousEmail != null &&
            previousEmail.isNotEmpty &&
            previousEmail.toLowerCase() != user.email.toLowerCase());

    final AccountSpreadsheetConnection? conn =
        _cacheManager.getAccountConnection(user.id) ??
        _cacheManager.getAccountConnection(user.email);
    if (conn != null && conn.connectionStatus == 'connected') {
      await _cacheManager.setSpreadsheetId(conn.spreadsheetId);
      await _cacheManager.setSpreadsheetName(conn.spreadsheetName);
      await _cacheManager.setSelectedFinancialYear(conn.financialYear);
    } else if (switchedAccount ||
        (conn != null && conn.connectionStatus != 'connected')) {
      await _cacheManager.clearSpreadsheetConnectionOnly();
    }

    final DateTime stamp = now ?? _now();
    await _cacheManager.setAuthenticatedAccountId(user.id);
    await _cacheManager.setConnectedAccountEmail(user.email);
    await _cacheManager.setAccountDisplayName(user.displayName);
    await _cacheManager.setAccountPhotoUrl(user.photoUrl);
    await _cacheManager.setSessionStatus('active');
    if (isNewLogin || switchedAccount || _cacheManager.loginTimestamp == null) {
      await _cacheManager.setLoginTimestamp(stamp);
    }
    await _cacheManager.recordActivity(stamp);
  }

  /// Handles 401/403 token or grant revocation detected during Drive/Sheets calls.
  Future<void> handleRevokedAuthorization([AuthFailure? failure]) async {
    final GoogleSignInAccount? user = state.account ?? _service.account;
    await _cacheManager.clearSessionOnLogout(
      clearAccountCache: false,
      status: 'revoked',
    );
    if (user != null && user is! CachedGoogleAccount) {
      state = AuthReconnectRequired(
        user,
        failure ?? const AuthPermissionRevoked(),
      );
    } else {
      state = AuthSignedOut(
        failure: failure ?? const AuthPermissionRevoked(),
        onboarding: _onboarding,
      );
    }
  }

  Future<void> signOut() async {
    if (state is AuthBusy) return;
    state = AuthBusy(onboarding: _onboarding, step: 'Signing out…');
    try {
      await _service.signOut();
    } catch (_) {
      // Proceed with local session clearing cleanly.
    } finally {
      await _cacheManager.clearSessionOnLogout(
        clearAccountCache: true,
        status: 'signed_out',
      );
      state = AuthSignedOut(onboarding: _onboarding);
    }
  }

  Future<void> disconnect() async {
    if (state is AuthBusy) return;
    state = AuthBusy(
      onboarding: _onboarding,
      step: 'Disconnecting Google account…',
    );
    try {
      await _service.disconnect();
    } catch (_) {
      // Proceed with local session clearing cleanly.
    } finally {
      await _cacheManager.clearSessionOnLogout(
        clearAccountCache: true,
        status: 'signed_out',
      );
      state = AuthSignedOut(onboarding: _onboarding);
    }
  }

  Future<void> completeOnboarding() async {
    await _cacheManager.setOnboardingComplete(true);
    _onboarding = false;
    final AuthState current = state;
    if (current is AuthSignedOut) {
      state = AuthSignedOut(failure: current.failure);
    } else if (current is AuthNeedsAuthorization) {
      state = AuthNeedsAuthorization(current.user, failure: current.failure);
    }
  }
}
