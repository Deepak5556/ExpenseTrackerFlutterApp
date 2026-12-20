import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:expense_journal_budget/core/config/ads_config.dart';
import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/widgets/ad_slot.dart';
import 'package:expense_journal_budget/core/widgets/design_system_widgets.dart';
import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/services/ads_service.dart';

class _FakeBannerHandle implements BannerAdHandle {
  _FakeBannerHandle({
    required this.size,
    required this.onLoaded,
    required this.onFailed,
    required this.autoSucceed,
    required this.autoComplete,
  });

  final AdSize size;
  final void Function() onLoaded;
  final void Function(String message) onFailed;
  final bool autoSucceed;
  final bool autoComplete;

  int loadCalls = 0;
  int disposeCalls = 0;
  bool disposed = false;

  @override
  double get widthDp => size.width.toDouble();

  @override
  double get heightDp => size.height.toDouble();

  @override
  Future<void> load() async {
    loadCalls++;
    if (!autoComplete) return;
    if (autoSucceed) {
      onLoaded();
    } else {
      onFailed('Simulated ad load failure');
    }
  }

  void completeSuccess() {
    if (!disposed) onLoaded();
  }

  void completeFailure([String message = 'No fill']) {
    if (!disposed) onFailed(message);
  }

  @override
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    disposeCalls++;
  }

  @override
  Widget buildWidget() => SizedBox(
    key: const Key('fake-admob-banner-surface'),
    width: widthDp,
    height: heightDp,
    child: const ColoredBox(color: Color(0xFFEFEBE9)),
  );
}

class _FakeAdsBackend implements AdsBackend {
  _FakeAdsBackend({
    this.consentAllowed = true,
    this.privacyOptionsNeeded = false,
    this.autoSucceed = true,
    this.autoComplete = true,
    this.adaptiveHeight = 56,
  });

  bool consentAllowed;
  bool privacyOptionsNeeded;
  bool autoSucceed;
  bool autoComplete;
  int adaptiveHeight;

  int consentCalls = 0;
  int sdkInitCalls = 0;
  int createBannerCalls = 0;
  final List<int> requestedWidths = <int>[];
  final List<String> requestedAdUnitIds = <String>[];
  final List<_FakeBannerHandle> createdHandles = <_FakeBannerHandle>[];

  @override
  bool get isSupportedPlatform => true;

  @override
  Future<bool> requestConsentAndCheckCanRequestAds({
    List<String> testDeviceIds = const <String>[],
  }) async {
    consentCalls++;
    return consentAllowed;
  }

  @override
  Future<bool> isPrivacyOptionsRequired() async => privacyOptionsNeeded;

  @override
  Future<void> showPrivacyOptionsForm() async {}

  @override
  Future<void> initializeSdk({
    List<String> testDeviceIds = const <String>[],
  }) async {
    sdkInitCalls++;
  }

  @override
  Future<AdSize?> getAdaptiveBannerSize(int widthDp) async {
    requestedWidths.add(widthDp);
    if (widthDp <= 0) return null;
    return AdSize(width: widthDp, height: adaptiveHeight);
  }

  @override
  BannerAdHandle createBannerAd({
    required String adUnitId,
    required AdSize size,
    required void Function() onLoaded,
    required void Function(String message) onFailed,
  }) {
    createBannerCalls++;
    requestedAdUnitIds.add(adUnitId);
    final handle = _FakeBannerHandle(
      size: size,
      onLoaded: onLoaded,
      onFailed: onFailed,
      autoSucceed: autoSucceed,
      autoComplete: autoComplete,
    );
    createdHandles.add(handle);
    return handle;
  }
}

class _TestAdHarness extends ConsumerStatefulWidget {
  const _TestAdHarness({required this.slot});

  final Widget slot;

  @override
  ConsumerState<_TestAdHarness> createState() => _TestAdHarnessState();
}

