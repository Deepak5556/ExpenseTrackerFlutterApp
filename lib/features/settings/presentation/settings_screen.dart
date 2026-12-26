import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_info.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/spreadsheet_url_parser.dart';
import '../../../core/widgets/budget_goal_card.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../authentication/auth_controller.dart';
import '../../authentication/auth_state.dart';
import '../../data/expense_data_provider.dart';
import '../../notifications/notification_center_controller.dart';
import '../../people/presentation/people_management_screen.dart';
import '../../reports/presentation/monthly_report_screen.dart';
import '../../reports/presentation/pdf_reports_screen.dart';
import '../../splits/presentation/splits_settlements_screen.dart';
import '../appearance_preferences_controller.dart';
import '../notification_settings_controller.dart';
import 'appearance_settings_screen.dart';
import 'budgets_screen.dart';
import 'categories_screen.dart';
import 'google_sheets_connection_screen.dart';
import 'navigation_settings_screen.dart';
import 'notifications_screen.dart';
import 'privacy_screen.dart';
import 'profile_screen.dart';
import 'salary_screen.dart';
import 'testing_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _pushOrNavigate(
    BuildContext context,
    String route,
    Widget fallbackScreen,
  ) {
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(route);
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => fallbackScreen));
  }

  bool _matches(String keywords) {
    final String q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return keywords.toLowerCase().contains(q);
  }

  Future<void> _syncNow(ExpenseDataState data) async {
    if (!data.isConnected) {
      _pushOrNavigate(
        context,
        '/connect-spreadsheet',
        const GoogleSheetsConnectionScreen(),
      );
      return;
    }
    try {
      await ref.read(expenseDataProvider.notifier).refresh(force: true);
      if (mounted) {
        AppFeedback.showSuccess(
          context,
          'Synced latest data from Google Sheets',
        );
      }
    } catch (_) {
      if (mounted) {
        AppFeedback.showError(
          context,
          'Could not sync right now. Check connection and try again.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final AuthState auth = ref.watch(authControllerProvider);
    final AppearancePreferencesState appearance = ref.watch(
      appearancePreferencesProvider,
    );
    final NotificationSettingsState notifSettings = ref.watch(
      notificationSettingsControllerProvider,
    );
    final AppInfo appInfo =
        ref.watch(appInfoProvider).value ?? AppInfo.fallback();
    final int unreadNotifications = ref
        .watch(notificationCenterProvider)
        .unreadCount;
    final AppThemeExtension colors = context.appColors;

    final String displayName = data.displayName.isNotEmpty
        ? data.displayName
        : (auth.account?.displayName ?? 'Kanakupillai User');
    final String email = (data.accountEmail ?? auth.account?.email ?? '')
        .trim();
    final String lastSyncLabel = data.lastSyncTime != null
        ? DateFormat('d MMM, hh:mm a').format(data.lastSyncTime!.toLocal())
        : 'Not synced yet';

    final String notifSummary = !notifSettings.preferences.masterEnabled
        ? 'Reminders paused · Tap to configure alerts & sounds'
        : '${notifSettings.preferences.activeSlots.length} daily reminder'
              '${notifSettings.preferences.activeSlots.length == 1 ? '' : 's'} · '
              '${notifSettings.preferences.selectedSound.displayName}';

    final bool showAccount = _matches(
      'account settings profile google sign out reconnect switch $displayName $email',
    );
    final bool showAppearance = _matches(
      'appearance feedback theme color palette dark light custom ember blue teal purple green pink delete sound vibration',
    );
    final bool showExpenseManagement = _matches(
      'expense management salary monthly budget goal categories people contacts splits settlements',
    );
    final bool showNotifications = _matches(
      'notifications reminder preferences schedule history morning afternoon night alerts sounds coin drop cash chime soft bell',
    );
    final bool showDataSync = _matches(
      'data synchronization sync now google sheets workbook last synced connect',
    );
    final bool showReports = _matches(
      'reports monthly pdf export expense income summary download share saved folder',
    );
    final bool showSecurityPrivacy = _matches(
      'security privacy policy data storage permissions google drive',
    );
    final bool showAbout = _matches(
      'about kanakupillai version ${appInfo.version} build ${appInfo.buildNumber} testing diagnostics app info license',
    );

    final bool anyMatch =
        showAccount ||
        showAppearance ||
        showExpenseManagement ||
        showNotifications ||
        showDataSync ||
        showReports ||
        showSecurityPrivacy ||
        showAbout;

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(title: const Text('Settings')),
      body: ResponsivePage(
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.x3),
              child: TextField(
                key: const Key('settings-search-field'),
                controller: _searchController,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search settings (salary, notifications, PDF…)',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.clear_rounded),
                        )
                      : null,
                ),
                onChanged: (String value) => setState(() => _query = value),
              ),
            ),
            if (!anyMatch)
              SurfaceCard(
                child: EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No matching settings',
                  message: 'Try another keyword like salary, notifications, or PDF reports.',
                  actionLabel: 'Clear search',
                  onAction: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                ),
              ),
            if (showAccount)
              SettingsSectionCard(
                title: 'Account',
                child: Column(
                  children: <Widget>[
                    SettingsNavigationTile(
                      key: const Key('settings-navigation-tile'),
                      icon: Icons.manage_accounts_outlined,
                      title: 'Account Settings',
                      subtitle: 'Manage Google account, workbook, reconnect & sign out',
                      onTap: () => _pushOrNavigate(
                        context,
                        '/account-settings',
                        const NavigationSettingsScreen(),
                      ),
                    ),
                    const Divider(height: 1),
                    SettingsNavigationTile(
                      key: const Key('settings-profile-tile'),
                      icon: Icons.badge_outlined,
                      title: 'Profile',
                      subtitle: email.isNotEmpty
                          ? '$displayName · $email'
                          : displayName,
                      onTap: () => _pushOrNavigate(
                        context,
                        '/profile',
                        const ProfileScreen(),
                      ),
                    ),
                  ],
                ),
              ),
            if (showAppearance)
              SettingsSectionCard(
                title: 'Appearance',
                child: SettingsNavigationTile(
                  key: const Key('settings-appearance-tile'),
                  icon: Icons.palette_outlined,
                  iconGradient: colors.brandGradient,
                  title: 'Appearance & Feedback',
                  subtitle:
                      '${appearance.resolvePalette(Theme.of(context).brightness).name} · ${appearance.themeMode.label}',
                  onTap: () => _pushOrNavigate(
                    context,
                    '/appearance',
                    const AppearanceSettingsScreen(),
                  ),
                ),
              ),
            if (showExpenseManagement)
              SettingsSectionCard(
                title: 'Expense Management',
                child: Column(
                  children: <Widget>[
                    SettingsNavigationTile(
                      key: const Key('settings-monthly-salary-tile'),
                      icon: Icons.payments_outlined,
                      title: 'Monthly salary',
                      subtitle: formatMoney(
                        data.salaryMinor,
                        currency: data.currency,
                      ),
                      onTap: () => _pushOrNavigate(
                        context,
                        '/salary',
                        const SalaryScreen(),
                      ),
                    ),
                    const Divider(height: 1),
                    SettingsNavigationTile(
                      key: const Key('settings-monthly-budget-tile'),
                      icon: Icons.track_changes_rounded,
                      title: 'Monthly budget goal',
                      subtitle: data.monthlyBudgetMinor > 0
                          ? formatMoney(
                              data.monthlyBudgetMinor,
                              currency: data.currency,
                            )
                          : 'Not set · Tap to set goal',
                      onTap: () => showSetBudgetGoalSheet(
                        context,
                        ref,
                        currentBudgetMinor: data.monthlyBudgetMinor,
                        currency: data.currency,
                      ),
                    ),
                    const Divider(height: 1),
                    SettingsNavigationTile(
                      key: const Key('settings-categories-tile'),
                      icon: Icons.category_outlined,
                      title: 'Categories',
                      subtitle:
                          '${data.categories.where((c) => c.isActive).length} active categories',
                      onTap: () => _pushOrNavigate(
                        context,
                        '/categories',
                        const CategoriesScreen(),
                      ),
                    ),
                    const Divider(height: 1),
                    SettingsNavigationTile(
                      key: const Key('settings-budgets-tile'),
                      icon: Icons.savings_outlined,
                      title: 'Category budgets',
                      subtitle: 'Per-category monthly spend limits',
                      onTap: () => _pushOrNavigate(
                        context,
                        '/budgets',
                        const BudgetsScreen(),
                      ),
                    ),
                    const Divider(height: 1),
                    SettingsNavigationTile(
                      key: const Key('settings-people-tile'),
                      icon: AppIcons.people,
                      title: 'People management',
                      subtitle: '${data.activePeople.length} saved contacts',
                      onTap: () => _pushOrNavigate(
                        context,
                        '/people',
                        const PeopleManagementScreen(),
                      ),
                    ),
                    const Divider(height: 1),
                    SettingsNavigationTile(
                      key: const Key('settings-splits-tile'),
                      icon: AppIcons.split,
                      title: 'Splits & Settlements',
                      subtitle: 'Shared balances and settlements',
                      onTap: () => _pushOrNavigate(
                        context,
                        '/splits',
                        const SplitsSettlementsScreen(),
                      ),
                    ),
                  ],
                ),
              ),
            if (showNotifications)
              SettingsSectionCard(
                title: 'Notifications',
                child: SettingsNavigationTile(
                  key: const Key('settings-notifications-tile'),
                  icon: Icons.notifications_active_outlined,
                  title: 'Notifications',
                  subtitle: notifSummary,
                  trailingBadge: unreadNotifications > 0
                      ? Container(
                          key: const Key('settings-notif-unread-badge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.orangePillSurface,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Text(
                            '$unreadNotifications',
                            style: TextStyle(
                              color: colors.orangePillText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : null,
                  onTap: () => _pushOrNavigate(
                    context,
                    '/notifications',
                    const NotificationsScreen(),
                  ),
                ),
              ),
            if (showDataSync)
              SettingsSectionCard(
                title: 'Data & Synchronization',
                child: Column(
                  children: <Widget>[
                    SettingsNavigationTile(
                      key: const Key('settings-sync-now-tile'),
                      icon: Icons.sync_rounded,
                      title: 'Sync with Google Sheets',
                      subtitle: data.loading
                          ? 'Syncing latest records…'
                          : 'Last synced: $lastSyncLabel',
                      onTap: () {
                        if (!data.loading) {
                          _syncNow(data);
                        }
                      },
                    ),
                    const Divider(height: 1),
                    SettingsNavigationTile(
                      key: const Key('settings-workbook-tile'),
                      icon: Icons.table_chart_rounded,
                      title: 'Connected workbook',
                      subtitle: data.isConnected
                          ? '${data.spreadsheetName ?? 'Kanakupillai'} (${SpreadsheetUrlParser.maskId(data.spreadsheetId)})'
                          : 'Not connected · Tap to connect or create',
                      onTap: () => _pushOrNavigate(
                        context,
                        '/connect-spreadsheet',
                        const GoogleSheetsConnectionScreen(),
                      ),
                    ),
                  ],
                ),
              ),
            if (showReports)
              SettingsSectionCard(
                title: 'Reports',
                child: Column(
                  children: <Widget>[
                    SettingsNavigationTile(
                      key: const Key('settings-monthly-reports-tile'),
                      icon: Icons.picture_as_pdf_rounded,
                      title: 'Export Financial Summary PDF',
                      subtitle: 'Red-orange multi-page A4 report · Preview, download & share',
                      onTap: () => _pushOrNavigate(
                        context,
                        '/reports',
                        const MonthlyReportScreen(),
                      ),
                    ),
                    const Divider(height: 1),
                    SettingsNavigationTile(
                      key: const Key('settings-pdf-reports-manager-tile'),
                      icon: Icons.folder_copy_rounded,
                      title: 'PDF Reports',
                      subtitle: 'View, search, open, share, export & delete saved PDFs',
                      onTap: () => _pushOrNavigate(
                        context,
                        '/pdf-reports',
                        const PdfReportsScreen(),
                      ),
                    ),
                  ],
                ),
              ),
            if (showSecurityPrivacy)
              SettingsSectionCard(
                title: 'Security & Privacy',
                child: SettingsNavigationTile(
                  key: const Key('settings-privacy-tile'),
                  icon: Icons.privacy_tip_rounded,
                  title: 'Privacy Policy & Data Storage',
                  subtitle: 'Zero app server · Data stays in your personal Google Sheet',
                  onTap: () => _pushOrNavigate(
                    context,
                    '/privacy',
                    const PrivacyScreen(),
                  ),
                ),
              ),
            if (showAbout)
              SettingsSectionCard(
                title: 'About',
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.x2),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              gradient: colors.brandGradient,
                              borderRadius: BorderRadius.circular(
                                AppRadius.tile - 4,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.account_balance_wallet_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.x3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Kanakupillai',
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Personal Expense Tracker synced with your Google Drive & Sheets',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: colors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.x2,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'App Version',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(color: colors.textSecondary),
                            ),
                          ),
                          Text(
                            appInfo.version,
                            key: const Key('settings-about-version'),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.x2,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'Build Number',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(color: colors.textSecondary),
                            ),
                          ),
                          Text(
                            appInfo.buildNumber,
                            key: const Key('settings-about-build'),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    SettingsNavigationTile(
                      key: const Key('settings-testing-tile'),
                      icon: Icons.fact_check_outlined,
                      title: 'Testing',
                      subtitle:
                          'Version v${appInfo.version} (${appInfo.buildNumber}) · Diagnostics & runtime status',
                      onTap: () => _pushOrNavigate(
                        context,
                        '/testing',
                        const TestingScreen(),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.x4),
          ],
        ),
      ),
    );
  }
}
