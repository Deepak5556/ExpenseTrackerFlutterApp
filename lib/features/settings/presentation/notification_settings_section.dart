import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../repositories/notification_settings_repository.dart';
import '../../../repositories/reminder_message_repository.dart';
import '../notification_settings_controller.dart';

/// Controls whether [AppShell] automatically displays the first-time
/// notification permission dialog. Enabled automatically in production when
/// [notificationSharedPreferencesProvider] is initialized in `main.dart`.
final Provider<bool> autoPromptFirstTimeNotificationsProvider =
    Provider<bool>(
      (Ref ref) => ref.watch(notificationSharedPreferencesProvider) != null,
    );

Future<void> showFirstTimeNotificationPermissionDialog(
  BuildContext context,
  WidgetRef ref,
) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext dialogContext) =>
        const _FirstTimeNotificationPermissionDialog(),
  );
}

class _FirstTimeNotificationPermissionDialog extends ConsumerStatefulWidget {
  const _FirstTimeNotificationPermissionDialog();

  @override
  ConsumerState<_FirstTimeNotificationPermissionDialog> createState() =>
      _FirstTimeNotificationPermissionDialogState();
}

class _FirstTimeNotificationPermissionDialogState
    extends ConsumerState<_FirstTimeNotificationPermissionDialog> {
  bool _submitting = false;

  @override
  Widget build(BuildContext context) {
    final NotificationSettingsState state = ref.watch(
      notificationSettingsControllerProvider,
    );
    final NotificationSettingsController controller = ref.read(
      notificationSettingsControllerProvider.notifier,
    );
    final bool permanentlyDenied =
        state.permissionState == NotificationPermissionState.permanentlyDenied;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Row(
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: AppColors.brandGradient,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.notifications_active_outlined,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: AppSpacing.x3),
          const Expanded(
            child: Text(
              'Daily Expense Reminders',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            permanentlyDenied
                ? 'Notification permission is currently turned off in Android Settings. Open Settings and allow notifications for Kanakupillai to receive breakfast, lunch, and dinner reminders.'
                : 'Enable notifications so Kanakupillai can remind you to record your breakfast, lunch, and dinner expenses every day with a fresh message.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _MealChip(icon: Icons.free_breakfast_outlined, label: '8:30 AM'),
              _MealChip(icon: Icons.lunch_dining_outlined, label: '1:00 PM'),
              _MealChip(icon: Icons.dinner_dining_outlined, label: '8:30 PM'),
            ],
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _submitting
              ? null
              : () async {
                  setState(() => _submitting = true);
                  await controller.dismissFirstTimePrompt();
                  if (context.mounted) Navigator.of(context).pop();
                },
          child: const Text('Not Now'),
        ),
        if (permanentlyDenied)
          FilledButton(
            onPressed: _submitting
                ? null
                : () async {
                    await controller.openSystemNotificationSettings();
                    if (context.mounted) Navigator.of(context).pop();
                  },
            child: const Text('Open Settings'),
          )
        else
          FilledButton(
            onPressed: _submitting
                ? null
                : () async {
                    setState(() => _submitting = true);
                    final bool granted = await controller
                        .requestNotificationPermission(
                          enableMasterOnGrant: true,
                        );
                    if (!context.mounted) return;
                    if (granted ||
                        ref
                                .read(notificationSettingsControllerProvider)
                                .permissionState ==
                            NotificationPermissionState.denied) {
                      Navigator.of(context).pop();
                    } else {
                      setState(() => _submitting = false);
                    }
                  },
            child: _submitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Enable Notifications'),
          ),
      ],
    );
  }
}

class _MealChip extends StatelessWidget {
  const _MealChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.pageBackground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: AppColors.brandStart),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class NotificationSettingsSection extends ConsumerStatefulWidget {
  const NotificationSettingsSection({
    this.collapsible = false,
    this.initiallyExpanded = true,
    this.flat = false,
    this.title = 'Notification Settings',
    super.key,
  });

  final bool collapsible;
  final bool initiallyExpanded;
  final bool flat;
  final String title;

  @override
  ConsumerState<NotificationSettingsSection> createState() =>
      _NotificationSettingsSectionState();
}

