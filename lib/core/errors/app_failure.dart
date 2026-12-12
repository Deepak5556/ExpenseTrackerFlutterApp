import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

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

String sanitizeLogMessage(Object raw) => raw
    .toString()
    .replaceAll(
      RegExp(r'Bearer\s+[A-Za-z0-9\-._~+/]+=*', caseSensitive: false),
      'Bearer [REDACTED]',
    )
    .replaceAll(
      RegExp(
        r'(?:access|id|refresh|api)?_?token[=:]\s*[^\s,;]+',
        caseSensitive: false,
      ),
      'token=[REDACTED]',
    )
    .replaceAll(
      RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'),
      '[EMAIL_REDACTED]',
    )
    .replaceAll(
      RegExp(r'\b[A-Za-z0-9_-]{28,}\b'),
      '[ID_REDACTED]',
    );

void _logFailureDebug(Object error, {String? stage}) {
  if (!kDebugMode) return;
  final String stageLabel = stage == null ? '' : ' [$stage]';
  debugPrint(
    'GoogleAPIError$stageLabel (${error.runtimeType}): ${sanitizeLogMessage(error)}',
  );
}

/// Logs uncaught framework or platform errors in debug mode after stripping
/// tokens, email addresses, and long identifiers so personal data never logs.
void reportUncaughtError(
  Object error,
  StackTrace? stack, {
  String source = 'Platform',
}) {
  if (!kDebugMode) return;
  final String sanitized = sanitizeLogMessage(error);
  debugPrint('UncaughtError[$source] (${error.runtimeType}): $sanitized');
}

int? _extractHttpStatus(String text) {
  final Match? specific = RegExp(
    r'(?:status|statusCode|HTTP(?:\s+status)?|response(?:\s+code)?)\s*[:= ]\s*(\d{3})\b|\((\d{3})\)',
    caseSensitive: false,
  ).firstMatch(text);
  if (specific != null) {
    return int.tryParse(specific.group(1) ?? specific.group(2) ?? '');
  }
  return null;
}

String _stageFailurePrefix(String? stage) => switch (stage) {
  'folder_creation' => 'Could not create the ExpenseTracker folder in Google Drive.',
  'folder_lookup' => 'Could not open your ExpenseTracker folder in Google Drive.',
  'spreadsheet_creation' => 'Could not create your Google Spreadsheet.',
  'worksheet_initialization' =>
    'Created the spreadsheet, but could not initialize its worksheets.',
  'setup_verification' =>
    'Could not verify the spreadsheet worksheets and headers.',
  'setup_completion' => 'Could not save initial settings to your spreadsheet.',
  _ => 'Google request failed.',
};

AppFailure mapGoogleFailure(Object error, {String? stage}) {
  if (error is AppFailure) {
    return error;
  }
  _logFailureDebug(error, stage: stage);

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
  if (error is FormatException) {
    return AppFailure(
      AppFailureKind.invalid,
      error.message.isNotEmpty
          ? error.message
          : 'The spreadsheet structure does not match the expected format.',
      cause: error,
    );
  }
  if (error is StateError) {
    final String msg = error.message.trim();
    if (msg.isNotEmpty) {
      return AppFailure(AppFailureKind.invalid, msg, cause: error);
    }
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

  final int? status = _extractHttpStatus(text);
  if (status == 400) {
    return AppFailure(
      AppFailureKind.invalid,
      stage == 'spreadsheet_creation' || stage == 'worksheet_initialization'
          ? '${_stageFailurePrefix(stage)} Please retry setup.'
          : 'The spreadsheet structure or ID is invalid.',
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
        lower.contains('quota') ||
        lower.contains('rate limit') ||
        lower.contains('userratelimitexceeded') ||
        lower.contains('storagequotaexceeded');
    if (quota) {
      return AppFailure(
        AppFailureKind.quota,
        lower.contains('storage')
            ? 'Your Google Drive storage is full. Free up space and retry.'
            : 'Google API quota reached. Please wait a moment and retry.',
        statusCode: status,
        cause: error,
      );
    }
    final bool sheetsDisabled =
        lower.contains('sheets.googleapis.com') ||
        lower.contains('google sheets api');
    if (sheetsDisabled) {
      return AppFailure(
        AppFailureKind.permission,
        'Google Sheets API is unavailable or disabled for this app configuration.',
        statusCode: status,
        cause: error,
      );
    }
    final bool driveDenied =
        lower.contains('drive') ||
        lower.contains('insufficientpermissions') ||
        lower.contains('insufficient authentication scopes') ||
        stage == 'folder_creation' ||
        stage == 'folder_lookup' ||
        stage == 'spreadsheet_creation';
    return AppFailure(
      AppFailureKind.permission,
      driveDenied
          ? 'Google Drive permission was denied. Grant Drive access and retry.'
          : 'Google denied access to this spreadsheet.',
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
      'Google is receiving too many requests. Please wait a moment and retry.',
      statusCode: status,
      cause: error,
    );
  }
  if (status != null && status >= 500) {
    final bool sheetsStage =
        stage == 'worksheet_initialization' ||
        stage == 'setup_verification' ||
        stage == 'setup_completion' ||
        lower.contains('sheets');
    return AppFailure(
      AppFailureKind.server,
      sheetsStage
          ? 'Google Sheets service is temporarily unavailable. Retry setup.'
          : 'Google services are temporarily unavailable. Please retry.',
      statusCode: status,
      cause: error,
    );
  }
  return AppFailure(
    AppFailureKind.unknown,
    '${_stageFailurePrefix(stage)} Please try again.',
    statusCode: status,
    cause: error,
  );
}
