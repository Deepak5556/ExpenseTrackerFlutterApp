import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_failure.dart';
import 'auth_failure.dart';

/// User-facing error categories mapped from technical failures across the app.
enum AppErrorType {
  noInternet,
  serviceUnavailable,
  authFailed,
  sessionExpired,
  syncUnavailable,
  timeout,
  invalidResponse,
  unexpected,
}

/// Sanitized, human-friendly error payload safe to render in UI widgets.
@immutable
class AppUserError {
  const AppUserError({
    required this.type,
    required this.title,
    required this.message,
    String? shortMessage,
    this.retryable = true,
    this.failure,
  }) : shortMessage = shortMessage ?? message;

  const AppUserError.noInternet({
    this.failure,
    this.message =
        'It looks like your internet connection is unavailable. Please check your connection and try again.',
    this.shortMessage = 'Please check your internet connection and try again.',
  }) : type = AppErrorType.noInternet,
       title = 'No Internet Connection',
       retryable = true;

  const AppUserError.serviceUnavailable({
    this.failure,
    this.message =
        "We're having trouble connecting to the service. Please try again in a little while.",
    this.shortMessage =
        'Service temporarily unavailable. Please try again shortly.',
  }) : type = AppErrorType.serviceUnavailable,
       title = 'Service Temporarily Unavailable',
       retryable = true;

  const AppUserError.authFailed({
    this.failure,
    this.message =
        "We couldn't complete your Google sign-in. Please try again.",
    this.shortMessage = "We couldn't complete Google sign-in. Please try again.",
  }) : type = AppErrorType.authFailed,
       title = 'Unable to Sign In',
       retryable = true;

  const AppUserError.sessionExpired({
    this.failure,
    this.message = 'Your session has expired. Please sign in again to continue.',
    this.shortMessage = 'Session expired. Please sign in again.',
  }) : type = AppErrorType.sessionExpired,
       title = 'Session Expired',
       retryable = false;

  const AppUserError.syncUnavailable({
    this.failure,
    this.message =
        "We couldn't access your Google Drive or spreadsheet. Please check your connection and try again.",
    this.shortMessage =
        "Couldn't sync with Google Sheets. Please check your connection and try again.",
  }) : type = AppErrorType.syncUnavailable,
       title = 'Unable to Sync Your Data',
       retryable = true;

  const AppUserError.timeout({
    this.failure,
    this.message =
        'The request took longer than expected. Please try again.',
    this.shortMessage = 'Connection took too long. Please try again.',
  }) : type = AppErrorType.timeout,
       title = 'Connection Taking Too Long',
       retryable = true;

  const AppUserError.invalidResponse({
    this.failure,
    this.message =
        "We couldn't retrieve the information right now. Please try again later.",
    this.shortMessage =
        "Couldn't load this information right now. Please try again later.",
  }) : type = AppErrorType.invalidResponse,
       title = 'Unable to Load Information',
       retryable = true;

  const AppUserError.unexpected({
    this.failure,
    this.message =
        'Something unexpected happened. Your data has not necessarily been lost. Please try again.',
    this.shortMessage = 'Something went wrong. Please try again.',
  }) : type = AppErrorType.unexpected,
       title = 'Something Went Wrong',
       retryable = true;

  final AppErrorType type;
  final String title;
  final String message;
  final String shortMessage;
  final bool retryable;
  final AppFailure? failure;
}

/// Centralized exception-to-user-message mapper. Keeps technical diagnostics
/// strictly in sanitized debug logs and guarantees users never see raw
/// exceptions, stack traces, HTTP codes, tokens, or personal financial data.
abstract final class AppErrorHandler {
  static final RegExp _technicalPattern = RegExp(
    r'(?:^|\b)(?:Exception|FormatException|StateError|RangeError|ArgumentError|TypeError|PlatformException|MissingPluginException|SocketException|HandshakeException|HttpException|ClientException|DetailedApiRequestError|TimeoutException|FileSystemException|PathAccessException|StackOverflowError|NoSuchMethodError|AssertionError)\b|'
    r'HTTP(?:\s+status)?\s*\d{3}|statusCode\s*[:=]\s*\d{3}|#\d+\s+[A-Za-z_<>]+\s*\(|package:[a-z0-9_]+/|dart:[a-z]+|stack\s*trace',
    caseSensitive: false,
  );

