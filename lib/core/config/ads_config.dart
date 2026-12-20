import 'package:flutter/foundation.dart';

/// Centralized Google AdMob configuration.
///
/// Defaults strictly to Google's official TEST IDs during development and
/// forbids live production ad units in debug builds.
/// Override for production releases via `--dart-define` (or `--dart-define-from-file`):
/// ```bash
/// flutter build appbundle --release \
///   --dart-define=USE_TEST_ADS=false \
///   --dart-define=ADMOB_APP_ID=ca-app-pub-xxxxxxxxxxxxxxxx~zzzzzzzzzz \
///   --dart-define=ADMOB_BANNER_ID=ca-app-pub-xxxxxxxxxxxxxxxx/yyyyyyyyyy
/// ```
abstract final class AdsConfig {
  static final RegExp _appIdPattern = RegExp(r'^ca-app-pub-\d{16}~\d{10}$');
  static final RegExp _adUnitIdPattern = RegExp(r'^ca-app-pub-\d{16}/\d{10}$');

  /// Defaults to `true` so live/production ads are never requested accidentally.
  static const bool useTestAds = bool.fromEnvironment(
    'USE_TEST_ADS',
    defaultValue: true,
  );

  /// Production banner ad unit ID injected at build time via `--dart-define`.
  static const String productionBannerId = String.fromEnvironment(
    'ADMOB_BANNER_ID',
  );

  /// Optional comma-separated AdMob test device IDs supplied via `--dart-define`.
  static const String testDeviceIdsRaw = String.fromEnvironment(
    'ADMOB_TEST_DEVICE_IDS',
  );

  /// Google's official Android test Application ID configured in AndroidManifest.
  static const String testAndroidAppId =
      'ca-app-pub-3940256099942544~3347511713';

  /// Google's official Android Anchored Adaptive Banner test ad unit ID.
  static const String testBannerId = 'ca-app-pub-3940256099942544/9214589741';

  /// Google's official Android standard fixed-size Banner test ad unit ID.
  static const String testStandardBannerId =
      'ca-app-pub-3940256099942544/6300978111';

  static bool isOfficialTestAdId(String value) =>
      value.trim().startsWith('ca-app-pub-3940256099942544');

  /// Returns `true` for properly formatted AdMob Application IDs (`~`),
  /// rejecting ad unit IDs (`/`) so they cannot be confused.
  static bool isValidAppId(String value) =>
      _appIdPattern.hasMatch(value.trim());

  /// Returns `true` for properly formatted AdMob Ad Unit IDs (`/`),
  /// rejecting App IDs (`~`) so an App ID is never requested as a banner unit.
  static bool isValidAdUnitId(String value) =>
      _adUnitIdPattern.hasMatch(value.trim());

  /// Pure resolver exposed for deterministic unit tests across debug/release modes.
  static String resolveBannerAdUnitId({
    required bool useTestAds,
    required String productionBannerId,
    required bool isDebugBuild,
  }) {
    if (isDebugBuild || useTestAds) {
      return testBannerId;
    }
    final String trimmed = productionBannerId.trim();
    if (!isValidAdUnitId(trimmed)) {
      return testBannerId;
    }
    return trimmed;
  }

  /// Strips test device IDs automatically in non-debug production builds
  /// (`USE_TEST_ADS=false` and `!isDebugBuild`).
  static List<String> resolveTestDeviceIds({
    required bool useTestAds,
    required String rawIds,
    required bool isDebugBuild,
  }) {
    if (!isDebugBuild && !useTestAds) {
      return const <String>[];
    }
    return rawIds
        .split(',')
        .map((String e) => e.trim())
        .where((String e) => e.isNotEmpty)
        .toList(growable: false);
  }

  /// Active banner ad unit ID (debug builds always use Google's test ID;
  /// release builds use `ADMOB_BANNER_ID` only when `USE_TEST_ADS=false` and valid).
  static String get bannerAdUnitId => resolveBannerAdUnitId(
    useTestAds: useTestAds,
    productionBannerId: productionBannerId,
    isDebugBuild: kDebugMode,
  );

  /// Active test device IDs (`[]` in production release mode).
  static List<String> get testDeviceIds => resolveTestDeviceIds(
    useTestAds: useTestAds,
    rawIds: testDeviceIdsRaw,
    isDebugBuild: kDebugMode,
  );

  /// Whether this build is actively configured to request a non-test production banner.
  static bool get isUsingProductionBanner =>
      !kDebugMode &&
      !useTestAds &&
      isValidAdUnitId(productionBannerId) &&
      !isOfficialTestAdId(productionBannerId);
}
