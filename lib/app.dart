import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/authentication/auth_controller.dart';
import 'features/authentication/auth_state.dart';
import 'features/data/expense_data_provider.dart';
import 'features/settings/appearance_preferences_controller.dart';
import 'features/settings/notification_settings_controller.dart';
import 'core/storage/cache_config.dart';
import 'core/storage/cache_manager.dart';
import 'core/theme/app_theme.dart';
import 'routing/app_router.dart';
import 'services/notification_navigation_service.dart';
import 'services/notification_service.dart';

final Provider<GoRouter> appRouterProvider = Provider<GoRouter>((Ref ref) {
  final ValueNotifier<AuthState> authRefresh = ValueNotifier<AuthState>(
    ref.read(authControllerProvider),
  );
  ref.listen<AuthState>(authControllerProvider, (
    AuthState? prev,
    AuthState next,
  ) {
    authRefresh.value = next;
    if (next is AuthSignedOut && prev is! AuthSignedOut) {
      ref.invalidate(expenseDataProvider);
    } else if (next is AuthSignedIn &&
        prev is AuthSignedIn &&
        prev.user.id != next.user.id) {
      ref.invalidate(expenseDataProvider);
    }
  });
  final GoRouter router = createAppRouter(
    initialLocation: '/splash',
    refreshListenable: authRefresh,
    authState: () => authRefresh.value,
    cacheManager: () => ref.read(cacheManagerProvider),
  );
  void onRouteChanged() {
    if (ref.read(authControllerProvider) is AuthSignedIn) {
      unawaited(ref.read(authControllerProvider.notifier).recordActivity());
      final String path = router.routerDelegate.currentConfiguration.uri.path;
      if (SharedPreferencesCacheManager.allowedRestorableTabs.contains(path)) {
        unawaited(ref.read(cacheManagerProvider).setLastRestorableTab(path));
      }
    }
  }

  router.routerDelegate.addListener(onRouteChanged);
  ref.onDispose(() {
    router.routerDelegate.removeListener(onRouteChanged);
    router.dispose();
    authRefresh.dispose();
  });
  return router;
});

class ExpenseJournalApp extends ConsumerStatefulWidget {
  const ExpenseJournalApp({super.key});

  @override
  ConsumerState<ExpenseJournalApp> createState() => _ExpenseJournalAppState();
}