  /// Returns true when [text] contains raw exception names, HTTP codes, or
  /// stack traces that should never be displayed directly to users.
  static bool looksTechnical(String text) =>
      text.trim().isEmpty || _technicalPattern.hasMatch(text);

  static void logDebug(Object error, {String? stage, StackTrace? stackTrace}) {
    if (!kDebugMode) return;
    final String stageTag = (stage == null || stage.isEmpty) ? '' : '[$stage] ';
    debugPrint(
      'AppError $stageTag(${error.runtimeType}): ${sanitizeLogMessage(error)}',
    );
  }

  /// Converts any thrown object into a clean [AppUserError].
  static AppUserError from(
    Object error, {
    String? stage,
    String? fallbackMessage,
    bool isSyncContext = false,
  }) {
    if (error is AppUserError) return error;

    logDebug(error, stage: stage);

    if (error is AuthNetworkFailure) {
      return AppUserError.noInternet(
        failure: AppFailure(AppFailureKind.network, error.message, cause: error),
      );
    }
    if (error is AuthTokenExpired) {
      return AppUserError.sessionExpired(
        failure: AppFailure(
          AppFailureKind.auth,
          error.message,
          statusCode: 401,
          cause: error,
        ),
      );
    }
    if (error is AuthPermissionRevoked || error is AuthScopeDenied) {
      return AppUserError.syncUnavailable(
        failure: AppFailure(
          AppFailureKind.permission,
          (error as AuthFailure).message,
          statusCode: 403,
          cause: error,
        ),
        message:
            'Google Drive permission is required to access your spreadsheet. Please allow access and try again.',
        shortMessage: 'Google Drive access is needed. Please try again.',
      );
    }
    if (error is AuthReauthFailure || error is AuthPlayServicesFailure) {
      return AppUserError.authFailed(
        failure: AppFailure(
          AppFailureKind.auth,
          (error as AuthFailure).message,
          cause: error,
        ),
        message: (error).message,
        shortMessage: 'Google sign-in could not be completed. Please try again.',
      );
    }
    if (error is AuthFailure) {
      return AppUserError.authFailed(
        failure: AppFailure(AppFailureKind.auth, error.message, cause: error),
        message: error.message,
        shortMessage: "We couldn't complete your Google sign-in. Please try again.",
      );
    }

    if (error is FileSystemException) {
      return const AppUserError(
        type: AppErrorType.unexpected,
        title: 'Unable to Access File',
        message:
            'The file could not be opened or saved on this device. Please check available storage and try again.',
        shortMessage: 'Could not access the file on this device.',
      );
    }

    if (error is PlatformException || error is MissingPluginException) {
      final String msg = error is PlatformException
          ? (error.message ?? '').toLowerCase()
          : '';
      if (msg.contains('network') ||
          msg.contains('offline') ||
          msg.contains('internet')) {
        return const AppUserError.noInternet();
      }
      if (msg.contains('timeout') || msg.contains('timed out')) {
        return const AppUserError.timeout();
      }
      if (msg.contains('sign_in') ||
          msg.contains('credential') ||
          msg.contains('reauth')) {
        return const AppUserError.authFailed();
      }
      return AppUserError.unexpected(
        message:
            fallbackMessage ??
            'Something unexpected happened. Your data has not necessarily been lost. Please try again.',
      );
    }

    if (error is FormatException) {
      final String clean = _stripTechnicalPrefixes(error.message);
      if (clean.isNotEmpty && !looksTechnical(clean)) {
        return AppUserError(
          type: AppErrorType.invalidResponse,
          title: 'Please Check Your Input',
          message: clean,
          shortMessage: clean,
        );
      }
      return const AppUserError.invalidResponse();
    }

    if (error is StateError) {
      final String clean = _stripTechnicalPrefixes(error.message);
      if (clean.isNotEmpty && !looksTechnical(clean)) {
        return AppUserError(
          type: AppErrorType.invalidResponse,
          title: 'Unable to Load Information',
          message: clean,
          shortMessage: clean,
        );
      }
      return isSyncContext
          ? const AppUserError.syncUnavailable()
          : const AppUserError.unexpected();
    }

    if (error is String) {
      final String clean = _stripTechnicalPrefixes(error);
      if (!looksTechnical(clean)) {
        final String lower = clean.toLowerCase();
        if (lower.contains('no internet') || lower.contains('offline')) {
          return AppUserError.noInternet(shortMessage: clean);
        }
        if (lower.contains('timed out') || lower.contains('timeout')) {
          return AppUserError.timeout(shortMessage: clean);
        }
        if (lower.contains('expired')) {
          return AppUserError.sessionExpired(shortMessage: clean);
        }
        return AppUserError(
          type: isSyncContext
              ? AppErrorType.syncUnavailable
              : AppErrorType.unexpected,
          title: isSyncContext
              ? 'Unable to Sync Your Data'
              : 'Something Went Wrong',
          message: clean,
          shortMessage: clean,
        );
      }
    }

    final AppFailure failure = mapGoogleFailure(error, stage: stage);
    return fromFailure(
      failure,
      fallbackMessage: fallbackMessage,
      isSyncContext: isSyncContext,
    );
  }