class _NotificationSettingsSectionState
    extends ConsumerState<NotificationSettingsSection> {
  late bool _expanded = widget.collapsible ? widget.initiallyExpanded : true;

  void _toggleExpanded() {
    if (!widget.collapsible) return;
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final NotificationSettingsState state = ref.watch(
      notificationSettingsControllerProvider,
    );
    final NotificationSettingsController controller = ref.read(
      notificationSettingsControllerProvider.notifier,
    );
    final NotificationPreferences prefs = state.preferences;

    final int activeSlotsCount = prefs.activeSlots.length;
    final String summary = !prefs.masterEnabled
        ? 'Reminders are turned off'
        : (!state.permissionGranted
              ? 'Permission required to deliver reminders'
              : activeSlotsCount == 0
              ? 'No meal slots selected'
              : '$activeSlotsCount daily reminder${activeSlotsCount == 1 ? '' : 's'} active');

    final bool reducedMotion = MediaQuery.disableAnimationsOf(context);
    final Duration animDuration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);

    final Widget controlsBody = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: AppSpacing.x3),
        _PermissionStatusCard(
          permissionState: state.permissionState,
          onRequestPermission: () =>
              controller.requestNotificationPermission(),
          onOpenSettings: controller.openSystemNotificationSettings,
        ),
        const SizedBox(height: AppSpacing.x2),
        SwitchListTile.adaptive(
          key: const Key('notif-master-switch'),
          contentPadding: EdgeInsets.zero,
          value: prefs.masterEnabled,
          onChanged: state.saving ? null : controller.setMasterEnabled,
          title: const Text(
            'Enable Notifications',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: const Text(
            'Daily breakfast, lunch, and dinner reminders with 30 unique messages',
          ),
        ),
        const Divider(),
        _ReminderSlotTile(
          slot: ReminderSlot.morning,
          title: 'Morning Reminder',
          subtitlePrefix: 'Breakfast expense',
          icon: Icons.free_breakfast_outlined,
          enabled: prefs.morningEnabled,
          time: prefs.morningTime,
          masterEnabled: prefs.masterEnabled,
          busy: state.saving,
          switchKey: const Key('notif-morning-switch'),
          timeKey: const Key('notif-morning-time'),
          onToggle: (bool val) =>
              controller.setSlotEnabled(ReminderSlot.morning, val),
          onPickTime: (TimeOfDay picked) =>
              controller.setSlotTime(ReminderSlot.morning, picked),
        ),
        const Divider(height: 1),
        _ReminderSlotTile(
          slot: ReminderSlot.afternoon,
          title: 'Afternoon Reminder',
          subtitlePrefix: 'Lunch expense',
          icon: Icons.lunch_dining_outlined,
          enabled: prefs.afternoonEnabled,
          time: prefs.afternoonTime,
          masterEnabled: prefs.masterEnabled,
          busy: state.saving,
          switchKey: const Key('notif-afternoon-switch'),
          timeKey: const Key('notif-afternoon-time'),
          onToggle: (bool val) =>
              controller.setSlotEnabled(ReminderSlot.afternoon, val),
          onPickTime: (TimeOfDay picked) =>
              controller.setSlotTime(ReminderSlot.afternoon, picked),
        ),
        const Divider(height: 1),
        _ReminderSlotTile(
          slot: ReminderSlot.night,
          title: 'Night Reminder',
          subtitlePrefix: 'Dinner expense',
          icon: Icons.dinner_dining_outlined,
          enabled: prefs.nightEnabled,
          time: prefs.nightTime,
          masterEnabled: prefs.masterEnabled,
          busy: state.saving,
          switchKey: const Key('notif-night-switch'),
          timeKey: const Key('notif-night-time'),
          onToggle: (bool val) =>
              controller.setSlotEnabled(ReminderSlot.night, val),
          onPickTime: (TimeOfDay picked) =>
              controller.setSlotTime(ReminderSlot.night, picked),
        ),
        if (state.saving) ...<Widget>[
          const SizedBox(height: AppSpacing.x2),
          const LinearProgressIndicator(),
        ],
        if (state.error != null) ...<Widget>[
          const SizedBox(height: AppSpacing.x2),
          Text(
            state.error!,
            style: const TextStyle(color: AppColors.brandStart, fontSize: 12),
          ),
        ],
      ],
    );

    if (!widget.collapsible) {
      return SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SectionHeader(
              title: widget.title,
              subtitle: summary,
              leading: const Icon(
                Icons.notifications_active_outlined,
                color: AppColors.brandStart,
              ),
            ),
            controlsBody,
          ],
        ),
      );
    }

    final Widget collapsibleContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          button: true,
          expanded: _expanded,
          label: widget.title,
          child: InkWell(
            key: const Key('settings-notifications-toggle'),
            onTap: _toggleExpanded,
            borderRadius: widget.flat
                ? BorderRadius.zero
                : BorderRadius.circular(12),
            child: Padding(
              padding: widget.flat
                  ? const EdgeInsets.symmetric(
                      horizontal: AppSpacing.x4,
                      vertical: 14,
                    )
                  : EdgeInsets.zero,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: widget.flat ? 44 : 48),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.notifications_outlined,
                      size: 24,
                      color: widget.flat
                          ? AppColors.textSecondary
                          : AppColors.brandStart,
                    ),
                    SizedBox(
                      width: widget.flat ? AppSpacing.x4 : AppSpacing.x3,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            widget.title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: widget.flat
                                  ? FontWeight.w500
                                  : FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            summary,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0.0,
                      duration: animDuration,
                      child: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: AppColors.labels,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: animDuration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _expanded
              ? (widget.flat
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.x4,
                          0,
                          AppSpacing.x4,
                          AppSpacing.x4,
                        ),
                        child: controlsBody,
                      )
                    : controlsBody)
              : const SizedBox(width: double.infinity),
        ),
      ],
    );

    if (widget.flat) {
      return Material(color: Colors.transparent, child: collapsibleContent);
    }

    return SurfaceCard(child: collapsibleContent);
  }
}

