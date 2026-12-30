sealed class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

final class AuthCancelled extends AuthFailure {
  const AuthCancelled([
    super.message = 'Google sign-in was cancelled. Tap Continue with Google whenever you are ready.',
  ]);
}

final class AuthReauthFailure extends AuthFailure {
  const AuthReauthFailure([
    super.message =
        'Google Play Services could not re-authenticate your Google account right now. Wait a moment, check your internet connection, or try another account.',
  ]);
}

final class AuthNetworkFailure extends AuthFailure {
  const AuthNetworkFailure([
    super.message = 'Check your internet connection and try again.',
  ]);
}

final class AuthPlayServicesFailure extends AuthFailure {
  const AuthPlayServicesFailure([
    super.message = 'Google Play services is missing or needs an update.',
  ]);
}

final class AuthScopeDenied extends AuthFailure {
  const AuthScopeDenied([
    super.message =
        'Drive access was not approved. You can retry whenever you are ready.',
  ]);
}

final class AuthTokenExpired extends AuthFailure {
  const AuthTokenExpired([
    super.message = 'Your Google access expired. Reconnect to continue.',
  ]);
}

final class AuthPermissionRevoked extends AuthFailure {
  const AuthPermissionRevoked([
    super.message = 'Google access was revoked. Reconnect to continue.',
  ]);
}

final class AuthConfigurationFailure extends AuthFailure {
  const AuthConfigurationFailure([
    super.message = 'Google authentication configuration error. Verify OAuth Web Client ID, package name, and signing SHA-1 fingerprints.',
  ]);
}

final class AuthMissingIdTokenFailure extends AuthFailure {
  const AuthMissingIdTokenFailure([
    super.message = 'Google sign-in did not return an ID token. Verify the Web Client ID and Android signing SHA-1 in Google Cloud Console.',
  ]);
}

final class AuthAccountUnavailableFailure extends AuthFailure {
  const AuthAccountUnavailableFailure([
    super.message = 'Google account unavailable on this device. Add a Google account or check app test-user access and try again.',
  ]);
}

final class AuthDriveFailure extends AuthFailure {
  const AuthDriveFailure([
    super.message = 'Google Drive connection failed. Check Drive access and internet connection, then try again.',
  ]);
}

final class AuthSheetsFailure extends AuthFailure {
  const AuthSheetsFailure([
    super.message = 'Google Sheets access failed. Verify spreadsheet permissions and try again.',
  ]);
}

final class AuthUnknownFailure extends AuthFailure {
  const AuthUnknownFailure([
    super.message = 'Google sign-in could not be completed. Please try again.',
  ]);
}
