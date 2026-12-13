import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/window_size_class.dart';
import '../../../core/widgets/budget_goal_card.dart';
import '../../authentication/auth_controller.dart';
import '../../authentication/auth_state.dart';
import '../../data/expense_data_provider.dart';
import 'navigation_settings_screen.dart';
import 'notification_settings_section.dart';
import 'profile_screen.dart';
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

  void _openAccountSettings(BuildContext context) {
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/account-settings');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const NavigationSettingsScreen(),
      ),
    );
  }

  void _openProfile(BuildContext context) {
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/profile');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final AuthState auth = ref.watch(authControllerProvider);
    final String? photoUrl = auth.account?.photoUrl;
    final String displayName = data.displayName.isNotEmpty
        ? data.displayName
        : (auth.account?.displayName?.trim().isNotEmpty == true
              ? auth.account!.displayName!.trim()
              : 'Kanakupillai User');
    final String email = (data.accountEmail ?? auth.account?.email ?? '').trim();
    final bool isCompact = context.windowSizeClass.isCompact;

    return Scaffold(
      backgroundColor: isCompact ? AppColors.card : AppColors.pageBackground,
      appBar: AppBar(
        title: const Text('Settings'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.divider),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: isCompact
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(
                  horizontal: AppSpacing.x6,
                  vertical: AppSpacing.x4,
                ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSpacing.contentMaxWidth,
              ),
              child: Material(
                color: AppColors.card,
                borderRadius: isCompact
                    ? BorderRadius.zero
                    : BorderRadius.circular(AppRadius.card),
                clipBehavior: isCompact ? Clip.none : Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _WhatsAppProfileHeader(
                      key: const Key('settings-profile-header'),
                      displayName: displayName,
                      subtitle: email.isNotEmpty
                          ? email
                          : (data.isConnected
                                ? (data.spreadsheetName ?? 'Workbook connected')
                                : 'Tap to view account details'),
                      photoUrl: photoUrl,
                      onTap: () => _openProfile(context),
                    ),
                    const Divider(height: 1, color: AppColors.divider),
                    _WhatsAppSettingsRow(
                      key: const Key('settings-navigation-tile'),
                      icon: Icons.key_outlined,
                      title: 'Account Settings',
                      subtitle:
                          'Profile, categories, Google Sheets, privacy & account',
                      onTap: () => _openAccountSettings(context),
                    ),
                    _WhatsAppSettingsRow(
                      key: const Key('settings-monthly-salary-tile'),
                      icon: Icons.payments_outlined,
                      title: 'Monthly salary',
                      subtitle: formatMoney(
                        data.salaryMinor,
                        currency: data.currency,
                      ),
                      onTap: () => _openSalary(context),
                    ),
                    _WhatsAppSettingsRow(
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
                    const NotificationSettingsSection(
                      key: Key('settings-notifications-card'),
                      collapsible: true,
                      initiallyExpanded: false,
                      flat: true,
                      title: 'Notification Preferences',
                    ),
                    const Divider(height: 1, color: AppColors.divider),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.x6,
                        horizontal: AppSpacing.x4,
                      ),
                      child: Column(
                        children: <Widget>[
                          Text(
                            'from',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppColors.labels,
                                  fontSize: 12,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(
                                Icons.account_balance_wallet_outlined,
                                size: 15,
                                color: AppColors.brandStart,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Kanakupillai',
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(
                                      color: AppColors.brandStart,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.2,
                                    ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WhatsAppProfileHeader extends StatelessWidget {
  const _WhatsAppProfileHeader({
    super.key,
    required this.displayName,
    required this.subtitle,
    required this.onTap,
    this.photoUrl,
  });

  final String displayName;
  final String subtitle;
  final String? photoUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool hasPhoto = photoUrl != null && photoUrl!.isNotEmpty;
    final String initial = displayName.trim().isNotEmpty
        ? displayName.trim().characters.first.toUpperCase()
        : 'K';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.x4,
          vertical: AppSpacing.x4,
        ),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 28,
              backgroundColor: AppColors.orangePillSurface,
              backgroundImage: hasPhoto ? NetworkImage(photoUrl!) : null,
              onBackgroundImageError: hasPhoto ? (_, _) {} : null,
              child: hasPhoto
                  ? null
                  : Text(
                      initial,
                      style: const TextStyle(
                        color: AppColors.brandStart,
                        fontWeight: FontWeight.w700,
                        fontSize: 21,
                      ),
                    ),
            ),
            const SizedBox(width: AppSpacing.x4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 13.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.x2),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.labels,
            ),
          ],
        ),
      ),
    );
  }
}

class _WhatsAppSettingsRow extends StatelessWidget {
  const _WhatsAppSettingsRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.x4,
            vertical: 14,
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 24, color: AppColors.textSecondary),
              const SizedBox(width: AppSpacing.x4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 13.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.x2),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.labels,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
