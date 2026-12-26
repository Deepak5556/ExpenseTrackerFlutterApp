import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Centralized runtime application version & platform metadata.
/// Reads live package metadata on Android via MethodChannel and falls back to
/// the single release version configured in `pubspec.yaml` (`1.0.0+1`).
@immutable
class AppInfo {
  const AppInfo({
    required this.version,
    required this.buildNumber,
    required this.packageName,
    required this.platformLabel,
    required this.osVersion,
  });

  static const String defaultVersion = '1.0.0';
  static const String defaultBuildNumber = '1';
  static const String defaultPackageName =
      'com.app.tracker.expense_journal_budget';

  static const MethodChannel _channel = MethodChannel(
    'com.app.tracker.expense_journal_budget/app_info',
  );

  final String version;
  final String buildNumber;
  final String packageName;
  final String platformLabel;
  final String osVersion;

  String get formattedVersion => '$version ($buildNumber)';

  static AppInfo fallback() {
    final String platform = kIsWeb
        ? 'Web'
        : Platform.isAndroid
        ? 'Android'
        : Platform.isIOS
        ? 'iOS'
        : Platform.operatingSystem;
    final String os = kIsWeb ? 'Browser' : Platform.operatingSystemVersion;
    return AppInfo(
      version: defaultVersion,
      buildNumber: defaultBuildNumber,
      packageName: defaultPackageName,
      platformLabel: platform,
      osVersion: os,
    );
  }

  static Future<AppInfo> load() async {
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return fallback();
    }
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMapMethod<Object?, Object?>('getAppInfo');
      if (raw == null) return fallback();
      final String version = '${raw['version'] ?? ''}'.trim();
      final String build = '${raw['buildNumber'] ?? ''}'.trim();
      final String pkg = '${raw['packageName'] ?? ''}'.trim();
      final String platform = '${raw['platform'] ?? ''}'.trim();
      final String os = '${raw['osVersion'] ?? ''}'.trim();
      final AppInfo fb = fallback();
      return AppInfo(
        version: version.isNotEmpty ? version : fb.version,
        buildNumber: build.isNotEmpty ? build : fb.buildNumber,
        packageName: pkg.isNotEmpty ? pkg : fb.packageName,
        platformLabel: platform.isNotEmpty ? platform : fb.platformLabel,
        osVersion: os.isNotEmpty ? os : fb.osVersion,
      );
    } catch (_) {
      return fallback();
    }
  }
}

final FutureProvider<AppInfo> appInfoProvider = FutureProvider<AppInfo>(
  (Ref ref) => AppInfo.load(),
);