  /// Maps an already-classified [AppFailure] into a user-friendly [AppUserError].
  static AppUserError fromFailure(
    AppFailure failure, {
    String? fallbackMessage,
    bool isSyncContext = true,
  }) {
    switch (failure.kind) {
      case AppFailureKind.network:
        return AppUserError.noInternet(failure: failure);
      case AppFailureKind.timeout:
        return AppUserError.timeout(failure: failure);
      case AppFailureKind.server:
      case AppFailureKind.rateLimit:
      case AppFailureKind.quota:
        return AppUserError.serviceUnavailable(failure: failure);
      case AppFailureKind.auth:
        if (failure.cause is AuthReauthFailure ||
            failure.cause is AuthCancelled ||
            failure.cause is AuthConfigurationFailure ||
            failure.cause is AuthMissingIdTokenFailure ||
            failure.cause is AuthAccountUnavailableFailure ||
            failure.cause is AuthPlayServicesFailure) {
          return AppUserError.authFailed(
            failure: failure,
            message: !looksTechnical(failure.message)
                ? failure.message
                : "We couldn't complete your Google sign-in. Please try again.",
          );
        }
        return AppUserError.sessionExpired(failure: failure);
      case AppFailureKind.permission:
        return AppUserError.syncUnavailable(
          failure: failure,
          message:
              'We could not access your Google Drive or spreadsheet permissions. Please reconnect and try again.',
        );
      case AppFailureKind.missing:
        return AppUserError.syncUnavailable(
          failure: failure,
          message:
              'Your linked spreadsheet could not be found in Google Drive. Please select or reconnect your spreadsheet.',
          shortMessage:
              'Spreadsheet not found in Google Drive. Reconnect to continue.',
        );
      case AppFailureKind.invalid:
        final String clean = _stripTechnicalPrefixes(failure.message);
        if (!looksTechnical(clean)) {
          return AppUserError.invalidResponse(
            failure: failure,
            message: clean,
            shortMessage: clean,
          );
        }
        return AppUserError.invalidResponse(failure: failure);
      case AppFailureKind.unknown:
        if (isSyncContext) {
          return AppUserError.syncUnavailable(failure: failure);
        }
        return AppUserError.unexpected(
          failure: failure,
          message:
              fallbackMessage ??
              'Something unexpected happened. Your data has not necessarily been lost. Please try again.',
        );
    }
  }

  static String friendlyMessage(
    Object error, {
    String? stage,
    String? fallbackMessage,
    bool isSyncContext = false,
  }) => from(
    error,
    stage: stage,
    fallbackMessage: fallbackMessage,
    isSyncContext: isSyncContext,
  ).message;

  static String _stripTechnicalPrefixes(String raw) => raw
      .trim()
      .replaceFirst(RegExp(r'^FormatException:\s*', caseSensitive: false), '')
      .replaceFirst(RegExp(r'^Bad state:\s*', caseSensitive: false), '')
      .replaceFirst(RegExp(r'^Exception:\s*', caseSensitive: false), '')
      .trim();
}
