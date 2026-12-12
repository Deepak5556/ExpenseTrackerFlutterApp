import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/widgets/budget_goal_card.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../data/expense_data_provider.dart';
import 'navigation_settings_screen.dart';
import 'notification_settings_section.dart';
import 'salary_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  void _openSalary(BuildContext context) {
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/salary');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SalaryScreen()),
    );
  }

  void _openNavigationSettings(BuildContext context) {
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/navigation-settings');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const NavigationSettingsScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);

    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      appBar: AppBar(title: const Text('Settings')),
      body: ResponsivePage(
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SurfaceCard(
              margin: const EdgeInsets.only(bottom: AppSpacing.x3),
              child: SettingsNavigationTile(
                key: const Key('settings-monthly-salary-tile'),
                icon: Icons.payments_outlined,
                title: 'Monthly salary',
                subtitle: formatMoney(
                  data.salaryMinor,
                  currency: data.currency,
                ),
                onTap: () => _openSalary(context),
              ),
            ),
            SurfaceCard(
              margin: const EdgeInsets.only(bottom: AppSpacing.x3),
              child: SettingsNavigationTile(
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
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.x3),
              child: NotificationSettingsSection(
                key: Key('settings-notifications-card'),
                collapsible: true,
                initiallyExpanded: false,
                title: 'Notification Preferences',
              ),
            ),
            SurfaceCard(
              margin: const EdgeInsets.only(bottom: AppSpacing.x4),
              child: SettingsNavigationTile(
                key: const Key('settings-navigation-tile'),
                icon: Icons.explore_outlined,
                title: 'Navigation Settings',
                subtitle:
                    'Profile, categories, Google Sheets, privacy & account',
                onTap: () => _openNavigationSettings(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
