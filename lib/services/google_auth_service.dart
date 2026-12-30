import 'dart:async';
import 'dart:io';

import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
// Reuses the transitive platform interface already pinned by google_sign_in 7.x.
// ignore: depend_on_referenced_packages
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as google_auth;

import '../core/errors/app_failure.dart' show sanitizeLogMessage;
import '../core/errors/auth_failure.dart';

const List<String> googleDriveFileScopes = <String>[
  'https://www.googleapis.com/auth/drive.file',
];

const String _defaultGoogleServerClientId =
    '1009502761295-dfhpo72p2i4fupeocufk9l0ke57nc0pv.apps.googleusercontent.com';

/// Lightweight non-sensitive account identity used only when the device starts
/// offline inside the valid 10-day inactivity window before the platform SDK can
/// contact Google Play Services to mint a fresh ID token.
///
/// SECURITY: Contains zero credentials, passwords, or OAuth tokens.
class CachedGoogleAccount implements GoogleSignInAccount {
  const CachedGoogleAccount({
    required this.id,
    required this.email,
    this.displayName,
    this.photoUrl,
  });

  @override
  final String id;

  @override
  final String email;

  @override
  final String? displayName;

  @override
  final String? photoUrl;

  @override
  GoogleSignInAuthentication get authentication =>
      const GoogleSignInAuthentication(idToken: null);

  @override
  GoogleSignInAuthorizationClient get authorizationClient =>
      throw const AuthNetworkFailure(
        'Offline cached session cannot issue authorization tokens without reconnecting.',
      );
}

/// Non-sensitive Google account identity restored silently via Play Services
/// authorization without displaying Credential Manager's account chooser.
///
/// SECURITY: Contains zero passwords, OAuth access tokens, or refresh tokens.
class RestoredGoogleAccount implements GoogleSignInAccount {
  const RestoredGoogleAccount({
    required this.id,
    required this.email,
    this.displayName,
    this.photoUrl,
  });

  @override
  final String id;

  @override
  final String email;

  @override
  final String? displayName;

  @override
  final String? photoUrl;

  @override
  GoogleSignInAuthentication get authentication =>
      const GoogleSignInAuthentication(idToken: null);

  @override
  GoogleSignInAuthorizationClient get authorizationClient =>
      GoogleSignIn.instance.authorizationClient;
}

/// Safe, non-sensitive OAuth diagnostic telemetry kept strictly in memory.
///
/// SECURITY: Never stores access tokens, refresh tokens, ID tokens, OAuth
/// client secrets, emails, or personal financial data.
@immutable
class AuthDiagnosticSnapshot {
  const AuthDiagnosticSnapshot({
    this.stage = 'idle',
    this.exceptionType = 'None',
    this.googleSignInErrorCode = 'None',
    this.exceptionDescription = '',
    this.failureCategory = 'none',
    this.initializationCompleted = false,
    this.accountReturned,
    this.idTokenReceived,
    this.scopesGranted,
    this.driveAccessOk,
    this.sheetsAccessOk,
    this.serverClientIdConfigured = true,
    this.serverClientIdSource = 'default',
    this.updatedAt,
  });

  final String stage;
  final String exceptionType;
  final String googleSignInErrorCode;
  final String exceptionDescription;
  final String failureCategory;
  final bool initializationCompleted;
  final bool? accountReturned;
  final bool? idTokenReceived;
  final bool? scopesGranted;
  final bool? driveAccessOk;
  final bool? sheetsAccessOk;
  final bool serverClientIdConfigured;
  final String serverClientIdSource;
  final DateTime? updatedAt;

