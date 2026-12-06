import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/authentication/auth_controller.dart';
import 'features/authentication/auth_state.dart';
import 'features/data/expense_data_provider.dart';
import 'features/settings/notification_settings_controller.dart';
import 'core/storage/cache_manager.dart';
import 'core/theme/app_theme.dart';
import 'routing/app_router.dart';

final Provider<GoRouter> appRouterProvider = Provider<GoRouter>((Ref ref) {
  final ValueNotifier<AuthState> authRefresh = ValueNotifier<AuthState>(
    ref.read(authControllerProvider),
  );
  ref.listen<AuthState>(authControllerProvider, (AuthState? prev, AuthState next) {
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
        ref.read(notificationSettingsControllerProvider.notifier).refreshOnAppResume(),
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

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Expense Journal & Budget',
      debugShowCheckedModeBanner: false,
      theme: buildLightTheme(),
      themeMode: ThemeMode.light,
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
