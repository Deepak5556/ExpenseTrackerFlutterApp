import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../core/storage/cache_manager.dart';
import '../core/theme/app_design_tokens.dart';
import '../features/authentication/auth_state.dart';
import '../features/authentication/presentation/auth_screens.dart';
import '../features/analytics/presentation/analytics_screen.dart';
import '../features/analytics/presentation/paid_by_for_detail_screen.dart';
import '../features/dashboard/presentation/home_screen.dart';
import '../features/expenses/presentation/add_transaction_screen.dart';
import '../features/people/presentation/people_management_screen.dart';
import '../features/reports/presentation/monthly_report_screen.dart';
import '../features/reports/presentation/pdf_reports_screen.dart';
import '../features/settings/presentation/appearance_settings_screen.dart';
import '../features/settings/presentation/budgets_screen.dart';
import '../features/settings/presentation/categories_screen.dart';
import '../features/settings/presentation/google_sheets_connection_screen.dart';
import '../features/settings/presentation/navigation_settings_screen.dart';
import '../features/settings/presentation/notifications_screen.dart';
import '../features/settings/presentation/profile_screen.dart';
import '../features/settings/presentation/privacy_screen.dart';
import '../features/settings/presentation/spreadsheet_selection_screen.dart';
import '../features/settings/presentation/salary_screen.dart';
import '../features/settings/presentation/testing_screen.dart';
import '../features/splits/presentation/person_split_detail_screen.dart';
import '../features/splits/presentation/repayment_detail_screen.dart';
import '../features/splits/presentation/splits_settlements_screen.dart';
import '../features/transactions/presentation/transaction_detail_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/transactions/presentation/journal_screen.dart';
import 'app_shell.dart';

final GoRouter appRouter = createAppRouter();

