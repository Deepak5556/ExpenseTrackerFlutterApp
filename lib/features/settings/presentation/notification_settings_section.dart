import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/sound_effects.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../repositories/notification_settings_repository.dart';
import '../../../repositories/reminder_message_repository.dart';
import '../notification_settings_controller.dart';

/// Controls whether [AppShell] automatically displays the first-time
/// notification permission dialog. Enabled automatically in production when
/// [notificationSharedPreferencesProvider] is initialized in `main.dart`.
final Provider<bool> autoPromptFirstTimeNotificationsProvider = Provider<bool>(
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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      title: Row(
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: context.appColors.brandGradient,
              borderRadius: BorderRadius.circular(AppRadius.tile),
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
              color: context.appColors.textSecondary,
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
    final AppThemeColors colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.pageBackground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: colors.brandStart),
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
    this.title = 'Notification Settings',
    super.key,
  });

  final bool collapsible;
  final bool initiallyExpanded;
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
          onRequestPermission: () => controller.requestNotificationPermission(),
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
        const Divider(),
        const SizedBox(height: AppSpacing.x1),
        Row(
          children: <Widget>[
            Icon(
              Icons.music_note_rounded,
              size: 18,
              color: context.appColors.brandStart,
            ),
            const SizedBox(width: AppSpacing.x2),
            Text(
              'Notification Sound',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.x1),
        Text(
          'Select your built-in notification tone or preview each sound.',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.appColors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.x2),
        for (final AppNotificationSound sound
            in AppNotificationSound.values) ...<Widget>[
          InkWell(
            key: Key('notif-sound-option-${sound.id}'),
            borderRadius: BorderRadius.circular(AppRadius.tile),
            onTap: state.saving
                ? null
                : () => controller.setNotificationSound(sound),
            child: Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.x1),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.x3,
                vertical: AppSpacing.x2,
              ),
              decoration: BoxDecoration(
                color: prefs.selectedSound == sound
                    ? context.appColors.orangePillSurface
                    : context.appColors.mutedSurface,
                borderRadius: BorderRadius.circular(AppRadius.tile),
                border: Border.all(
                  color: prefs.selectedSound == sound
                      ? context.appColors.brandStart
                      : context.appColors.border,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    prefs.selectedSound == sound
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 20,
                    color: prefs.selectedSound == sound
                        ? context.appColors.brandStart
                        : context.appColors.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.x2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                sound.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (sound.isDefault) ...<Widget>[
                              const SizedBox(width: AppSpacing.x2),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: context.appColors.incomeSurface,
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.pill,
                                  ),
                                ),
                                child: Text(
                                  'Default',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: context.appColors.income,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          sound.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: context.appColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: Key('notif-sound-preview-${sound.id}'),
                    tooltip: 'Play ${sound.displayName} preview',
                    onPressed: () => SoundEffects.playNotificationSoundPreview(
                      sound.assetPath,
                    ),
                    icon: Icon(
                      Icons.play_circle_outline_rounded,
                      color: context.appColors.brandStart,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.x2),
        ExpansionTile(
          key: const Key('notif-type-sounds-expansion'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: AppSpacing.x2),
          title: const Text(
            'Per-type notification sounds',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            'Optional custom tone per alert category',
            style: TextStyle(
              fontSize: 12,
              color: context.appColors.textSecondary,
            ),
          ),
          children: <Widget>[
            for (final NotificationAudioType audioType
                in NotificationAudioType.values)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.x2),
                child: DropdownButtonFormField<AppNotificationSound>(
                  key: Key('notif-type-sound-${audioType.name}'),
                  initialValue: prefs.soundForType(audioType),
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: audioType.label,
                    isDense: true,
                  ),
                  items: <DropdownMenuItem<AppNotificationSound>>[
                    for (final AppNotificationSound s
                        in AppNotificationSound.values)
                      DropdownMenuItem<AppNotificationSound>(
                        value: s,
                        child: Text(s.displayName),
                      ),
                  ],
                  onChanged: state.saving
                      ? null
                      : (AppNotificationSound? chosen) {
                          if (chosen != null) {
                            controller.setSoundForType(audioType, chosen);
                          }
                        },
                ),
              ),
          ],
        ),
        if (state.saving) ...<Widget>[
          const SizedBox(height: AppSpacing.x2),
          const LinearProgressIndicator(),
        ],
        if (state.error != null) ...<Widget>[
          const SizedBox(height: AppSpacing.x2),
          Text(
            state.error!,
            style: TextStyle(color: context.appColors.brandStart, fontSize: 12),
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
              leading: Icon(
                Icons.notifications_active_outlined,
                color: context.appColors.brandStart,
              ),
            ),
            controlsBody,
          ],
        ),
      );
    }

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(
            button: true,
            expanded: _expanded,
            label: widget.title,
            child: InkWell(
              key: const Key('settings-notifications-toggle'),
              onTap: _toggleExpanded,
              borderRadius: BorderRadius.circular(AppRadius.tile),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.notifications_outlined,
                      color: context.appColors.brandStart,
                    ),
                    const SizedBox(width: AppSpacing.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            widget.title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            summary,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: context.appColors.textSecondary,
                                ),
                          ),
                        ],
                      ),
                    ),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0.0,
                      duration: animDuration,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: context.appColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: animDuration,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? controlsBody
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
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
    final AppThemeColors colors = context.appColors;
    final (
      Color bg,
      Color fg,
      IconData icon,
      String title,
      String desc,
    ) = switch (permissionState) {
      NotificationPermissionState.granted => (
        colors.incomeSurface,
        colors.income,
        Icons.verified_outlined,
        'Permission granted',
        'Android notifications are allowed for Kanakupillai.',
      ),
      NotificationPermissionState.permanentlyDenied => (
        colors.orangePillSurface,
        colors.brandStart,
        Icons.notifications_off_outlined,
        'Permission permanently denied',
        'Enable notifications in Android Settings > Apps > Kanakupillai > Notifications.',
      ),
      NotificationPermissionState.denied => (
        colors.amberPillSurface,
        colors.amberPillText,
        Icons.notifications_paused_outlined,
        'Permission denied',
        'Allow notifications to receive your scheduled meal reminders.',
      ),
      NotificationPermissionState.unknown => (
        colors.pageBackground,
        colors.textSecondary,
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
                  style: TextStyle(fontSize: 12, color: colors.textSecondary),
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
    final String formattedTime = MaterialLocalizations.of(context)
        .formatTimeOfDay(time);
    final bool canInteract = !busy;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2),
      child: Row(
        children: <Widget>[
          Icon(
            icon,
            color: (masterEnabled && enabled)
                ? context.appColors.brandStart
                : context.appColors.textSecondary,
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
                        ? context.appColors.textPrimary
                        : context.appColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$subtitlePrefix • $formattedTime',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.appColors.textSecondary,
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
