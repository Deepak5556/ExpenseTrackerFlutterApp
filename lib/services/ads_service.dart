import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/config/ads_config.dart';

enum AdsInitializationStatus {
  uninitialized,
  initializing,
  ready,
  consentDenied,
  unavailable,
  error,
}

@immutable
class AdsServiceState {
  const AdsServiceState({
    this.status = AdsInitializationStatus.uninitialized,
    this.canRequestAds = false,
    this.sdkInitialized = false,
    this.isPrivacyOptionsRequired = false,
    this.lastError,
  });

  final AdsInitializationStatus status;
  final bool canRequestAds;
  final bool sdkInitialized;
  final bool isPrivacyOptionsRequired;
  final String? lastError;

  bool get isReadyToLoadAds =>
      status == AdsInitializationStatus.ready &&
      canRequestAds &&
      sdkInitialized;

  AdsServiceState copyWith({
    AdsInitializationStatus? status,
    bool? canRequestAds,
    bool? sdkInitialized,
    bool? isPrivacyOptionsRequired,
    String? lastError,
    bool clearError = false,
  }) => AdsServiceState(
    status: status ?? this.status,
    canRequestAds: canRequestAds ?? this.canRequestAds,
    sdkInitialized: sdkInitialized ?? this.sdkInitialized,
    isPrivacyOptionsRequired:
        isPrivacyOptionsRequired ?? this.isPrivacyOptionsRequired,
    lastError: clearError ? null : lastError ?? this.lastError,
  );
}

/// Abstract banner handle so [AdSlot] can be tested deterministically without
/// triggering real platform channel or AdMob network traffic.
abstract interface class BannerAdHandle {
  double get widthDp;
  double get heightDp;
  Future<void> load();
  Future<void> dispose();
  Widget buildWidget();
}

/// Abstract UMP Consent + Mobile Ads backend.
abstract interface class AdsBackend {
  bool get isSupportedPlatform;

  Future<bool> requestConsentAndCheckCanRequestAds({
    List<String> testDeviceIds = const <String>[],
  });

  Future<bool> isPrivacyOptionsRequired();

  Future<void> showPrivacyOptionsForm();

  Future<void> initializeSdk({List<String> testDeviceIds = const <String>[]});

  Future<AdSize?> getAdaptiveBannerSize(int widthDp);

  BannerAdHandle createBannerAd({
    required String adUnitId,
    required AdSize size,
    required void Function() onLoaded,
    required void Function(String message) onFailed,
  });
}

class _GoogleBannerAdHandle implements BannerAdHandle {
  _GoogleBannerAdHandle({
    required String adUnitId,
    required AdSize size,
    required void Function() onLoaded,
    required void Function(String message) onFailed,
  }) : _size = size {
    _ad = BannerAd(
      adUnitId: adUnitId,
      size: size,
      // Zero personal/financial keywords or extra targeting signals attached.
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (Ad ad) => onLoaded(),
        onAdFailedToLoad: (Ad ad, LoadAdError error) {
          ad.dispose();
          onFailed(error.message);
        },
      ),
    );
  }

  late final BannerAd _ad;
  final AdSize _size;
  bool _disposed = false;

  @override
  double get widthDp => _size.width.toDouble();

  @override
  double get heightDp => _size.height.toDouble();

  @override
  Future<void> load() => _ad.load();

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _ad.dispose();
  }

  @override
  Widget buildWidget() => AdWidget(ad: _ad);
}

class GoogleMobileAdsBackend implements AdsBackend {
  const GoogleMobileAdsBackend();

  @override
  bool get isSupportedPlatform =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      Platform.environment['FLUTTER_TEST'] != 'true';

