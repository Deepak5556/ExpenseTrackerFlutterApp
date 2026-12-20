import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/authentication/auth_controller.dart';
import 'features/authentication/auth_state.dart';
import 'features/data/expense_data_provider.dart';
import 'features/settings/appearance_preferences_controller.dart';
import 'features/settings/notification_settings_controller.dart';
import 'core/storage/cache_manager.dart';
import 'core/theme/app_theme.dart';
import 'routing/app_router.dart';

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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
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
      unawaited(
        ref
            .read(notificationSettingsControllerProvider.notifier)
            .refreshOnAppResume(),
      );
      unawaited(() async {
        final bool valid = await ref
            .read(authControllerProvider.notifier)
            .handleAppResumed();
        if (!valid || !mounted) return;
        final data = ref.read(expenseDataProvider);
        if (data.isConnected) {
          await ref.read(expenseDataProvider.notifier).refresh(force: false);
        }
      }());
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
      routerConfig: ref.watch(appRouterProvider),
      builder: (BuildContext context, Widget? child) {
        final MediaQueryData mediaQuery = MediaQuery.of(context);
        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: mediaQuery.textScaler.clamp(
              minScaleFactor: 0.9,
              maxScaleFactor: 1.3,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