class _PermissionStatusCard extends StatelessWidget {
  const _PermissionStatusCard({
    required this.permissionState,
    required this.onRequestPermission,
    required this.onOpenSettings,
  });

  final NotificationPermissionState permissionState;
  final VoidCallback onRequestPermission;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final (
      Color bg,
      Color fg,
      IconData icon,
      String title,
      String desc,
    ) = switch (permissionState) {
      NotificationPermissionState.granted => (
        AppColors.incomeSurface,
        AppColors.income,
        Icons.verified_outlined,
        'Permission granted',
        'Android notifications are allowed for Kanakupillai.',
      ),
      NotificationPermissionState.permanentlyDenied => (
        AppColors.orangePillSurface,
        AppColors.brandStart,
        Icons.notifications_off_outlined,
        'Permission permanently denied',
        'Enable notifications in Android Settings > Apps > Kanakupillai > Notifications.',
      ),
      NotificationPermissionState.denied => (
        AppColors.amberPillSurface,
        AppColors.amberPillText,
        Icons.notifications_paused_outlined,
        'Permission denied',
        'Allow notifications to receive your scheduled meal reminders.',
      ),
      NotificationPermissionState.unknown => (
        AppColors.pageBackground,
        AppColors.textSecondary,
        Icons.notifications_none_outlined,
        'Permission not yet enabled',
        'Tap Enable to allow daily meal reminders.',
      ),
    };

    return Container(
      padding: const EdgeInsets.all(AppSpacing.x3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: fg.withValues(alpha: 0.2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: fg, size: 20),
          const SizedBox(width: AppSpacing.x2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  desc,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (permissionState == NotificationPermissionState.permanentlyDenied)
            TextButton(
              key: const Key('notif-open-settings-btn'),
              onPressed: onOpenSettings,
              child: const Text('Settings'),
            )
          else if (permissionState != NotificationPermissionState.granted)
            TextButton(
              key: const Key('notif-grant-permission-btn'),
              onPressed: onRequestPermission,
              child: const Text('Allow'),
            ),
        ],
      ),
    );
  }
}

class _ReminderSlotTile extends StatelessWidget {
  const _ReminderSlotTile({
    required this.slot,
    required this.title,
    required this.subtitlePrefix,
    required this.icon,
    required this.enabled,
    required this.time,
    required this.masterEnabled,
    required this.busy,
    required this.switchKey,
    required this.timeKey,
    required this.onToggle,
    required this.onPickTime,
  });

  final ReminderSlot slot;
  final String title;
  final String subtitlePrefix;
  final IconData icon;
  final bool enabled;
  final TimeOfDay time;
  final bool masterEnabled;
  final bool busy;
  final Key switchKey;
  final Key timeKey;
  final ValueChanged<bool> onToggle;
  final ValueChanged<TimeOfDay> onPickTime;

  @override
  Widget build(BuildContext context) {
    final String formattedTime = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(time);
    final bool canInteract = !busy;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2),
      child: Row(
        children: <Widget>[
          Icon(
            icon,
            color: (masterEnabled && enabled)
                ? AppColors.brandStart
                : AppColors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: masterEnabled
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$subtitlePrefix • $formattedTime',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          OutlinedButton(
            key: timeKey,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 34),
            ),
            onPressed: canInteract
                ? () async {
                    final TimeOfDay? picked = await showTimePicker(
                      context: context,
                      initialTime: time,
                    );
                    if (picked != null) {
                      onPickTime(picked);
                    }
                  }
                : null,
            child: Text(formattedTime, style: const TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: AppSpacing.x2),
          Switch.adaptive(
            key: switchKey,
            value: enabled,
            onChanged: canInteract ? onToggle : null,
          ),
        ],
      ),
    );
  }
}
