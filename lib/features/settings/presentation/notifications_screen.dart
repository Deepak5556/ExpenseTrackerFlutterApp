import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../notifications/notification_center_controller.dart';
import '../notification_settings_controller.dart';
import 'notification_settings_section.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  AppNotificationCategory? _selectedFilter;

  Future<void> _confirmClearHistory() async {
    final bool confirmed = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Clear notification history?',
      message: 'This removes all notification history items stored on this device. Your scheduled reminders remain untouched.',
      confirmLabel: 'Confirm',
      cancelLabel: 'Cancel',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(notificationCenterProvider.notifier).clearHistory();
    if (mounted) {
      AppFeedback.showSuccess(context, 'Notification history cleared');
    }
  }

  @override
  Widget build(BuildContext context) {
    final NotificationSettingsState settingsState = ref.watch(
      notificationSettingsControllerProvider,
    );
    final NotificationSettingsController settingsController = ref.read(
      notificationSettingsControllerProvider.notifier,
    );
    final NotificationCenterState centerState = ref.watch(
      notificationCenterProvider,
    );
    final NotificationCenterController centerController = ref.read(
      notificationCenterProvider.notifier,
    );

    final List<AppNotificationItem> filtered = _selectedFilter == null
        ? centerState.items
        : centerState.items
              .where(
                (AppNotificationItem item) => item.category == _selectedFilter,
              )
              .toList(growable: false);

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Flexible(
              child: Text(
                'Notifications',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (centerState.unreadCount > 0) ...<Widget>[
              const SizedBox(width: AppSpacing.x2),
              Container(
                key: const Key('notif-unread-badge'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: context.appColors.orangePillSurface,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  '${centerState.unreadCount} new',
                  style: TextStyle(
                    color: context.appColors.orangePillText,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: <Widget>[
          if (centerState.unreadCount > 0)
            TextButton(
              key: const Key('notif-mark-all-read-btn'),
              onPressed: centerController.markAllAsRead,
              child: const Text('Mark all as read'),
            ),
        ],
      ),
      body: ResponsiveListView(
        children: <Widget>[
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: SectionHeader(
                        title: 'Notification center',
                        subtitle: 'Reminders, sync status, and important Kanakupillai updates.',
                        leading: Icon(
                          Icons.notifications_active_outlined,
                          color: context.appColors.brandStart,
                        ),
                      ),
                    ),
                    if (centerState.items.isNotEmpty)
                      TextButton.icon(
                        key: const Key('notif-clear-history-btn'),
                        onPressed: _confirmClearHistory,
                        icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                        label: const Text('Clear'),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x3),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      ChoiceChip(
                        label: const Text('All'),
                        selected: _selectedFilter == null,
                        onSelected: (_) =>
                            setState(() => _selectedFilter = null),
                      ),
                      const SizedBox(width: AppSpacing.x2),
                      for (final AppNotificationCategory category
                          in AppNotificationCategory.values) ...<Widget>[
                        ChoiceChip(
                          label: Text(category.label),
                          selected: _selectedFilter == category,
                          onSelected: (_) => setState(
                            () => _selectedFilter = _selectedFilter == category
                                ? null
                                : category,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.x2),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.x3),
                if (filtered.isEmpty)
                  const EmptyState(
                    icon: Icons.mark_email_read_outlined,
                    title: "You're all caught up!",
                    message: 'No notifications here yet. Daily reminders, sync updates, and app activity will appear in this feed.',
                  )
                else
                  ..._buildGroupedFeed(
                    context,
                    items: filtered,
                    onTapItem: (AppNotificationItem item) =>
                        centerController.toggleRead(item.id),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SectionHeader(
                  title: 'In-app alerts',
                  subtitle: 'Control dashboard and budget notifications.',
                  leading: Icon(
                    Icons.notifications_outlined,
                    color: AppColors.brandStart,
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: settingsState.preferences.budgetAlerts,
                  onChanged: settingsState.loaded && !settingsState.saving
                      ? settingsController.setBudgetAlerts
                      : null,
                  title: const Text('Budget progress reminders'),
                  subtitle: const Text(
                    'Show budget status highlights when the app refreshes your sheet.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          const NotificationSettingsSection(
            collapsible: true,
            initiallyExpanded: false,
          ),
          const SizedBox(height: AppSpacing.x3),
          const Text(
            'Daily reminders rotate across 30 unique messages locally on this device without accessing financial amounts.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildGroupedFeed(
    BuildContext context, {
    required List<AppNotificationItem> items,
    required ValueChanged<AppNotificationItem> onTapItem,
  }) {
    final List<Widget> widgets = <Widget>[];
    final List<AppNotificationCategory> order = _selectedFilter != null
        ? <AppNotificationCategory>[_selectedFilter!]
        : AppNotificationCategory.values;

    for (final AppNotificationCategory category in order) {
      final List<AppNotificationItem> group = items
          .where((AppNotificationItem e) => e.category == category)
          .toList(growable: false);
      if (group.isEmpty) continue;

      if (widgets.isNotEmpty) {
        widgets.add(const SizedBox(height: AppSpacing.x3));
      }
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.x2),
          child: Row(
            children: <Widget>[
              Icon(
                category.icon,
                size: 16,
                color: context.appColors.brandStart,
              ),
              const SizedBox(width: AppSpacing.x2),
              Expanded(
                child: Text(
                  category.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: context.appColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      for (int i = 0; i < group.length; i++) {
        if (i > 0) widgets.add(const Divider(height: 1));
        final AppNotificationItem item = group[i];
        widgets.add(
          InkWell(
            onTap: () => onTapItem(item),
            borderRadius: BorderRadius.circular(AppRadius.tile),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.x2,
                horizontal: AppSpacing.x1,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: item.isRead
                          ? context.appColors.mutedSurface
                          : context.appColors.orangePillSurface,
                      borderRadius: BorderRadius.circular(AppRadius.tile - 4),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      category.icon,
                      size: 18,
                      color: item.isRead
                          ? context.appColors.textSecondary
                          : context.appColors.brandStart,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.x3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      fontWeight: item.isRead
                                          ? FontWeight.w500
                                          : FontWeight.w700,
                                    ),
                              ),
                            ),
                            if (!item.isRead) ...<Widget>[
                              const SizedBox(width: 6),
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: context.appColors.brandStart,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.body,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: context.appColors.textSecondary,
                              ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${formatDate(item.createdAt)} · ${formatTime24h(item.createdAt)}',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: context.appColors.labels),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }
    return widgets;
  }
}
