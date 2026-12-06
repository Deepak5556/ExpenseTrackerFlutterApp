import 'dart:async';
import 'dart:io';

import 'auth_failure.dart';

enum AppFailureKind {
  auth,
  permission,
  quota,
  missing,
  rateLimit,
  server,
  timeout,
  network,
  invalid,
  unknown,
}

final class AppFailure implements Exception {
  const AppFailure(this.kind, this.message, {this.statusCode, this.cause});
  final AppFailureKind kind;
  final String message;
  final int? statusCode;
  final Object? cause;
  bool get retryable => <AppFailureKind>{
    AppFailureKind.quota,
    AppFailureKind.rateLimit,
    AppFailureKind.server,
    AppFailureKind.network,
    AppFailureKind.timeout,
  }.contains(kind);
  @override
  String toString() => message;
}

AppFailure mapGoogleFailure(Object error) {
  if (error is AppFailure) {
    return error;
  }
  if (error is AuthNetworkFailure) {
    return AppFailure(
      AppFailureKind.network,
      error.message,
      cause: error,
    );
  }
  if (error is AuthTokenExpired) {
    return AppFailure(
      AppFailureKind.auth,
      error.message,
      statusCode: 401,
      cause: error,
    );
  }
  if (error is AuthPermissionRevoked || error is AuthScopeDenied) {
    return AppFailure(
      AppFailureKind.permission,
      (error as AuthFailure).message,
      statusCode: 403,
      cause: error,
    );
  }
  if (error is AuthFailure) {
    return AppFailure(
      AppFailureKind.auth,
      error.message,
      cause: error,
    );
  }
  if (error is TimeoutException) {
    return AppFailure(
      AppFailureKind.timeout,
      'Google request timed out. Check your connection and retry.',
      cause: error,
    );
  }
  if (error is SocketException ||
      error is HttpException ||
      error is HandshakeException) {
    return AppFailure(
      AppFailureKind.network,
      'Network connection failed. Check your internet and try again.',
      cause: error,
    );
  }
  final String text = error.toString();
  final String lower = text.toLowerCase();

  if (lower.contains('socketexception') ||
      lower.contains('clientexception') ||
      lower.contains('handshakeexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('network is unreachable') ||
      lower.contains('connection refused') ||
      lower.contains('connection reset') ||
      lower.contains('connection closed') ||
      lower.contains('software caused connection abort') ||
      lower.contains('connection terminated')) {
    return AppFailure(
      AppFailureKind.network,
      'Network connection failed. Check your internet and try again.',
      cause: error,
    );
  }
  if (lower.contains('timed out') || lower.contains('timeoutexception')) {
    return AppFailure(
      AppFailureKind.timeout,
      'Google request timed out. Check your connection and retry.',
      cause: error,
    );
  }

  final Match? match = RegExp(
    r'(?:status|code|response)\D{0,8}(\d{3})|\b(\d{3})\b',
    caseSensitive: false,
  ).firstMatch(text);
  final int? status = int.tryParse(match?.group(1) ?? match?.group(2) ?? '');
  if (status == 400) {
    return AppFailure(
      AppFailureKind.invalid,
      'The spreadsheet structure does not match the expected format.',
      statusCode: status,
      cause: error,
    );
  }
  if (status == 401) {
    return AppFailure(
      AppFailureKind.auth,
      'Google authorization expired. Reconnect and retry.',
      statusCode: status,
      cause: error,
    );
  }
  if (status == 403) {
    final bool quota =
        lower.contains('quota') || lower.contains('rate limit');
    return AppFailure(
      quota ? AppFailureKind.quota : AppFailureKind.permission,
      quota
          ? 'Google API quota reached.'
          : 'Google denied access to this file.',
      statusCode: status,
      cause: error,
    );
  }
  if (status == 404) {
    return AppFailure(
      AppFailureKind.missing,
      'The spreadsheet could not be found.',
      statusCode: status,
      cause: error,
    );
  }
  if (status == 429) {
    return AppFailure(
      AppFailureKind.rateLimit,
      'Google is receiving too many requests.',
      statusCode: status,
      cause: error,
    );
  }
  if (status != null && status >= 500) {
    return AppFailure(
      AppFailureKind.server,
      'Google services are temporarily unavailable.',
      statusCode: status,
      cause: error,
    );
  }
  return AppFailure(
    AppFailureKind.unknown,
    'Google request failed. Please try again.',
    statusCode: status,
    cause: error,
  );
}