class _TestAdHarnessState extends ConsumerState<_TestAdHarness> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(
      () => ref.read(adsServiceProvider.notifier).initialize(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: const SizedBox.expand(),
      bottomNavigationBar: widget.slot,
    );
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Phase 12 AdsConfig & UMP Consent Tests', () {
    test('AdsConfig defaults strictly to Google official test IDs', () {
      expect(AdsConfig.useTestAds, isTrue);
      expect(
        AdsConfig.testAndroidAppId,
        'ca-app-pub-3940256099942544~3347511713',
      );
      expect(
        AdsConfig.bannerAdUnitId,
        'ca-app-pub-3940256099942544/9214589741',
      );
      expect(
        AdsConfig.testStandardBannerId,
        'ca-app-pub-3940256099942544/6300978111',
      );
      expect(AdsConfig.isUsingProductionBanner, isFalse);
    });

    test('AdsConfig strictly separates development/debug and production IDs and rejects App IDs as units', () {
      const String prodAppId = 'ca-app-pub-7641497638276280~5031284957';
      const String prodBannerId = 'ca-app-pub-7641497638276280/1603175837';

      expect(AdsConfig.isValidAppId(prodAppId), isTrue);
      expect(AdsConfig.isValidAppId(prodBannerId), isFalse);
      expect(AdsConfig.isValidAdUnitId(prodBannerId), isTrue);
      expect(AdsConfig.isValidAdUnitId(prodAppId), isFalse);

      // Debug builds can NEVER resolve a production banner unit ID.
      expect(
        AdsConfig.resolveBannerAdUnitId(
          useTestAds: false,
          productionBannerId: prodBannerId,
          isDebugBuild: true,
        ),
        AdsConfig.testBannerId,
      );

      // Release builds with USE_TEST_ADS=true still use the official test ID.
      expect(
        AdsConfig.resolveBannerAdUnitId(
          useTestAds: true,
          productionBannerId: prodBannerId,
          isDebugBuild: false,
        ),
        AdsConfig.testBannerId,
      );

      // Release builds with USE_TEST_ADS=false and valid banner unit ID select production ID.
      expect(
        AdsConfig.resolveBannerAdUnitId(
          useTestAds: false,
          productionBannerId: prodBannerId,
          isDebugBuild: false,
        ),
        prodBannerId,
      );

      // Release builds accidentally given an App ID (~) reject it safely back to test ID.
      expect(
        AdsConfig.resolveBannerAdUnitId(
          useTestAds: false,
          productionBannerId: prodAppId,
          isDebugBuild: false,
        ),
        AdsConfig.testBannerId,
      );

      // Production release strips debug test device IDs automatically.
      expect(
        AdsConfig.resolveTestDeviceIds(
          useTestAds: false,
          rawIds: '33BE2250B43518CCDA7DE426D04EE231',
          isDebugBuild: false,
        ),
        isEmpty,
      );
      expect(
        AdsConfig.resolveTestDeviceIds(
          useTestAds: true,
          rawIds: '33BE2250B43518CCDA7DE426D04EE231',
          isDebugBuild: true,
        ),
        <String>['33BE2250B43518CCDA7DE426D04EE231'],
      );
    });

    test('AdsService handles unavailable platform and backend exceptions without crashing', () async {
      final unavailableBackend = _FakeAdsBackend()..consentAllowed = true;
      final unsupported = _UnsupportedPlatformAdsBackend();
      final c1 = ProviderContainer(
        overrides: [adsBackendProvider.overrideWithValue(unsupported)],
      );
      addTearDown(c1.dispose);
      await c1.read(adsServiceProvider.notifier).initialize();
      expect(
        c1.read(adsServiceProvider).status,
        AdsInitializationStatus.unavailable,
      );
      expect(c1.read(adsServiceProvider).isReadyToLoadAds, isFalse);

      final throwing = _ThrowingInitAdsBackend();
      final c2 = ProviderContainer(
        overrides: [adsBackendProvider.overrideWithValue(throwing)],
      );
      addTearDown(c2.dispose);
      await c2.read(adsServiceProvider.notifier).initialize();
      expect(c2.read(adsServiceProvider).status, AdsInitializationStatus.error);
      expect(c2.read(adsServiceProvider).canRequestAds, isFalse);
      expect(unavailableBackend.sdkInitCalls, 0);
    });

    test('AdsService skips MobileAds.initialize when UMP consent is denied and deduplicates ready init', () async {
      final deniedBackend = _FakeAdsBackend(consentAllowed: false);
      final deniedContainer = ProviderContainer(
        overrides: [adsBackendProvider.overrideWithValue(deniedBackend)],
      );
      addTearDown(deniedContainer.dispose);

      await deniedContainer.read(adsServiceProvider.notifier).initialize();
      expect(deniedBackend.consentCalls, 1);
      expect(deniedBackend.sdkInitCalls, 0);
      expect(
        deniedContainer.read(adsServiceProvider).status,
        AdsInitializationStatus.consentDenied,
      );

      final allowedBackend = _FakeAdsBackend(
        consentAllowed: true,
        privacyOptionsNeeded: true,
      );
      final allowedContainer = ProviderContainer(
        overrides: [adsBackendProvider.overrideWithValue(allowedBackend)],
      );
      addTearDown(allowedContainer.dispose);

      await Future.wait<void>(<Future<void>>[
        allowedContainer.read(adsServiceProvider.notifier).initialize(),
        allowedContainer.read(adsServiceProvider.notifier).initialize(),
      ]);
      expect(allowedBackend.sdkInitCalls, 1);
      expect(
        allowedContainer.read(adsServiceProvider).isReadyToLoadAds,
        isTrue,
      );
      expect(
        allowedContainer.read(adsServiceProvider).isPrivacyOptionsRequired,
        isTrue,
      );
    });
  });

  group('Phase 12 AdSlot Widget & Placement Tests', () {
    testWidgets(
      '1 & 2 & 5 & 6: shows loading shimmer, displays loaded banner, prevents duplicates, and disposes cleanly',
      (WidgetTester tester) async {
        final _FakeAdsBackend backend = _FakeAdsBackend(autoComplete: false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [adsBackendProvider.overrideWithValue(backend)],
            child: const MaterialApp(home: _TestAdHarness(slot: AdSlot())),
          ),
        );
        await tester.pump();
        await tester.pump();

        // 1. Loading state visible with reserved placeholder height
        expect(find.byKey(const Key('ad-slot-loading')), findsOneWidget);
        expect(find.byKey(const Key('ad-slot-loaded')), findsNothing);
        expect(backend.createBannerCalls, 1);
        expect(
          backend.requestedAdUnitIds.single,
          'ca-app-pub-3940256099942544/9214589741',
        );

        // 6. Trigger parent rebuild -> no duplicate banner load
        await tester.pump();
        expect(backend.createBannerCalls, 1);

        // 2. Complete load -> actual ad widget shown
        backend.createdHandles.single.completeSuccess();
        await tester.pump();
        expect(find.byKey(const Key('ad-slot-loaded')), findsOneWidget);
        expect(
          find.byKey(const Key('fake-admob-banner-surface')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('ad-slot-loading')), findsNothing);

        // 5. Dispose unmounts banner cleanly and calls dispose
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(backend.createdHandles.single.disposeCalls, 1);
      },
    );

    testWidgets(
      '3 & 4: retries failed loads with limited backoff then hides without blank space',
      (WidgetTester tester) async {
        final _FakeAdsBackend backend = _FakeAdsBackend(autoSucceed: false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [adsBackendProvider.overrideWithValue(backend)],
            child: MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: _TestAdHarness(
                  slot: AdSlot(
                    maxRetries: 2,
                    retryDelayBuilder: (_) => const Duration(milliseconds: 20),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        // Initial attempt + 2 exponential-backoff retries = 3 total attempts
        await tester.pump(const Duration(milliseconds: 30));
        await tester.pump(const Duration(milliseconds: 30));
        await tester.pumpAndSettle();

        expect(backend.createBannerCalls, 3);
        expect(find.byKey(const Key('ad-slot-loading')), findsNothing);
        expect(find.byKey(const Key('ad-slot-loaded')), findsNothing);
        for (final _FakeBannerHandle h in backend.createdHandles) {
          expect(h.disposeCalls, 1);
        }
      },
    );

    testWidgets(
      '9: calculates anchored adaptive banner width dynamically from container width',
      (WidgetTester tester) async {
        Future<int> measureRequestedWidth(double width) async {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = Size(width, 720);
          addTearDown(tester.view.reset);

          final _FakeAdsBackend backend = _FakeAdsBackend(autoSucceed: true);
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey<double>(width),
              overrides: [adsBackendProvider.overrideWithValue(backend)],
              child: const MaterialApp(home: _TestAdHarness(slot: AdSlot())),
            ),
          );
          await tester.pump();
          await tester.pumpAndSettle();
          return backend.requestedWidths.last;
        }

        expect(await measureRequestedWidth(320), 320);
        expect(await measureRequestedWidth(412), 412);
      },
    );

    testWidgets(
      '7 & 8 & 10: places single banner below AppBottomNav, above system nav inset, and never reloads across tab switches',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        final _FakeAdsBackend backend = _FakeAdsBackend(
          consentAllowed: true,
          autoSucceed: true,
          adaptiveHeight: 54,
        );
        final router = createAppRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              adsBackendProvider.overrideWithValue(backend),
            ],
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(bottom: 34),
                disableAnimations: true,
              ),
              child: MaterialApp.router(routerConfig: router),
            ),
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();

        // 7. Banner exists strictly ONCE and sits BELOW AppBottomNav
        expect(find.byType(AdSlot), findsOneWidget);
        expect(find.byKey(const Key('ad-slot-loaded')), findsOneWidget);

        final Rect navRect = tester.getRect(find.byType(AppBottomNav));
        final Rect adRect = tester.getRect(
          find.byKey(const Key('ad-slot-loaded')),
        );
        expect(adRect.top, greaterThanOrEqualTo(navRect.bottom));

        // 8. System navigation inset (34 dp at bottom) is respected cleanly
        expect(adRect.bottom, lessThanOrEqualTo(844 - 34));

        final int initialCreateCount = backend.createBannerCalls;
        expect(initialCreateCount, 1);

        // 10. Switching across Journal, Analytics, Settings, and Home never reloads banner
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-3')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-4')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-0')));
        await tester.pumpAndSettle();

        expect(backend.createBannerCalls, initialCreateCount);
        expect(find.byKey(const Key('ad-slot-loaded')), findsOneWidget);
      },
    );

    testWidgets(
      '11: avoids horizontal overflow if viewport shrinks below loaded banner width',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(412, 720);
        addTearDown(tester.view.reset);

        final _FakeAdsBackend backend = _FakeAdsBackend(
          autoSucceed: true,
          autoComplete: true,
          adaptiveHeight: 54,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [adsBackendProvider.overrideWithValue(backend)],
            child: const MaterialApp(
              home: _TestAdHarness(slot: SizedBox(width: 412, child: AdSlot())),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ad-slot-loaded')), findsOneWidget);

        // Shrink container narrower than the loaded 412dp ad handle without overflow error.
        await tester.pumpWidget(
          ProviderScope(
            overrides: [adsBackendProvider.overrideWithValue(backend)],
            child: const MaterialApp(
              home: _TestAdHarness(slot: SizedBox(width: 300, child: AdSlot())),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _UnsupportedPlatformAdsBackend extends _FakeAdsBackend {
  @override
  bool get isSupportedPlatform => false;
}

class _ThrowingInitAdsBackend extends _FakeAdsBackend {
  @override
  Future<bool> requestConsentAndCheckCanRequestAds({
    List<String> testDeviceIds = const <String>[],
  }) async {
    throw StateError('Consent check failed offline');
  }
}