  AuthDiagnosticSnapshot copyWith({
    String? stage,
    String? exceptionType,
    String? googleSignInErrorCode,
    String? exceptionDescription,
    String? failureCategory,
    bool? initializationCompleted,
    bool? accountReturned,
    bool clearAccountReturned = false,
    bool? idTokenReceived,
    bool clearIdToken = false,
    bool? scopesGranted,
    bool clearScopesGranted = false,
    bool? driveAccessOk,
    bool clearDriveAccess = false,
    bool? sheetsAccessOk,
    bool clearSheetsAccess = false,
    bool? serverClientIdConfigured,
    String? serverClientIdSource,
    DateTime? updatedAt,
  }) {
    return AuthDiagnosticSnapshot(
      stage: stage ?? this.stage,
      exceptionType: exceptionType ?? this.exceptionType,
      googleSignInErrorCode:
          googleSignInErrorCode ?? this.googleSignInErrorCode,
      exceptionDescription: exceptionDescription ?? this.exceptionDescription,
      failureCategory: failureCategory ?? this.failureCategory,
      initializationCompleted:
          initializationCompleted ?? this.initializationCompleted,
      accountReturned: clearAccountReturned
          ? null
          : (accountReturned ?? this.accountReturned),
      idTokenReceived: clearIdToken
          ? null
          : (idTokenReceived ?? this.idTokenReceived),
      scopesGranted: clearScopesGranted
          ? null
          : (scopesGranted ?? this.scopesGranted),
      driveAccessOk: clearDriveAccess
          ? null
          : (driveAccessOk ?? this.driveAccessOk),
      sheetsAccessOk: clearSheetsAccess
          ? null
          : (sheetsAccessOk ?? this.sheetsAccessOk),
      serverClientIdConfigured:
          serverClientIdConfigured ?? this.serverClientIdConfigured,
      serverClientIdSource: serverClientIdSource ?? this.serverClientIdSource,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// Keeps Google credentials in the platform sign-in SDK. No token is persisted
/// by this app or included in logs, errors, or UI.
class GoogleAuthService {
  GoogleAuthService({GoogleSignIn? signIn, GoogleSignInPlatform? platform})
    : _signIn = signIn ?? GoogleSignIn.instance,
      _platformOverride = platform;

  final GoogleSignIn _signIn;
  final GoogleSignInPlatform? _platformOverride;
  GoogleSignInPlatform get _platform =>
      _platformOverride ?? GoogleSignInPlatform.instance;

  static Future<void>? _initialization;
  static Future<GoogleSignInAccount?>? _lightweightRestore;
  static bool _lightweightRestoreCompleted = false;
  static GoogleSignInAccount? _account;
  static StreamSubscription<GoogleSignInAuthenticationEvent>? _events;
  static GoogleSignInClientAuthorization? _startupRestoredAuth;
  static String? _lastAccessToken;
  static AuthDiagnosticSnapshot _diagnostics = const AuthDiagnosticSnapshot();

  GoogleSignInAccount? get account => _account;
  AuthDiagnosticSnapshot get diagnosticsSnapshot => _diagnostics;
  Stream<GoogleSignInAuthenticationEvent> get authenticationEvents =>
      _signIn.authenticationEvents;

  @visibleForTesting
  static void resetForTesting() {
    _initialization = null;
    _lightweightRestore = null;
    _lightweightRestoreCompleted = false;
    _account = null;
    _startupRestoredAuth = null;
    _lastAccessToken = null;
    _diagnostics = const AuthDiagnosticSnapshot();
    unawaited(_events?.cancel());
    _events = null;
  }

  void recordSheetsDiagnostics({required bool ok, Object? error}) {
    final AuthDiagnosticSnapshot prev = _diagnostics;
    _diagnostics = prev.copyWith(
      stage: ok ? prev.stage : 'sheets_access',
      sheetsAccessOk: ok,
      exceptionType: ok ? 'None' : error?.runtimeType.toString() ?? 'Unknown',
      failureCategory: ok ? 'none' : 'sheets_failed',
      updatedAt: DateTime.now(),
    );
    if (ok) {
      _logStage('sheets_access', note: 'sheetsOk=true');
    } else if (error != null) {
      _logStage(
        'sheets_access',
        note:
            'sheetsOk=false type=${error.runtimeType} ${sanitizeLogMessage(error)}',
      );
    }
  }

  Future<void> initialize() {
    return _initialization ??= _initialize().catchError((Object error) {
      _initialization = null;
      throw error;
    });
  }

  Future<void> _initialize() async {
    final String envServerClientId = const String.fromEnvironment(
      'GOOGLE_SERVER_CLIENT_ID',
    ).trim();
    final bool usesEnv = envServerClientId.isNotEmpty;
    final String serverClientId = usesEnv
        ? envServerClientId
        : _defaultGoogleServerClientId;
    final bool validServerClientId =
        serverClientId.isNotEmpty &&
        serverClientId.endsWith('.apps.googleusercontent.com');
    _diagnostics = _diagnostics.copyWith(
      stage: 'initialize',
      initializationCompleted: false,
      serverClientIdConfigured: validServerClientId,
      serverClientIdSource: usesEnv ? 'dart-define' : 'default',
      updatedAt: DateTime.now(),
    );
    if (!validServerClientId) {
      final AuthFailure configFailure = const AuthConfigurationFailure(
        'Google authentication configuration error: missing or invalid Web OAuth Client ID.',
      );
      _recordFailureDiagnostics(
        stage: 'initialize',
        error: configFailure,
        mapped: configFailure,
      );
      throw configFailure;
    }
    await _signIn.initialize(serverClientId: serverClientId);
    _diagnostics = _diagnostics.copyWith(
      initializationCompleted: true,
      updatedAt: DateTime.now(),
    );
    _logStage(
      'initialize',
      note:
          'source=${_diagnostics.serverClientIdSource} configured=${_diagnostics.serverClientIdConfigured}',
    );
    _events ??= _signIn.authenticationEvents.listen(
      (GoogleSignInAuthenticationEvent event) {
        _account = switch (event) {
          GoogleSignInAuthenticationEventSignIn(:final user) => user,
          GoogleSignInAuthenticationEventSignOut() => null,
        };
      },
      onError: (Object error) {
        // Deliberately omit token/credential details from UI errors, and never
        // overwrite a more specific failure stage already captured synchronously.
        if (_diagnostics.failureCategory != 'none' &&
            (_diagnostics.stage == 'authenticate' ||
                _diagnostics.stage == 'request_scopes')) {
          return;
        }
        _recordFailureDiagnostics(
          stage: 'auth_events',
          error: error,
          mapped: const AuthUnknownFailure(),
        );
      },
    );
  }

  /// Restores a previously authenticated session silently via Google Play
  /// Services scope authorization for [accountId]/[email], avoiding
  /// `attemptLightweightAuthentication()` which can pop up Credential Manager's
  /// Google account selection bottom sheet on Android launches.
  Future<GoogleSignInAccount?> restoreSavedSession({
    required String accountId,
    required String email,
    String? displayName,
    String? photoUrl,
  }) async {
    await initialize();
    final GoogleSignInAccount? current = _account;
    if (current != null &&
        current is! CachedGoogleAccount &&
        current.email.toLowerCase() == email.toLowerCase()) {
      return current;
    }

    final GoogleSignInClientAuthorization? auth =
        await _clientAuthorizationForIdentity(
          userId: accountId,
          email: email,
          promptIfUnauthorized: false,
        );
    if (auth == null) {
      return null;
    }
    _startupRestoredAuth = auth;
    _lastAccessToken = auth.accessToken;
    _account = RestoredGoogleAccount(
      id: accountId,
      email: email,
      displayName: displayName,
      photoUrl: photoUrl,
    );
    return _account;
  }

  Future<GoogleSignInClientAuthorization?> _clientAuthorizationForIdentity({
    required String? userId,
    required String? email,
    required bool promptIfUnauthorized,
  }) async {
    try {
      final ClientAuthorizationTokenData? tokens = await _platform
          .clientAuthorizationTokensForScopes(
            ClientAuthorizationTokensForScopesParameters(
              request: AuthorizationRequestDetails(
                scopes: googleDriveFileScopes,
                userId: userId,
                email: email,
                promptIfUnauthorized: promptIfUnauthorized,
              ),
            ),
          );
      if (tokens == null || tokens.accessToken.isEmpty) {
        return null;
      }
      _lastAccessToken = tokens.accessToken;
      return GoogleSignInClientAuthorization(accessToken: tokens.accessToken);
    } on GoogleSignInException catch (error) {
      if (promptIfUnauthorized && _isCancellation(error)) {
        throw const AuthScopeDenied();
      }
      throw _mapFailure(error);
    } on SocketException {
      throw const AuthNetworkFailure();
    } catch (error) {
      throw _mapFailure(error);
    }
  }

  Future<GoogleSignInAccount?> restore() async {
    await initialize();
    final GoogleSignInAccount? current = _account;
    if (current != null && current is! CachedGoogleAccount) return current;
    // google_sign_in 7's lightweight flow may display Credential Manager UI on
    // Android. It must therefore run once per process and be shared by every
    // startup consumer, rather than being requested by routing and data sync.
    if (_lightweightRestoreCompleted) return null;

    final Future<GoogleSignInAccount?> attempt = _lightweightRestore ??=
        _restoreOnce();
    try {
      final GoogleSignInAccount? restored = await attempt;
      _lightweightRestoreCompleted = true;
      return restored;
    } catch (_) {
      // A transient network failure should be eligible for one later retry,
      // but a completed null result must not keep reopening account UI.
      _lightweightRestore = null;
      rethrow;
    }
  }

  Future<GoogleSignInAccount?> _restoreOnce() async {
    try {
      final Future<GoogleSignInAccount?>? attempt = _signIn
          .attemptLightweightAuthentication();
      if (attempt != null) {
        final GoogleSignInAccount? restored = await attempt;
        if (restored != null) {
          _account = restored;
        } else if (_account is! CachedGoogleAccount) {
          _account = null;
        }
      } else if (_account == null) {
        try {
          final GoogleSignInAuthenticationEvent event = await _signIn
              .authenticationEvents
              .first
              .timeout(const Duration(milliseconds: 500));
          if (event is GoogleSignInAuthenticationEventSignIn) {
            _account = event.user;
          }
        } catch (_) {
          // No synchronous sign-in event emitted on stream.
        }
      }
      return _account is CachedGoogleAccount ? null : _account;
    } on GoogleSignInException catch (error) {
      if (_isCancellation(error)) return null;
      throw _mapFailure(error);
    } on SocketException {
      throw const AuthNetworkFailure();
    } catch (error) {
      throw _mapFailure(error);
    }
  }

  Future<GoogleSignInAccount> authenticate() async {
    await initialize();

    if (!_signIn.supportsAuthenticate()) {
      throw const AuthUnknownFailure(
        'Google sign-in is not supported on this platform.',
      );
    }

    try {
      // Per google_sign_in 7.x docs, avoid calling authenticate() while a prior
      // platform account session is still active in memory without signing out first.
      final GoogleSignInAccount? priorAccount = _account;
      _account = null;
      _startupRestoredAuth = null;
      if (priorAccount != null && priorAccount is! CachedGoogleAccount) {
        try {
          await _signIn.signOut();
        } catch (_) {}
      }
      _diagnostics = _diagnostics.copyWith(
        stage: 'authenticate',
        exceptionType: 'None',
        googleSignInErrorCode: 'None',
        exceptionDescription: '',
        failureCategory: 'none',
        clearAccountReturned: true,
        updatedAt: DateTime.now(),
      );
      final GoogleSignInAccount user = await _signIn.authenticate();
      final bool hasIdToken =
          (user.authentication.idToken?.isNotEmpty ?? false);
      if (!hasIdToken) {
        _account = null;
        const AuthFailure missingToken = AuthMissingIdTokenFailure();
        _diagnostics = _diagnostics.copyWith(
          accountReturned: true,
          idTokenReceived: false,
        );
        _recordFailureDiagnostics(
          stage: 'authenticate',
          error: missingToken,
          mapped: missingToken,
        );
        throw missingToken;
      }
      _account = user;
      _diagnostics = _diagnostics.copyWith(
        stage: 'authenticate',
        accountReturned: true,
        idTokenReceived: true,
        exceptionType: 'None',
        googleSignInErrorCode: 'None',
        exceptionDescription: '',
        failureCategory: 'none',
        updatedAt: DateTime.now(),
      );
      _logStage('authenticate', note: 'account=true idToken=true');
      return user;
    } on AuthMissingIdTokenFailure {
      rethrow;
    } on GoogleSignInException catch (error) {
      final AuthFailure mapped = _mapFailure(error, stage: 'authenticate');
      _account = null;
      _startupRestoredAuth = null;
      _diagnostics = _diagnostics.copyWith(
        accountReturned: false,
        idTokenReceived: false,
      );
      if (mapped is AuthReauthFailure) {
        // Clear Credential Manager's local state so the next manual sign-in
        // attempt starts clean instead of reusing a broken reauth state.
        try {
          await _signIn.signOut();
        } catch (_) {}
      }
      throw mapped;
    } on SocketException catch (error) {
      final AuthFailure mapped = _mapFailure(error, stage: 'authenticate');
      _account = null;
      _startupRestoredAuth = null;
      _diagnostics = _diagnostics.copyWith(
        accountReturned: false,
        idTokenReceived: false,
      );
      throw mapped;
    } catch (error) {
      final AuthFailure mapped = _mapFailure(error, stage: 'authenticate');
      _account = null;
      _startupRestoredAuth = null;
      _diagnostics = _diagnostics.copyWith(
        accountReturned: false,
        idTokenReceived: false,
      );
      throw mapped;
    }
  }

  /// Convenience for explicit user actions in the existing spreadsheet
  /// connection flow. Account selection and consent are both user initiated.
  Future<GoogleSignInAccount> signIn() async {
    final GoogleSignInAccount user = _account ?? await authenticate();
    await requestScopes();
    return user;
  }

  /// Returns null when the requested scope is not yet granted. This path is
  /// silent and safe to call just before each Google API request.
  Future<GoogleSignInClientAuthorization?> authorizationForScopes() async {
    await initialize();
    GoogleSignInAccount? user = _account;
    if (user is CachedGoogleAccount) {
      user = await restoreSavedSession(
        accountId: user.id,
        email: user.email,
        displayName: user.displayName,
        photoUrl: user.photoUrl,
      );
    }
    if (user == null) return null;
    if (user is RestoredGoogleAccount) {
      final GoogleSignInClientAuthorization? startupCached =
          _startupRestoredAuth;
      if (startupCached != null) {
        _startupRestoredAuth = null;
        return startupCached;
      }
      return _clientAuthorizationForIdentity(
        userId: user.id,
        email: user.email,
        promptIfUnauthorized: false,
      );
    }
    try {
      final GoogleSignInClientAuthorization? auth = await user
          .authorizationClient
          .authorizationForScopes(googleDriveFileScopes);
      if (auth != null) {
        _lastAccessToken = auth.accessToken;
      }
      return auth;
    } on GoogleSignInException catch (error) {
      throw _mapFailure(error);
    } on SocketException {
      throw const AuthNetworkFailure();
    } catch (error) {
      throw _mapFailure(error);
    }
  }

  /// User-initiated OAuth consent. Call only from a tap handler.
  Future<GoogleSignInClientAuthorization> requestScopes() async {
    await initialize();
    GoogleSignInAccount? user = _account;
    if (user is CachedGoogleAccount) {
      user =
          await restoreSavedSession(
            accountId: user.id,
            email: user.email,
            displayName: user.displayName,
            photoUrl: user.photoUrl,
          ) ??
          RestoredGoogleAccount(
            id: user.id,
            email: user.email,
            displayName: user.displayName,
            photoUrl: user.photoUrl,
          );
      _account = user;
    }
    if (user == null) {
      throw const AuthUnknownFailure('Choose a Google account first.');
    }
    if (user is RestoredGoogleAccount) {
      final GoogleSignInClientAuthorization? existing =
          await _clientAuthorizationForIdentity(
            userId: user.id,
            email: user.email,
            promptIfUnauthorized: false,
          );
      if (existing != null) return existing;
      final GoogleSignInClientAuthorization? prompted =
          await _clientAuthorizationForIdentity(
            userId: user.id,
            email: user.email,
            promptIfUnauthorized: true,
          );
      if (prompted == null) {
        const AuthFailure denied = AuthScopeDenied();
        _diagnostics = _diagnostics.copyWith(scopesGranted: false);
        _recordFailureDiagnostics(
          stage: 'request_scopes',
          error: denied,
          mapped: denied,
        );
        throw denied;
      }
      _diagnostics = _diagnostics.copyWith(
        stage: 'request_scopes',
        scopesGranted: prompted.accessToken.isNotEmpty,
        updatedAt: DateTime.now(),
      );
      return prompted;
    }
    try {
      final GoogleSignInClientAuthorization? existing = await user
          .authorizationClient
          .authorizationForScopes(googleDriveFileScopes);
      final GoogleSignInClientAuthorization resolved =
          existing ??
          await user.authorizationClient.authorizeScopes(googleDriveFileScopes);
      _lastAccessToken = resolved.accessToken;
      _diagnostics = _diagnostics.copyWith(
        stage: 'request_scopes',
        scopesGranted: resolved.accessToken.isNotEmpty,
        exceptionType: 'None',
        googleSignInErrorCode: 'None',
        failureCategory: 'none',
        updatedAt: DateTime.now(),
      );
      _logStage(
        'request_scopes',
        note: 'scopes=${resolved.accessToken.isNotEmpty}',
      );
      return resolved;
    } on GoogleSignInException catch (error) {
      _diagnostics = _diagnostics.copyWith(scopesGranted: false);
      if (_isCancellation(error)) {
        const AuthFailure denied = AuthScopeDenied();
        _recordFailureDiagnostics(
          stage: 'request_scopes',
          error: error,
          mapped: denied,
        );
        throw denied;
      }
      throw _mapFailure(error, stage: 'request_scopes');
    } on SocketException catch (error) {
      _diagnostics = _diagnostics.copyWith(scopesGranted: false);
      throw _mapFailure(error, stage: 'request_scopes');
    } catch (error) {
      _diagnostics = _diagnostics.copyWith(scopesGranted: false);
      throw _mapFailure(error, stage: 'request_scopes');
    }
  }

  /// Creates a fresh AuthClient from a just-in-time authorization result.
  Future<google_auth.AuthClient> authorizedClient({
    bool allowPrompt = false,
  }) async {
    await initialize();
    final GoogleSignInClientAuthorization? authorization =
        await authorizationForScopes();
    if (authorization != null) {
      return authorization.authClient(scopes: googleDriveFileScopes);
    }
    if (allowPrompt) {
      final GoogleSignInClientAuthorization prompted = await requestScopes();
      return prompted.authClient(scopes: googleDriveFileScopes);
    }
    throw const AuthScopeDenied();
  }

  /// Harmless Phase 2 connectivity proof: reads only the current user's
  /// Drive profile summary, and returns the visible account name/email.
  Future<String> verifyDriveAccess({bool allowPrompt = false}) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      final google_auth.AuthClient client = await authorizedClient(
        allowPrompt: attempt == 0 && allowPrompt,
      );
      try {
        final drive.About about = await drive.DriveApi(client).about
            .get($fields: 'user')
            .timeout(const Duration(seconds: 20));
        final drive.User? user = about.user;
        _diagnostics = _diagnostics.copyWith(
          stage: 'verify_drive',
          driveAccessOk: true,
          scopesGranted: true,
          exceptionType: 'None',
          googleSignInErrorCode: 'None',
          failureCategory: 'none',
          updatedAt: DateTime.now(),
        );
        _logStage('verify_drive', note: 'driveOk=true');
        return user?.emailAddress ??
            user?.displayName ??
            'Google Drive connected';
      } catch (error) {
        final String message = error.toString().toLowerCase();
        if (message.contains('403') || message.contains('forbidden')) {
          const AuthFailure revoked = AuthPermissionRevoked();
          _diagnostics = _diagnostics.copyWith(driveAccessOk: false);
          _recordFailureDiagnostics(
            stage: 'verify_drive',
            error: error,
            mapped: revoked,
          );
          throw revoked;
        }
        if (message.contains('401') || message.contains('unauthenticated')) {
          if (attempt == 0) {
            final String? staleToken = _lastAccessToken;
            if (staleToken != null && staleToken.isNotEmpty) {
              _lastAccessToken = null;
              try {
                await _platform.clearAuthorizationToken(
                  ClearAuthorizationTokenParams(accessToken: staleToken),
                );
              } catch (_) {}
            }
            continue; // Re-request a fresh token silently once.
          }
          const AuthFailure expired = AuthTokenExpired();
          _diagnostics = _diagnostics.copyWith(driveAccessOk: false);
          _recordFailureDiagnostics(
            stage: 'verify_drive',
            error: error,
            mapped: expired,
          );
          throw expired;
        }
        if (error is SocketException ||
            error is TimeoutException ||
            error is HandshakeException ||
            message.contains('socketexception') ||
            message.contains('clientexception') ||
            message.contains('handshakeexception') ||
            message.contains('failed host lookup') ||
            message.contains('network') ||
            message.contains('timed out')) {
          const AuthFailure netFailure = AuthNetworkFailure();
          _diagnostics = _diagnostics.copyWith(driveAccessOk: false);
          _recordFailureDiagnostics(
            stage: 'verify_drive',
            error: error,
            mapped: netFailure,
          );
          throw netFailure;
        }
        const AuthFailure driveFailure = AuthDriveFailure();
        _diagnostics = _diagnostics.copyWith(driveAccessOk: false);
        _recordFailureDiagnostics(
          stage: 'verify_drive',
          error: error,
          mapped: driveFailure,
        );
        throw driveFailure;
      } finally {
        client.close();
      }
    }
    throw const AuthTokenExpired();
  }

  Future<void> signOut() async {
    await initialize();
    try {
      await _signIn.signOut();
    } catch (error) {
      throw _mapFailure(error);
    } finally {
      _account = null;
      _startupRestoredAuth = null;
      _lastAccessToken = null;
      _lightweightRestore = null;
      _lightweightRestoreCompleted = false;
      _diagnostics = _diagnostics.copyWith(
        stage: 'signed_out',
        clearIdToken: true,
        clearScopesGranted: true,
        clearDriveAccess: true,
        clearSheetsAccess: true,
        updatedAt: DateTime.now(),
      );
    }
  }

  /// Checks whether Google OAuth endpoints are reachable so cold starts can
  /// distinguish offline Credential Manager misses from revoked access.
  Future<bool> hasNetworkConnectivity() async {
    try {
      final List<InternetAddress> result = await InternetAddress.lookup(
        'oauth2.googleapis.com',
      ).timeout(const Duration(seconds: 2));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Revokes the app's Google authorization as well as ending the local session.
  Future<void> disconnect() async {
    await initialize();
    try {
      await _signIn.disconnect();
    } catch (error) {
      throw _mapFailure(error);
    } finally {
      _account = null;
      _startupRestoredAuth = null;
      _lastAccessToken = null;
      _lightweightRestore = null;
      _lightweightRestoreCompleted = false;
      _diagnostics = _diagnostics.copyWith(
        stage: 'disconnected',
        clearIdToken: true,
        clearScopesGranted: true,
        clearDriveAccess: true,
        clearSheetsAccess: true,
        updatedAt: DateTime.now(),
      );
    }
  }

  Future<GoogleSignInAccount> reconnect() => authenticate();

  static bool _isCancellation(Object error) {
    if (error is! GoogleSignInException) return false;
    final String desc = (error.description ?? '').toLowerCase();
    if (desc.contains('reauth') ||
        desc.contains('[16]') ||
        desc.contains('network') ||
        desc.contains('timeout') ||
        desc.contains('timed out') ||
        desc.contains('play services')) {
      return false;
    }
    return error.code.name.toLowerCase().contains('cancel');
  }

  static String _failureCategoryFor(AuthFailure failure) => switch (failure) {
    AuthConfigurationFailure() => 'configuration',
    AuthMissingIdTokenFailure() => 'missing_id_token',
    AuthCancelled() => 'cancelled',
    AuthReauthFailure() => 'reauth_failed',
    AuthAccountUnavailableFailure() => 'account_unavailable',
    AuthScopeDenied() => 'scope_denied',
    AuthPlayServicesFailure() => 'play_services',
    AuthNetworkFailure() => 'network',
    AuthDriveFailure() => 'drive_failed',
    AuthSheetsFailure() => 'sheets_failed',
    AuthTokenExpired() => 'token_expired',
    AuthPermissionRevoked() => 'revoked',
    AuthUnknownFailure() => 'unknown',
  };

  static String _sanitizeShortDescription(Object error) {
    final String raw = error is GoogleSignInException
        ? (error.description ?? '')
        : (error is AuthFailure ? error.message : error.toString());
    final String clean = sanitizeLogMessage(raw)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.length <= 140) return clean;
    return '${clean.substring(0, 137)}...';
  }

  static void _logStage(String stage, {String note = ''}) {
    final String suffix = note.isEmpty ? '' : ' $note';
    debugPrint(
      'GoogleAuthDiag [stage=$stage init=${_diagnostics.initializationCompleted}]$suffix',
    );
  }

  static void _recordFailureDiagnostics({
    required String stage,
    required Object error,
    required AuthFailure mapped,
  }) {
    final String signInCode = error is GoogleSignInException
        ? error.code.name
        : 'None';
    final String sanitizedDesc = _sanitizeShortDescription(error);
    _diagnostics = _diagnostics.copyWith(
      stage: stage,
      exceptionType: error.runtimeType.toString(),
      googleSignInErrorCode: signInCode,
      exceptionDescription: sanitizedDesc,
      failureCategory: _failureCategoryFor(mapped),
      updatedAt: DateTime.now(),
    );
    debugPrint(
      'GoogleAuthDiag [stage=$stage init=${_diagnostics.initializationCompleted} '
      'code=$signInCode exception=${error.runtimeType} '
      'category=${_failureCategoryFor(mapped)} account=${_diagnostics.accountReturned} '
      'idToken=${_diagnostics.idTokenReceived} scopes=${_diagnostics.scopesGranted}] '
      '$sanitizedDesc',
    );
  }

  static AuthFailure _mapFailure(Object error, {String stage = 'auth'}) {
    if (error is AuthFailure) {
      _recordFailureDiagnostics(stage: stage, error: error, mapped: error);
      return error;
    }
    if (error is SocketException || error is TimeoutException) {
      const AuthFailure mapped = AuthNetworkFailure();
      _recordFailureDiagnostics(stage: stage, error: error, mapped: mapped);
      return mapped;
    }
    if (error is GoogleSignInException) {
      final String code = error.code.name.toLowerCase();
      final String desc = (error.description ?? '').toLowerCase();
      late final AuthFailure mapped;
      if (code.contains('clientconfiguration') ||
          desc.contains('28444') ||
          desc.contains('developer console') ||
          desc.contains('developer_error') ||
          desc.contains('serverclientid') ||
          desc.contains('sha-1') ||
          desc.contains('sha1') ||
          desc.contains('status code: 10') ||
          desc.contains('statuscode: 10') ||
          desc.contains('failed: 10:') ||
          desc.contains('exception: 10:')) {
        mapped = const AuthConfigurationFailure();
      } else if (desc.contains('account reauth failed') ||
          desc.contains('[16]')) {
        mapped = const AuthReauthFailure();
      } else if (code.contains('network') ||
          desc.contains('network') ||
          desc.contains('statuscode: 7') ||
          desc.contains('status code: 7') ||
          desc.contains('failed: 7:') ||
          desc.contains('timed out') ||
          desc.contains('timeout') ||
          desc.contains('unable to resolve host') ||
          desc.contains('socketexception')) {
        mapped = const AuthNetworkFailure();
      } else if (code.contains('playservices') ||
          code.contains('play_services') ||
          code.contains('providerconfiguration') ||
          desc.contains('play services')) {
        mapped = const AuthPlayServicesFailure();
      } else if (code.contains('cancel')) {
        mapped = const AuthCancelled();
      } else if (desc.contains('access_denied') ||
          desc.contains('unverified') ||
          desc.contains('tester') ||
          desc.contains('403') ||
          desc.contains('insufficient')) {
        mapped = const AuthScopeDenied(
          'Required Google Drive permissions were not granted or this account is not enabled on the OAuth test users list.',
        );
      } else if (desc.contains('no credential available') ||
          desc.contains('cannot find a matching credential') ||
          desc.contains('no account')) {
        mapped = const AuthAccountUnavailableFailure();
      } else if (code.contains('interrupt') || code.contains('uiunavailable')) {
        mapped = const AuthUnknownFailure(
          'Google sign-in was interrupted. Keep Kanakupillai open and try again.',
        );
      } else {
        mapped = const AuthUnknownFailure();
      }
      _recordFailureDiagnostics(stage: stage, error: error, mapped: mapped);
      return mapped;
    }
    final String description = error.toString().toLowerCase();
    final AuthFailure mapped;
    if (description.contains('28444') ||
        description.contains('developer console') ||
        description.contains('developer_error')) {
      mapped = const AuthConfigurationFailure();
    } else if (description.contains('play services')) {
      mapped = const AuthPlayServicesFailure();
    } else if (description.contains('socketexception') ||
        description.contains('unable to resolve host') ||
        description.contains('network_error') ||
        description.contains('statuscode: 7') ||
        description.contains('authorization failed: 7:') ||
        description.contains('timed out') ||
        description.contains('timeout') ||
        description.contains('connection') ||
        description.contains('network')) {
      mapped = const AuthNetworkFailure();
    } else {
      mapped = const AuthUnknownFailure();
    }
    _recordFailureDiagnostics(stage: stage, error: error, mapped: mapped);
    return mapped;
  }
}