class _ExpenseJournalAppState extends ConsumerState<ExpenseJournalApp>
    with WidgetsBindingObserver {
  StreamSubscription<NotificationTapSignal>? _tapSubscription;
  GoRouter? _observedRouter;
  bool _notificationWiringStarted = false;
  Future<void>? _inFlightResume;
  DateTime? _lastResumeAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(ref.read(cacheManagerProvider).clearTemporaryScreenState());
    Future<void>.microtask(_wireNotificationNavigation);
  }

  Future<void> _wireNotificationNavigation() async {
    if (_notificationWiringStarted || !mounted) return;
    _notificationWiringStarted = true;
    final NotificationBackend backend = ref.read(notificationBackendProvider);
    if (backend is NotificationService) {
      await backend.initialize();
      if (!mounted) return;
      _tapSubscription ??= backend.tapEvents.listen((
        NotificationTapSignal signal,
      ) {
        if (!mounted) return;
        unawaited(
          ref
              .read(notificationNavigationServiceProvider)
              .handleNotificationTap(
                signal,
                router: ref.read(appRouterProvider),
              ),
        );
      });
      final NotificationTapSignal? initialSignal = await backend
          .getInitialLaunchNotification();
      if (initialSignal != null && mounted) {
        await ref
            .read(notificationNavigationServiceProvider)
            .handleNotificationTap(
              initialSignal,
              router: ref.read(appRouterProvider),
            );
      }
    }
  }

  void _attachRouterListener(GoRouter router) {
    if (identical(_observedRouter, router)) return;
    _observedRouter?.routerDelegate.removeListener(_onRouterChanged);
    _observedRouter = router;
    router.routerDelegate.addListener(_onRouterChanged);
  }

  void _onRouterChanged() {
    if (!mounted) return;
    final NotificationNavigationService nav = ref.read(
      notificationNavigationServiceProvider,
    );
    if (nav.pendingPayload == null) return;
    final GoRouter router = ref.read(appRouterProvider);
    unawaited(nav.flushPendingNavigation(router: router));
  }

  @override
  void dispose() {
    _tapSubscription?.cancel();
    _observedRouter?.routerDelegate.removeListener(_onRouterChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      unawaited(ref.read(authControllerProvider.notifier).recordActivity());
      return;
    }
    if (state == AppLifecycleState.resumed) {
      if (_inFlightResume != null) return;
      final DateTime now = ref.read(clockProvider)();
      if (_lastResumeAt != null &&
          now.difference(_lastResumeAt!) < const Duration(seconds: 5)) {
        return;
      }
      _lastResumeAt = now;
      final Future<void> run = _handleAppResumedSafe();
      _inFlightResume = run;
      unawaited(
        run.whenComplete(() {
          if (identical(_inFlightResume, run)) {
            _inFlightResume = null;
          }
        }),
      );
    }
  }

  Future<void> _handleAppResumedSafe() async {
    try {
      final bool valid = await ref
          .read(authControllerProvider.notifier)
          .handleAppResumed()
          .timeout(const Duration(seconds: 10), onTimeout: () => true);
      if (!valid || !mounted) return;
      unawaited(
        ref
            .read(notificationSettingsControllerProvider.notifier)
            .refreshOnAppResume(),
      );
      if (!mounted) return;
      final data = ref.read(expenseDataProvider);
      if (data.isConnected) {
        await ref
            .read(expenseDataProvider.notifier)
            .refresh(force: false)
            .timeout(const Duration(seconds: 15), onTimeout: () {});
      }
    } catch (_) {
      // Never block or freeze the UI if background resume checks fail or time out.
    }
  }

  int? _themeBucket;
  String? _cachedThemeKey;
  ThemeData? _cachedLightTheme;
  ThemeData? _cachedDarkTheme;

  (ThemeData, ThemeData) _themesForWidth(
    double width,
    AppearancePreferencesState appearance,
  ) {
    final int bucket = width < 360
        ? 0
        : width >= 600
        ? 2
        : 1;
    final String key =
        '$bucket|${appearance.paletteId}|${appearance.customPalette.hashCode}';
    if (_cachedLightTheme != null &&
        _cachedDarkTheme != null &&
        _themeBucket == bucket &&
        _cachedThemeKey == key) {
      return (_cachedLightTheme!, _cachedDarkTheme!);
    }
    _themeBucket = bucket;
    _cachedThemeKey = key;
    _cachedLightTheme = buildThemeForPalette(
      appearance.resolvePalette(Brightness.light),
      logicalWidth: width,
    );
    _cachedDarkTheme = buildThemeForPalette(
      appearance.resolvePalette(Brightness.dark),
      logicalWidth: width,
    );
    return (_cachedLightTheme!, _cachedDarkTheme!);
  }

  @override
  Widget build(BuildContext context) {
    final GoRouter router = ref.watch(appRouterProvider);
    _attachRouterListener(router);
    ref.listen<AuthState>(authControllerProvider, (
      AuthState? prev,
      AuthState next,
    ) {
      if (next is AuthSignedIn && prev is! AuthSignedIn) {
        final NotificationNavigationService nav = ref.read(
          notificationNavigationServiceProvider,
        );
        if (nav.pendingPayload == null) return;
        Future<void>.microtask(() {
          if (!mounted) return;
          unawaited(
            nav.flushPendingNavigation(router: ref.read(appRouterProvider)),
          );
        });
      }
    });
    final MediaQueryData? maybeMedia = MediaQuery.maybeOf(context);
    final double logicalWidth = maybeMedia?.size.width ?? 390;
    final AppearancePreferencesState appearance = ref.watch(
      appearancePreferencesProvider,
    );
    final (ThemeData lightTheme, ThemeData darkTheme) = _themesForWidth(
      logicalWidth,
      appearance,
    );
    return MaterialApp.router(
      title: 'Kanakupillai',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: appearance.themeMode.materialThemeMode,
      routerConfig: router,
      builder: (BuildContext context, Widget? child) {
        final MediaQueryData mediaQuery = MediaQuery.of(context);
        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: mediaQuery.textScaler.clamp(
              minScaleFactor: 0.85,
              maxScaleFactor: 2.2,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
