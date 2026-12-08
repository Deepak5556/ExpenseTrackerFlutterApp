import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/spreadsheet_url_parser.dart';
import '../../../core/widgets/budget_goal_card.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../authentication/auth_controller.dart';
import '../../authentication/auth_state.dart';
import '../../data/expense_data_provider.dart';
import 'notification_settings_section.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final AuthState auth = ref.watch(authControllerProvider);
    final String? photoUrl = auth.account?.photoUrl;
    final String displayName = data.displayName.isNotEmpty
        ? data.displayName
        : (auth.account?.displayName ?? 'Google Account');
    final String email = (data.accountEmail ?? auth.account?.email ?? '').trim();
    final String defaultMonthLabel = data.setupMonth.isNotEmpty
        ? data.setupMonth
        : DateFormat('yyyy-MM').format(DateTime.now());
    final String lastSyncLabel = data.lastSyncTime != null
        ? DateFormat('d MMM, hh:mm a').format(data.lastSyncTime!.toLocal())
        : 'Not synced yet';
    final String ownerLabel = (data.spreadsheetOwner ?? '').isNotEmpty
        ? data.spreadsheetOwner!
        : (email.isNotEmpty ? email : 'Unknown');

    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      appBar: AppBar(title: const Text('Settings')),
      body: ResponsivePage(
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _SectionCard(
              title: 'Profile',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 24,
                  backgroundColor: AppColors.orangePillSurface,
                  backgroundImage: photoUrl != null && photoUrl.isNotEmpty
                      ? NetworkImage(photoUrl)
                      : null,
                  child: (photoUrl == null || photoUrl.isEmpty)
                      ? Text(
                          displayName.isNotEmpty
                              ? displayName[0].toUpperCase()
                              : 'G',
                          style: const TextStyle(
                            color: AppColors.brandStart,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        )
                      : null,
                ),
                title: Text(
                  displayName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  email.isNotEmpty ? email : 'Sign in with Google to view email',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push('/profile'),
              ),
            ),
            _SectionCard(
              title: 'Finance',
              child: Column(
                children: <Widget>[
                  _SettingRowTile(
                    icon: Icons.payments_outlined,
                    title: 'Monthly salary',
                    subtitle: formatMoney(
                      data.salaryMinor,
                      currency: data.currency,
                    ),
                    onTap: () => context.push('/salary'),
                  ),
                  const Divider(height: 1),
                  _SettingRowTile(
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
                  _SettingRowTile(
                    icon: Icons.currency_exchange_rounded,
                    title: 'Currency',
                    subtitle: data.currency,
                    onTap: () => context.push('/salary'),
                  ),
                  const Divider(height: 1),
                  _SettingRowTile(
                    icon: Icons.calendar_month_outlined,
                    title: 'Default month',
                    subtitle: defaultMonthLabel,
                    onTap: () => context.push('/salary'),
                  ),
                  const Divider(height: 1),
                  _SettingRowTile(
                    icon: Icons.category_outlined,
                    title: 'Categories',
                    subtitle: '${data.categories.length} configured',
                    onTap: () => context.push('/categories'),
                  ),
                  const Divider(height: 1),
                  _SettingRowTile(
                    icon: Icons.savings_outlined,
                    title: 'Category budgets',
                    subtitle: 'Manage per-category monthly limits',
                    onTap: () => context.push('/budgets'),
                  ),
                ],
              ),
            ),
            _SectionCard(
              title: 'Google Sheets',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _KeyValueRow(
                    label: 'Spreadsheet',
                    value: data.isConnected
                        ? (data.spreadsheetName ?? 'Expense_Tracker_Data')
                        : 'Not connected',
                  ),
                  _KeyValueRow(
                    label: 'Workbook ID',
                    value: SpreadsheetUrlParser.maskId(data.spreadsheetId),
                  ),
                  _KeyValueRow(label: 'Owner', value: ownerLabel),
                  _KeyValueRow(label: 'Last synced', value: lastSyncLabel),
                  _KeyValueRow(
                    label: 'Schema version',
                    value: 'v${data.schemaVersion}',
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  Wrap(
                    spacing: AppSpacing.x2,
                    runSpacing: AppSpacing.x2,
                    children: <Widget>[
                      if (data.isConnected)
                        OutlinedButton.icon(
                          key: const Key('settings-open-sheet-btn'),
                          onPressed: () => _openInSheets(data.spreadsheetId!),
                          icon: const Icon(Icons.open_in_new_rounded, size: 18),
                          label: const Text('Open in Google Sheets'),
                        ),
                      OutlinedButton.icon(
                        key: const Key('settings-reconnect-btn'),
                        onPressed: () =>
                            context.push('/reconnect?reason=revoked'),
                        icon: const Icon(Icons.sync_problem_outlined, size: 18),
                        label: const Text('Reconnect'),
                      ),
                      FilledButton.tonalIcon(
                        key: const Key('settings-connect-existing-btn'),
                        onPressed: () => context.push('/connect-spreadsheet'),
                        icon: const Icon(Icons.link_rounded, size: 18),
                        label: const Text('Connect existing'),
                      ),
                      TextButton.icon(
                        onPressed: () => context.push('/select-spreadsheet'),
                        icon: const Icon(Icons.folder_shared_outlined, size: 18),
                        label: const Text('Change / Create workbook'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            _SectionCard(
              title: 'Notifications',
              child: Column(
                children: <Widget>[
                  _SettingRowTile(
                    icon: Icons.notifications_outlined,
                    title: 'Notification preferences',
                    subtitle: 'Manage daily meal reminders & schedule',
                    onTap: () => context.push('/notifications'),
                  ),
                  const SizedBox(height: AppSpacing.x2),
                  const NotificationSettingsSection(),
                ],
              ),
            ),
            _SectionCard(
              title: 'Privacy',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Financial data lives strictly in your Google Sheet. Device SharedPreferences holds only session timestamps (10-day inactivity timeout), reminder preferences, and a local read cache for fast startup. No app server or OAuth tokens are stored.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x2),
                  _SettingRowTile(
                    icon: Icons.privacy_tip_outlined,
                    title: 'Privacy Policy & data storage details',
                    subtitle: 'View full policy & Phase 12 ads disclosure',
                    onTap: () => context.push('/privacy'),
                  ),
                ],
              ),
            ),
            _SectionCard(
              title: 'Account',
              child: Column(
                children: <Widget>[
                  _SettingRowTile(
                    key: const Key('settings-logout-btn'),
                    icon: Icons.logout_rounded,
                    title: 'Log out',
                    subtitle: 'Ends this session on the device',
                    onTap: () => _confirmLogout(context, ref),
                  ),
                  const Divider(height: 1),
                  _SettingRowTile(
                    key: const Key('settings-disconnect-btn'),
                    icon: Icons.link_off_rounded,
                    title: 'Disconnect Google account',
                    subtitle:
                        'Revokes this app’s Google Drive authorization without altering your Sheet',
                    onTap: () => _confirmDisconnect(context, ref),
                  ),
                ],
              ),
            ),
            _SectionCard(
              title: 'Danger zone',
              borderColor: AppColors.brandStart.withValues(alpha: 0.35),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Delete app-created spreadsheet',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: AppColors.brandStart,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    !data.isConnected
                        ? 'Connect an app-created spreadsheet first to manage deletion.'
                        : data.isAppCreatedSpreadsheet
                        ? 'Removes the workbook created by this app (Trash or Permanent Delete after typing DELETE).'
                        : 'Disabled for user-owned or external spreadsheets. This app never deletes files it did not create.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  OutlinedButton.icon(
                    key: const Key('settings-delete-spreadsheet-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.brandStart,
                      side: BorderSide(
                        color: data.isConnected && data.isAppCreatedSpreadsheet
                            ? AppColors.brandStart
                            : AppColors.border,
                      ),
                    ),
                    onPressed: data.isConnected && data.isAppCreatedSpreadsheet
                        ? () => _showDeleteSpreadsheetDialog(context, ref, data)
                        : null,
                    icon: const Icon(Icons.delete_forever_outlined),
                    label: const Text('Delete spreadsheet'),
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

  Future<void> _openInSheets(String spreadsheetId) async {
    final Uri uri = Uri.parse(
      'https://docs.google.com/spreadsheets/d/$spreadsheetId/edit',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final bool confirmed = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Log out?',
      message:
          'You will return to the Google sign-in screen. Your spreadsheet in Google Drive stays intact.',
      confirmLabel: 'Log out',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(authControllerProvider.notifier).signOut();
    if (context.mounted) context.go('/login');
  }

  Future<void> _confirmDisconnect(BuildContext context, WidgetRef ref) async {
    final bool confirmed = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Disconnect Google account?',
      message:
          'This clears local cached data and revokes Google authorization on this device. Your Google Sheet itself will not be deleted.',
      confirmLabel: 'Disconnect',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(authControllerProvider.notifier).disconnect();
    if (context.mounted) context.go('/login');
  }

  Future<void> _showDeleteSpreadsheetDialog(
    BuildContext context,
    WidgetRef ref,
    ExpenseDataState data,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => _DeleteSpreadsheetDialog(
        spreadsheetName: data.spreadsheetName ?? 'Expense_Tracker_Data',
        onDelete: ({required bool permanent}) async {
          await ref
              .read(expenseDataProvider.notifier)
              .deleteAppCreatedSpreadsheet(permanent: permanent);
        },
      ),
    );
    if (context.mounted && !ref.read(expenseDataProvider).isConnected) {
      AppFeedback.showSuccess(
        context,
        'Spreadsheet removed. Select or create another workbook.',
      );
      context.go('/select-spreadsheet');
    }
  }
}

class _DeleteSpreadsheetDialog extends StatefulWidget {
  const _DeleteSpreadsheetDialog({
    required this.spreadsheetName,
    required this.onDelete,
  });

  final String spreadsheetName;
  final Future<void> Function({required bool permanent}) onDelete;

  @override
  State<_DeleteSpreadsheetDialog> createState() =>
      _DeleteSpreadsheetDialogState();
}

class _DeleteSpreadsheetDialogState extends State<_DeleteSpreadsheetDialog> {
  final TextEditingController _confirmController = TextEditingController();
  bool _permanent = false;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _confirmController.dispose();
    super.dispose();
  }

  bool get _canConfirm =>
      !_submitting && _confirmController.text.trim() == 'DELETE';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('delete-spreadsheet-dialog'),
      title: const Text('Delete app-created spreadsheet?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Workbook: “${widget.spreadsheetName}”',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            const Text('Choose how to remove this spreadsheet from Google Drive:'),
            const SizedBox(height: 8),
            RadioGroup<bool>(
              groupValue: _permanent,
              onChanged: (bool? v) {
                if (!_submitting && v != null) {
                  setState(() => _permanent = v);
                }
              },
              child: const Column(
                children: <Widget>[
                  RadioListTile<bool>(
                    key: Key('delete-mode-trash'),
                    contentPadding: EdgeInsets.zero,
                    value: false,
                    title: Text('Move to Google Drive Trash (Recommended)'),
                    subtitle: Text(
                      'Recoverable from Google Drive Trash for 30 days.',
                    ),
                  ),
                  RadioListTile<bool>(
                    key: Key('delete-mode-permanent'),
                    contentPadding: EdgeInsets.zero,
                    value: true,
                    title: Text('Delete permanently'),
                    subtitle: Text(
                      'Immediately erased from Google Drive. Cannot be undone.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('delete-spreadsheet-confirm-input'),
              controller: _confirmController,
              decoration: const InputDecoration(
                labelText: 'Type DELETE to confirm',
                hintText: 'DELETE',
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.brandStart, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('delete-spreadsheet-confirm-btn'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.brandStart),
          onPressed: _canConfirm ? _submit : null,
          child: _submitting
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(_permanent ? 'Delete Permanently' : 'Move to Trash'),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onDelete(permanent: _permanent);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = error
              .toString()
              .replaceFirst('Bad state: ', '')
              .replaceFirst('Exception: ', '');
        });
      }
    }
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.child,
    this.borderColor,
  });

  final String title;
  final Widget child;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.x4),
      child: SurfaceCard(
        child: Container(
          decoration: borderColor == null
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor!),
                ),
          padding: borderColor == null ? EdgeInsets.zero : const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AppColors.labels,
                  letterSpacing: 0.4,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.x2),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingRowTile extends StatelessWidget {
  const _SettingRowTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: AppColors.brandStart),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