  @override
  Future<bool> requestConsentAndCheckCanRequestAds({
    List<String> testDeviceIds = const <String>[],
  }) async {
    if (!isSupportedPlatform) return false;
    final Completer<bool> completer = Completer<bool>();
    final ConsentRequestParameters params = testDeviceIds.isNotEmpty
        ? ConsentRequestParameters(
            consentDebugSettings: ConsentDebugSettings(
              testIdentifiers: testDeviceIds,
            ),
          )
        : ConsentRequestParameters();

    ConsentInformation.instance.requestConsentInfoUpdate(
      params,
      () {
        ConsentForm.loadAndShowConsentFormIfRequired((
          FormError? formError,
        ) async {
          try {
            final bool allowed = await ConsentInformation.instance
                .canRequestAds();
            if (!completer.isCompleted) completer.complete(allowed);
          } catch (_) {
            if (!completer.isCompleted) completer.complete(false);
          }
        });
      },
      (FormError error) async {
        try {
          final bool allowed = await ConsentInformation.instance
              .canRequestAds();
          if (allowed) {
            if (!completer.isCompleted) completer.complete(true);
          } else {
            if (!completer.isCompleted) {
              completer.completeError(
                StateError('UMP consent check unavailable: ${error.message}'),
              );
            }
          }
        } catch (err) {
          if (!completer.isCompleted) completer.completeError(err);
        }
      },
    );

    return completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () async {
        try {
          return await ConsentInformation.instance.canRequestAds();
        } catch (_) {
          throw TimeoutException('UMP consent check timed out');
        }
      },
    );
  }

  @override
  Future<bool> isPrivacyOptionsRequired() async {
    if (!isSupportedPlatform) return false;
    try {
      final PrivacyOptionsRequirementStatus status = await ConsentInformation
          .instance
          .getPrivacyOptionsRequirementStatus();
      return status == PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> showPrivacyOptionsForm() async {
    if (!isSupportedPlatform) return;
    final Completer<void> completer = Completer<void>();
    ConsentForm.showPrivacyOptionsForm((FormError? formError) {
      if (!completer.isCompleted) completer.complete();
    });
    await completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {},
    );
  }

  @override
  Future<void> initializeSdk({
    List<String> testDeviceIds = const <String>[],
  }) async {
    if (!isSupportedPlatform) return;
    // General/adult personal-finance audience (not directed at children).
    await MobileAds.instance.updateRequestConfiguration(
      RequestConfiguration(
        ageRestrictedTreatment: AgeRestrictedTreatment.unspecified,
        testDeviceIds: testDeviceIds,
      ),
    );
    await MobileAds.instance.initialize();
  }

  @override
  Future<AdSize?> getAdaptiveBannerSize(int widthDp) async {
    if (!isSupportedPlatform || widthDp <= 0) return null;
    // Standard anchored adaptive size keeps mobile banner height compact (~50-54 dp)
    // rather than getLargeAnchoredAdaptiveBannerAdSize which allocates ~70-90+ dp.
    final AdSize? size =
        // ignore: deprecated_member_use
        await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(widthDp);
    return size ?? AdSize.banner;
  }

  @override
  BannerAdHandle createBannerAd({
    required String adUnitId,
    required AdSize size,
    required void Function() onLoaded,
    required void Function(String message) onFailed,
  }) => _GoogleBannerAdHandle(
    adUnitId: adUnitId,
    size: size,
    onLoaded: onLoaded,
    onFailed: onFailed,
  );
}

final Provider<AdsBackend> adsBackendProvider = Provider<AdsBackend>(
  (Ref ref) => const GoogleMobileAdsBackend(),
);

final NotifierProvider<AdsService, AdsServiceState> adsServiceProvider =
    NotifierProvider<AdsService, AdsServiceState>(AdsService.new);

/// Orchestrates Google UMP consent checks, single Mobile Ads SDK initialization,
/// and privacy options form presentation cleanly via Riverpod.
class AdsService extends Notifier<AdsServiceState> {
  late AdsBackend _backend;
  Future<void>? _inFlightInit;

  @override
  AdsServiceState build() {
    _backend = ref.watch(adsBackendProvider);
    return const AdsServiceState();
  }

  AdsBackend get backend => _backend;

  /// Requests consent info, shows the consent form when required, checks
  /// `canRequestAds`, and initializes MobileAds SDK at most once.
  Future<void> initialize() {
    if (state.sdkInitialized && state.canRequestAds) {
      return Future<void>.value();
    }
    return _inFlightInit ??= _performInitialize().whenComplete(
      () => _inFlightInit = null,
    );
  }

  Future<void> _performInitialize() async {
    if (!_backend.isSupportedPlatform) {
      state = state.copyWith(
        status: AdsInitializationStatus.unavailable,
        canRequestAds: false,
        sdkInitialized: false,
      );
      return;
    }

    state = state.copyWith(
      status: AdsInitializationStatus.initializing,
      clearError: true,
    );

    try {
      final List<String> testDevices = AdsConfig.testDeviceIds;
      final bool allowed = await _backend.requestConsentAndCheckCanRequestAds(
        testDeviceIds: testDevices,
      );
      final bool privacyOptionsNeeded = await _backend
          .isPrivacyOptionsRequired();

      if (!allowed) {
        state = state.copyWith(
          status: AdsInitializationStatus.consentDenied,
          canRequestAds: false,
          isPrivacyOptionsRequired: privacyOptionsNeeded,
        );
        return;
      }

      if (!state.sdkInitialized) {
        await _backend.initializeSdk(testDeviceIds: testDevices);
      }

      state = state.copyWith(
        status: AdsInitializationStatus.ready,
        canRequestAds: true,
        sdkInitialized: true,
        isPrivacyOptionsRequired: privacyOptionsNeeded,
        clearError: true,
      );
    } catch (error) {
      state = state.copyWith(
        status: AdsInitializationStatus.error,
        canRequestAds: false,
        lastError: error.toString(),
      );
    }
  }

  Future<void> showPrivacyOptionsForm() async {
    if (!_backend.isSupportedPlatform) return;
    try {
      await _backend.showPrivacyOptionsForm();
      final bool allowed = await _backend.requestConsentAndCheckCanRequestAds(
        testDeviceIds: AdsConfig.testDeviceIds,
      );
      final bool privacyOptionsNeeded = await _backend
          .isPrivacyOptionsRequired();
      if (allowed && !state.sdkInitialized) {
        await _backend.initializeSdk(testDeviceIds: AdsConfig.testDeviceIds);
      }
      state = state.copyWith(
        status: allowed
            ? AdsInitializationStatus.ready
            : AdsInitializationStatus.consentDenied,
        canRequestAds: allowed,
        sdkInitialized: state.sdkInitialized || allowed,
        isPrivacyOptionsRequired: privacyOptionsNeeded,
      );
    } catch (_) {
      // Fail gracefully if UMP form cannot open offline.
    }
  }
}
