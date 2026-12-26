import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/spreadsheet_url_parser.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../authentication/auth_controller.dart';
import '../../authentication/auth_state.dart';
import '../../data/expense_data_provider.dart';

/// Dedicated screen holding all navigation links and external account,
/// category, Google Sheets, privacy, and spreadsheet management settings.
class NavigationSettingsScreen extends ConsumerWidget {
  const NavigationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final AuthState auth = ref.watch(authControllerProvider);
    final String? photoUrl = auth.account?.photoUrl;
    final String displayName = data.displayName.isNotEmpty
        ? data.displayName
        : (auth.account?.displayName ?? 'Google Account');
    final String email = (data.accountEmail ?? auth.account?.email ?? '')
        .trim();
    final String lastSyncLabel = data.lastSyncTime != null
        ? DateFormat('d MMM, hh:mm a').format(data.lastSyncTime!.toLocal())
        : 'Not synced yet';
    final String ownerLabel = (data.spreadsheetOwner ?? '').isNotEmpty
        ? data.spreadsheetOwner!
        : (email.isNotEmpty ? email : 'Unknown');

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(title: const Text('Account Settings')),
      body: ResponsivePage(
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SettingsSectionCard(
              title: 'Profile',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 24,
                  backgroundColor: context.appColors.orangePillSurface,
                  backgroundImage: photoUrl != null && photoUrl.isNotEmpty
                      ? NetworkImage(photoUrl)
                      : null,
                  child: (photoUrl == null || photoUrl.isEmpty)
                      ? Text(
                          displayName.isNotEmpty
                              ? displayName[0].toUpperCase()
                              : 'G',
                          style: TextStyle(
                            color: context.appColors.brandStart,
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
                  email.isNotEmpty
                      ? email
                      : 'Sign in with Google to view email',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _pushRoute(context, '/profile'),
              ),
            ),
            SettingsSectionCard(
              title: 'Categories & Budgets',
              child: Column(
                children: <Widget>[
                  SettingsNavigationTile(
                    icon: Icons.category_outlined,
                    title: 'Categories',
                    subtitle: '${data.categories.length} configured',
                    onTap: () => _pushRoute(context, '/categories'),
                  ),
                  const Divider(height: 1),
                  SettingsNavigationTile(
                    icon: Icons.savings_outlined,
                    title: 'Category budgets',
                    subtitle: 'Manage per-category monthly limits',
                    onTap: () => _pushRoute(context, '/budgets'),
                  ),
                ],
              ),
            ),
            SettingsSectionCard(
              title: 'People & Shared Expenses',
              child: Column(
                children: <Widget>[
                  SettingsNavigationTile(
                    icon: AppIcons.split,
                    title: 'Splits & Settlements',
                    subtitle: 'Track shared expenses, balances & payments',
                    onTap: () => _pushRoute(context, '/splits'),
                  ),
                  const Divider(height: 1),
                  SettingsNavigationTile(
                    icon: AppIcons.people,
                    title: 'People management',
                    subtitle:
                        '${data.activePeople.length} active contacts saved',
                    onTap: () => _pushRoute(context, '/people'),
                  ),
                ],
              ),
            ),
            SettingsSectionCard(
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
                            _pushRoute(context, '/reconnect?reason=revoked'),
                        icon: const Icon(Icons.sync_problem_outlined, size: 18),
                        label: const Text('Reconnect'),
                      ),
                      FilledButton.tonalIcon(
                        key: const Key('settings-connect-existing-btn'),
                        onPressed: () =>
                            _pushRoute(context, '/connect-spreadsheet'),
                        icon: const Icon(Icons.link_rounded, size: 18),
                        label: const Text('Connect existing'),
                      ),
                      TextButton.icon(
                        onPressed: () =>
                            _pushRoute(context, '/select-spreadsheet'),
                        icon: const Icon(
                          Icons.folder_shared_outlined,
                          size: 18,
                        ),
                        label: const Text('Change / Create workbook'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SettingsSectionCard(
              title: 'Privacy',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Financial data lives strictly in your Google Sheet. Device SharedPreferences holds only session timestamps (10-day inactivity timeout), reminder preferences, and a local read cache for fast startup. No app server or OAuth tokens are stored.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.appColors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x2),
                  SettingsNavigationTile(
                    icon: Icons.privacy_tip_outlined,
                    title: 'Privacy Policy & data storage details',
                    subtitle: 'View full policy & Phase 12 ads disclosure',
                    onTap: () => _pushRoute(context, '/privacy'),
                  ),
                ],
              ),
            ),
            SettingsSectionCard(
              title: 'Account',
              child: Column(
                children: <Widget>[
                  SettingsNavigationTile(
                    key: const Key('settings-logout-btn'),
                    icon: Icons.logout_rounded,
                    title: 'Log out',
                    subtitle: 'Ends this session on the device',
                    onTap: () => _confirmLogout(context, ref),
                  ),
                  const Divider(height: 1),
                  SettingsNavigationTile(
                    key: const Key('settings-disconnect-btn'),
                    icon: Icons.link_off_rounded,
                    title: 'Disconnect Google account',
                    subtitle: 'Revokes this app’s Google Drive authorization without altering your Sheet',
                    onTap: () => _confirmDisconnect(context, ref),
                  ),
                ],
              ),
            ),
            SettingsSectionCard(
              title: 'Danger zone',
              borderColor: context.appColors.brandStart.withValues(alpha: 0.35),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Delete app-created spreadsheet',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: context.appColors.brandStart,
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
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: context.appColors.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  OutlinedButton.icon(
                    key: const Key('settings-delete-spreadsheet-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.appColors.brandStart,
                      side: BorderSide(
                        color: data.isConnected && data.isAppCreatedSpreadsheet
                            ? context.appColors.brandStart
                            : context.appColors.border,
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

  void _pushRoute(BuildContext context, String location) {
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(location);
    }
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
      message: 'You will return to the Google sign-in screen. Your spreadsheet in Google Drive stays intact.',
      confirmLabel: 'Log out',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(authControllerProvider.notifier).signOut();
    if (context.mounted) GoRouter.maybeOf(context)?.go('/login');
  }

  Future<void> _confirmDisconnect(BuildContext context, WidgetRef ref) async {
    final bool confirmed = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Disconnect Google account?',
      message: 'This clears local cached data and revokes Google authorization on this device. Your Google Sheet itself will not be deleted.',
      confirmLabel: 'Disconnect',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(authControllerProvider.notifier).disconnect();
    if (context.mounted) GoRouter.maybeOf(context)?.go('/login');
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
      GoRouter.maybeOf(context)?.go('/select-spreadsheet');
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
            const Text(
              'Choose how to remove this spreadsheet from Google Drive:',
            ),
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
                style: TextStyle(
                  color: context.appColors.brandStart,
                  fontSize: 12,
                ),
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
          style: FilledButton.styleFrom(
            backgroundColor: context.appColors.brandStart,
          ),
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

class SettingsSectionCard extends StatelessWidget {
  const SettingsSectionCard({
    required this.title,
    required this.child,
    this.borderColor,
    super.key,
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
          padding: borderColor == null
              ? EdgeInsets.zero
              : const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: context.appColors.labels,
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

class SettingsNavigationTile extends StatelessWidget {
  const SettingsNavigationTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.iconGradient,
    this.trailingBadge,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Gradient? iconGradient;
  final Widget? trailingBadge;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.tile),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: iconGradient,
                  color: iconGradient == null ? colors.orangePillSurface : null,
                  borderRadius: BorderRadius.circular(AppRadius.tile - 4),
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  color: iconGradient != null
                      ? Colors.white
                      : colors.brandStart,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppSpacing.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colors.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingBadge != null) ...<Widget>[
                const SizedBox(width: AppSpacing.x2),
                trailingBadge!,
              ],
              const SizedBox(width: AppSpacing.x1),
              Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
            ],
          ),
        ),
      ),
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
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.appColors.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
