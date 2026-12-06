import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../notification_settings_controller.dart';
import 'notification_settings_section.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NotificationSettingsState state = ref.watch(
      notificationSettingsControllerProvider,
    );
    final NotificationSettingsController controller = ref.read(
      notificationSettingsControllerProvider.notifier,
    );

    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      appBar: AppBar(title: const Text('Notifications')),
      body: ResponsiveListView(
        children: <Widget>[
          const NotificationSettingsSection(),
          const SizedBox(height: AppSpacing.x3),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SectionHeader(
                  title: 'In-app summary preferences',
                  subtitle: 'Choose which in-app summaries you want to see.',
                  leading: Icon(
                    Icons.notifications_outlined,
                    color: AppColors.brandStart,
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: state.preferences.budgetAlerts,
                  onChanged: state.loaded && !state.saving
                      ? controller.setBudgetAlerts
                      : null,
                  title: const Text('Budget progress reminders'),
                  subtitle: const Text(
                    'Show budget status when the app refreshes your sheet.',
                  ),
                ),
                const Divider(),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: state.preferences.weeklySummary,
                  onChanged: state.loaded && !state.saving
                      ? controller.setWeeklySummary
                      : null,
                  title: const Text('Weekly summary'),
                  subtitle: const Text(
                    'Keep the weekly summary preference enabled.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          const Text(
            'Daily meal reminders rotate across 30 unique messages locally on this device without accessing financial totals.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