GoRouter createAppRouter({
  String initialLocation = '/home',
  Listenable? refreshListenable,
  AuthState Function()? authState,
  CacheManager Function()? cacheManager,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: refreshListenable,
    redirect: authState == null
        ? null
        : (BuildContext context, GoRouterState route) {
            final AuthState auth = authState();
            final String path = route.uri.path;
            const Set<String> entryPaths = <String>{
              '/splash',
              '/onboarding',
              '/login',
              '/reconnect',
              '/auth/connected',
            };
            if (auth is AuthRestoring) {
              return path == '/splash' ? null : '/splash';
            }
            if (auth.onboardingRequired) {
              return path == '/onboarding' ? null : '/onboarding';
            }
            if (path == '/onboarding') {
              return auth is AuthSignedIn ? '/auth/connected' : '/login';
            }
            if (auth is AuthSignedIn) {
              final CacheManager? cache = cacheManager?.call();
              final AccountSpreadsheetConnection? accountConn =
                  cache?.getAccountConnection(auth.user.id) ??
                  cache?.getAccountConnection(auth.user.email);
              if (path == '/home' &&
                  accountConn != null &&
                  accountConn.connectionStatus == 'missing') {
                return '/select-spreadsheet';
              }
              if (path == '/splash' ||
                  path == '/login' ||
                  (path == '/reconnect' &&
                      !route.uri.queryParameters.containsKey('reason')) ||
                  path == '/auth/connected') {
                final String landing = cache?.lastRestorableTab ?? '/home';
                if (accountConn != null) {
                  if (accountConn.spreadsheetId.isNotEmpty &&
                      accountConn.connectionStatus == 'connected') {
                    return landing;
                  }
                  return '/select-spreadsheet';
                }
                final String? savedId = cache?.spreadsheetId;
                final String? savedEmail = cache?.connectedAccountEmail;
                final String currentEmail = auth.user.email;
                final bool accountMatches =
                    savedEmail == null ||
                    savedEmail.isEmpty ||
                    savedEmail.toLowerCase() == currentEmail.toLowerCase();
                if (savedId != null && savedId.isNotEmpty && accountMatches) {
                  return landing;
                }
                return '/select-spreadsheet';
              }
              return null;
            }
            if (auth is AuthReconnectRequired) {
              return path == '/reconnect' ? null : '/reconnect';
            }
            if (auth is AuthSignedOut || auth is AuthNeedsAuthorization) {
              if (auth is AuthBusy) {
                return null;
              }
              if (path == '/splash') {
                return '/login';
              }
              if (path == '/reconnect' || path == '/auth/connected') {
                return '/login';
              }
              if (!entryPaths.contains(path)) {
                return '/login';
              }
            }
            return null;
          },
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (
          BuildContext context,
          GoRouterState state,
          StatefulNavigationShell navigationShell,
        ) => AppShell(navigationShell: navigationShell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/home',
                name: 'home',
                builder: (BuildContext context, GoRouterState state) =>
                    const TabScrollResetScope(
                      branchIndex: 0,
                      child: HomeScreen(),
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/journal',
                name: 'journal',
                builder: (BuildContext context, GoRouterState state) =>
                    const TabScrollResetScope(
                      branchIndex: 1,
                      child: JournalScreen(),
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/add',
                name: 'add',
                builder: (BuildContext context, GoRouterState state) =>
                    TabScrollResetScope(
                      branchIndex: 2,
                      child: AddTransactionScreen(
                        initialType:
                            state.uri.queryParameters['type'] ?? 'expense',
                      ),
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/analytics',
                name: 'analytics',
                builder: (BuildContext context, GoRouterState state) =>
                    const TabScrollResetScope(
                      branchIndex: 3,
                      child: AnalyticsScreen(),
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/settings',
                name: 'settings',
                builder: (BuildContext context, GoRouterState state) =>
                    const TabScrollResetScope(
                      branchIndex: 4,
                      child: SettingsScreen(),
                    ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/splash',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const SplashScreen()),
      ),
      GoRoute(
        path: '/onboarding',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const OnboardingScreen()),
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const LoginScreen()),
      ),
      GoRoute(
        path: '/reconnect',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          ReconnectScreen(
            initialReason: ReconnectReason.fromQuery(
              state.uri.queryParameters['reason'],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/setup-sheet',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const SpreadsheetSelectionScreen()),
      ),
      GoRoute(
        path: '/select-spreadsheet',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const SpreadsheetSelectionScreen()),
      ),
      GoRoute(
        path: '/auth/connected',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const ConnectedScreen()),
      ),
      GoRoute(
        path: '/categories',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const CategoriesScreen(),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/people',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const PeopleManagementScreen(),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/splits',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const SplitsSettlementsScreen(),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/splits/person/:personId',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          PersonSplitDetailScreen(personId: state.pathParameters['personId']!),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/repayment/:repaymentId',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          RepaymentDetailScreen(
            repaymentId: state.pathParameters['repaymentId']!,
          ),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/paid-by',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const PaidByForDetailScreen(isPaidBy: true),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/paid-for',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const PaidByForDetailScreen(isPaidBy: false),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/transaction/:id',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          TransactionDetailScreen(transactionId: state.pathParameters['id']!),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/transaction/:id/edit',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          AddTransactionScreen(transactionId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/salary',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const SalaryScreen(), secondaryBackToHome: true),
      ),
      GoRoute(
        path: '/connect-spreadsheet',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const GoogleSheetsConnectionScreen(),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/notifications',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const NotificationsScreen(),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/account-settings',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const NavigationSettingsScreen(),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/navigation-settings',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const NavigationSettingsScreen(),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/budgets',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const BudgetsScreen(), secondaryBackToHome: true),
      ),
      GoRoute(
        path: '/profile',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const ProfileScreen(), secondaryBackToHome: true),
      ),
      GoRoute(
        path: '/privacy',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const PrivacyScreen(), secondaryBackToHome: true),
      ),
      GoRoute(
        path: '/reports',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          MonthlyReportScreen(
            initialYear: int.tryParse(state.uri.queryParameters['year'] ?? ''),
            initialMonth: int.tryParse(
              state.uri.queryParameters['month'] ?? '',
            ),
          ),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/pdf-reports',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const PdfReportsScreen(),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/appearance',
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const AppearanceSettingsScreen(),
          secondaryBackToHome: true,
        ),
      ),
      GoRoute(
        path: '/testing',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const TestingScreen(), secondaryBackToHome: true),
      ),
    ],
  );
}

CustomTransitionPage<void> _fadePage(
  GoRouterState state,
  Widget child, {
  bool secondaryBackToHome = false,
}) => CustomTransitionPage<void>(
  key: state.pageKey,
  transitionDuration: AppMotion.page,
  reverseTransitionDuration: AppMotion.page,
  child: secondaryBackToHome ? _SecondaryBackGuard(child: child) : child,
  transitionsBuilder:
      (
        BuildContext context,
        Animation<double> animation,
        Animation<double> secondaryAnimation,
        Widget child,
      ) => MediaQuery.disableAnimationsOf(context)
      ? child
      : FadeTransition(opacity: animation, child: child),
);

/// Prevents unpoppable secondary routes (e.g. deep links) from exiting the app
/// by sending Android system back directly to `/home` while letting pushed
/// stacks pop cleanly back toward Home.
class _SecondaryBackGuard extends StatelessWidget {
  const _SecondaryBackGuard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bool canPop = GoRouter.maybeOf(context)?.canPop() ?? false;
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (bool didPop, dynamic _) {
        if (didPop) return;
        GoRouter.maybeOf(context)?.go('/home');
      },
      child: child,
    );
  }
}
