import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../authentication/auth_controller.dart';
import '../../authentication/auth_state.dart';
import '../../../features/data/expense_data_provider.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final GlobalKey<FormState> _nameFormKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  bool _isEditingName = false;
  bool _hasUserEdited = false;

  @override
  void initState() {
    super.initState();
    final ExpenseDataState data = ref.read(expenseDataProvider);
    final AuthState auth = ref.read(authControllerProvider);
    _nameController.text = _resolvedDisplayName(data, auth);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  String _resolvedDisplayName(ExpenseDataState data, AuthState auth) {
    if (data.displayName.isNotEmpty) return data.displayName;
    final String? googleName = data.accountName ?? auth.account?.displayName;
    if (googleName != null && googleName.trim().isNotEmpty) {
      return googleName.trim();
    }
    return '';
  }

  Future<bool> _saveProfileName() async {
    if (!(_nameFormKey.currentState?.validate() ?? false)) return false;
    final String previousName = ref.read(expenseDataProvider).displayName;
    try {
      await ref
          .read(expenseDataProvider.notifier)
          .updateProfileName(_nameController.text);
      if (!mounted) return false;
      final String savedName = ref.read(expenseDataProvider).displayName;
      setState(() {
        _nameController.text = savedName;
        _isEditingName = false;
        _hasUserEdited = false;
      });
      AppFeedback.showSuccess(context, 'Profile name saved to Google Sheets.');
      return true;
    } catch (error) {
      if (!mounted) return false;
      final String confirmedName = ref.read(expenseDataProvider).displayName;
      _nameController.text = confirmedName.isNotEmpty
          ? confirmedName
          : previousName;
      AppFeedback.showError(
        context,
        ref.read(expenseDataProvider).error ??
            error.toString().replaceFirst('FormatException: ', ''),
      );
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final AuthState auth = ref.watch(authControllerProvider);
    final String? photoUrl = auth.account?.photoUrl;
    final bool hasPhoto = photoUrl != null && photoUrl.isNotEmpty;
    final String resolved = _resolvedDisplayName(data, auth);
    final String name = resolved.isNotEmpty ? resolved : 'Google account';
    final String? email = data.accountEmail ?? auth.account?.email;

    if (!_isEditingName &&
        !_hasUserEdited &&
        _nameController.text != resolved) {
      _nameController.text = resolved;
    }

    final bool hasUnsavedNameEdit =
        _isEditingName && _nameController.text.trim() != resolved.trim();

    return UnsavedChangesScope(
      isDirty: hasUnsavedNameEdit,
      onSave: _saveProfileName,
      onDiscard: () {
        setState(() {
          _nameController.text = resolved;
          _isEditingName = false;
          _hasUserEdited = false;
        });
      },
      child: Scaffold(
        backgroundColor: context.appColors.pageBackground,
        appBar: AppBar(title: const Text('Profile')),
        body: ResponsiveListView(
          children: <Widget>[
            SurfaceCard(
              child: Column(
                children: <Widget>[
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: context.appColors.orangePillSurface,
                    backgroundImage: hasPhoto ? NetworkImage(photoUrl) : null,
                    onBackgroundImageError: hasPhoto ? (_, _) {} : null,
                    child: hasPhoto
                        ? null
                        : Text(
                            name.trim().isNotEmpty
                                ? name.trim().characters.first.toUpperCase()
                                : 'G',
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(color: context.appColors.brandStart),
                          ),
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  Text(
                    name,
                    key: const Key('profile-display-name-text'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: AppSpacing.x1),
                  Text(
                    (email != null && email.isNotEmpty)
                        ? email
                        : 'Not signed in',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: context.appColors.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  PillBadge(
                    label: data.isConnected
                        ? 'Google Sheet connected'
                        : 'No spreadsheet connected',
                    icon: data.isConnected
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined,
                  ),
                  if (data.spreadsheetId != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.x3),
                    SelectableText(
                      data.spreadsheetId!,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    TextButton.icon(
                      onPressed: () => context.push('/connect-spreadsheet'),
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Manage connection'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.x3),
            SurfaceCard(
              child: Form(
                key: _nameFormKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: SectionHeader(
                            title: 'Kanakupillai profile name',
                            subtitle: 'Saved in your Google Sheet without modifying your Google account.',
                            leading: Icon(
                              Icons.badge_outlined,
                              color: context.appColors.brandStart,
                            ),
                          ),
                        ),
                        if (!_isEditingName)
                          TextButton.icon(
                            key: const Key('profile-edit-name-btn'),
                            onPressed: data.saving
                                ? null
                                : () {
                                    setState(() {
                                      _nameController.text = resolved;
                                      _isEditingName = true;
                                      _hasUserEdited = false;
                                    });
                                  },
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Text('Edit'),
                          ),
                      ],
                    ),
                    if (_isEditingName) ...<Widget>[
                      const SizedBox(height: AppSpacing.x3),
                      TextFormField(
                        key: const Key('profile-name-field'),
                        controller: _nameController,
                        enabled: !data.saving,
                        maxLength: 60,
                        textCapitalization: TextCapitalization.words,
                        onChanged: (_) => setState(() => _hasUserEdited = true),
                        decoration: const InputDecoration(
                          labelText: 'Profile name',
                          hintText: 'Enter your display name',
                          counterText: '',
                        ),
                        validator: (String? value) {
                          final String trimmed = (value ?? '').trim();
                          if (trimmed.isEmpty) {
                            return 'Profile name cannot be empty';
                          }
                          if (trimmed.length > 60) {
                            return 'Profile name must be 60 characters or less';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton(
                              key: const Key('profile-cancel-name-btn'),
                              onPressed: data.saving
                                  ? null
                                  : () {
                                      setState(() {
                                        _nameController.text = resolved;
                                        _isEditingName = false;
                                        _hasUserEdited = false;
                                      });
                                    },
                              child: const Text('Cancel'),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.x2),
                          Expanded(
                            child: FilledButton.icon(
                              key: const Key('profile-save-name-btn'),
                              onPressed: data.saving ? null : _saveProfileName,
                              icon: data.saving
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.save_outlined, size: 18),
                              label: Text(
                                data.saving ? 'Saving…' : 'Save name',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.x3),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SectionHeader(
                    title: 'Data ownership',
                    subtitle: 'Your spreadsheet is the system of record.',
                    leading: Icon(
                      Icons.verified_user_outlined,
                      color: context.appColors.income,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x2),
                  const Text(
                    'Transactions and settings are sent directly to the Google Sheet you connect. The app does not keep a local transaction database or upload your data to a separate server.',
                  ),
                ],
              ),
            ),
            if (data.isConnected) ...<Widget>[
              const SizedBox(height: AppSpacing.x3),
              OutlinedButton.icon(
                onPressed: data.loading
                    ? null
                    : () => _disconnect(context, ref),
                icon: const Icon(Icons.link_off_rounded),
                label: const Text('Disconnect this device'),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.x2),
                child: Text(
                  'Disconnecting removes the saved workbook reference from this device. The workbook and its rows stay in your Google Drive.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.appColors.textSecondary),
                ),
              ),
            ],
            TextButton(
              onPressed: () => context.push('/privacy'),
              child: const Text('Privacy and terms'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _disconnect(BuildContext context, WidgetRef ref) async {
    final bool confirmed = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Disconnect this device?',
      message: 'This signs out and forgets the workbook ID on this device. The spreadsheet will remain in your Google Drive.',
      confirmLabel: 'Disconnect',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(authControllerProvider.notifier).disconnect();
      if (context.mounted) {
        AppFeedback.showInfo(context, 'Google account disconnected');
        context.go('/login');
      }
    } catch (error) {
      if (context.mounted) {
        AppFeedback.showError(context, error.toString());
      }
    }
  }
}
