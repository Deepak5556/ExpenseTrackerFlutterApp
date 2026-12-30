import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/errors/app_error_handler.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/widgets/app_error_widgets.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../repositories/spreadsheet_connection_repository.dart';
import '../../../services/connectivity_service.dart';
import '../../../services/google_sheets_service.dart';
import '../../data/expense_data_provider.dart';
import '../../data/spreadsheet_connection_provider.dart';

class GoogleSheetsConnectionScreen extends ConsumerStatefulWidget {
  const GoogleSheetsConnectionScreen({super.key});

  @override
  ConsumerState<GoogleSheetsConnectionScreen> createState() =>
      _GoogleSheetsConnectionScreenState();
}

class _GoogleSheetsConnectionScreenState
    extends ConsumerState<GoogleSheetsConnectionScreen> {
  final TextEditingController _spreadsheetController = TextEditingController();
  List<drive.File> _workbooks = const <drive.File>[];
  SpreadsheetConnectionSnapshot? _inspectionResult;
  AppUserError? _localError;
  bool _loadingWorkbooks = false;
  bool _inspecting = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(
      () => ref.read(expenseDataProvider.notifier).initialize(),
    );
  }

  @override
  void dispose() {
    _spreadsheetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final ExpenseDataController controller = ref.read(
      expenseDataProvider.notifier,
    );
    final AppUserError? effectiveError =
        _localError ??
        (data.failure != null
            ? AppErrorHandler.fromFailure(data.failure!, isSyncContext: true)
            : (data.error != null
                  ? AppErrorHandler.from(data.error!, isSyncContext: true)
                  : null));

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(title: const Text('Google Sheets connection')),
      body: ResponsiveListView(
        children: <Widget>[
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SectionHeader(
                  title: 'Your spreadsheet is your data store',
                  subtitle: 'Transactions, categories, and settings live in your Google Sheet, with a local read cache on this device for fast offline startup.',
                  leading: Icon(
                    Icons.table_chart_rounded,
                    color: AppColors.brandStart,
                  ),
                ),
                const SizedBox(height: AppSpacing.x3),
                if (data.accountEmail != null)
                  PillBadge(
                    label: 'Signed in · ${data.accountEmail}',
                    icon: Icons.verified_user_outlined,
                  )
                else
                  const PillBadge(
                    label: 'Google sign-in is required',
                    icon: Icons.account_circle_outlined,
                  ),
                if (data.isConnected) ...<Widget>[
                  const SizedBox(height: AppSpacing.x4),
                  Text(
                    'Connected workbook: ${data.spreadsheetName ?? 'Expense_Tracker_Data'}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: AppSpacing.x1),
                  SelectableText(
                    data.spreadsheetId!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  Wrap(
                    spacing: AppSpacing.x2,
                    runSpacing: AppSpacing.x2,
                    children: <Widget>[
                      OutlinedButton.icon(
                        onPressed: () => _openWorkbook(data.spreadsheetId!),
                        icon: const Icon(Icons.open_in_new_rounded),
                        label: const Text('Open in Google Sheets'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => context.push('/select-spreadsheet'),
                        icon: const Icon(Icons.folder_shared_outlined),
                        label: const Text('Change spreadsheet'),
                      ),
                      TextButton.icon(
                        onPressed: data.saving
                            ? null
                            : () => _run(controller.disconnect),
                        icon: const Icon(Icons.link_off_rounded),
                        label: const Text('Disconnect'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x4),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Create a new workbook',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.x2),
                const Text(
                  'Creates an Expense Journal & Budget workbook with Transactions, Categories, Settings and Budgets tabs.',
                ),
                const SizedBox(height: AppSpacing.x4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: data.saving || _inspecting
                        ? null
                        : () => _run(controller.connectNewWorkbook),
                    icon: data.saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_to_drive_rounded),
                    label: Text(
                      data.saving
                          ? 'Connecting…'
                          : 'Sign in and create workbook',
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x4),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Use an existing workbook',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.x2),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.x3),
                  decoration: BoxDecoration(
                    color: context.appColors.mutedSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.appColors.border),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: context.appColors.brandStart,
                      ),
                      const SizedBox(width: AppSpacing.x2),
                      Expanded(
                        child: Text(
                          'Under Google’s drive.file permission, pasting a URL or ID only connects spreadsheets created by this app or previously shared with it. Arbitrary manual Drive sheets cannot be accessed without broader restricted scopes or Google Picker.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.appColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.x3),
                TextField(
                  key: const Key('connect-existing-input'),
                  controller: _spreadsheetController,
                  decoration: const InputDecoration(
                    labelText: 'Google Sheets URL or ID',
                    hintText: 'https://docs.google.com/spreadsheets/d/…',
                    prefixIcon: Icon(Icons.link_rounded),
                  ),
                ),
                const SizedBox(height: AppSpacing.x3),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('connect-existing-btn'),
                    onPressed: data.saving || _inspecting
                        ? null
                        : () => _inspectAndConnect(_spreadsheetController.text),
                    icon: _inspecting
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_circle_outline_rounded),
                    label: Text(
                      _inspecting
                          ? 'Checking access…'
                          : 'Connect by link or ID',
                    ),
                  ),
                ),
                if (_inspectionResult != null &&
                    _inspectionResult!.status ==
                        SpreadsheetConnectionStatus
                            .xlsxNotSupported) ...<Widget>[
                  const SizedBox(height: AppSpacing.x3),
                  _XlsxGuidanceCard(name: _inspectionResult!.name),
                ] else if (_inspectionResult != null &&
                    _inspectionResult!.status ==
                        SpreadsheetConnectionStatus.readOnlyNoEdit) ...<Widget>[
                  const SizedBox(height: AppSpacing.x3),
                  _GuidanceBanner(
                    key: const Key('readonly-sheet-card'),
                    title: 'Editor access required',
                    body:
                        _inspectionResult!.warning ??
                        'You do not have edit permission for this spreadsheet.',
                    icon: Icons.lock_outline_rounded,
                  ),
                ] else if (_inspectionResult != null &&
                    _inspectionResult!.status ==
                        SpreadsheetConnectionStatus.missing) ...<Widget>[
                  const SizedBox(height: AppSpacing.x3),
                  _GuidanceBanner(
                    key: const Key('missing-sheet-card'),
                    title: _inspectionResult!.isTrashed
                        ? 'Spreadsheet is in Drive Trash'
                        : 'Spreadsheet unavailable under drive.file',
                    body:
                        _inspectionResult!.warning ??
                        'This spreadsheet could not be accessed.',
                    icon: Icons.folder_off_outlined,
                    actionLabel: 'Guided reconnect',
                    onAction: () => context.push('/reconnect?reason=missing'),
                  ),
                ] else if (_inspectionResult != null &&
                    _inspectionResult!.status ==
                        SpreadsheetConnectionStatus.noPermission) ...<Widget>[
                  const SizedBox(height: AppSpacing.x3),
                  _GuidanceBanner(
                    title: 'Permission required',
                    body:
                        _inspectionResult!.warning ??
                        'Drive permission is missing or revoked.',
                    icon: Icons.sync_problem_rounded,
                    actionLabel: 'Reconnect Drive',
                    onAction: () => context.push('/reconnect?reason=revoked'),
                  ),
                ],
                const SizedBox(height: AppSpacing.x2),
                TextButton.icon(
                  onPressed: _loadingWorkbooks
                      ? null
                      : _loadAccessibleWorkbooks,
                  icon: _loadingWorkbooks
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                  label: const Text('Show workbooks available to this app'),
                ),
                if (_workbooks.isNotEmpty) ...<Widget>[
                  const Divider(),
                  for (final drive.File file in _workbooks)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.table_chart_outlined),
                      title: Text(
                        file.name ?? 'Untitled spreadsheet',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(file.id ?? ''),
                      onTap: file.id == null
                          ? null
                          : () => _inspectAndConnect(file.id!),
                    ),
                ],
              ],
            ),
          ),
          if (effectiveError != null) ...<Widget>[
            const SizedBox(height: AppSpacing.x3),
            ErrorMessageWidget(
              error: effectiveError,
              onRetry: effectiveError.retryable ? _loadAccessibleWorkbooks : null,
              onDismiss: _localError != null
                  ? () => setState(() => _localError = null)
                  : null,
            ),
          ],
          const SizedBox(height: AppSpacing.x4),
          const Text(
            'Setup note: Pass your Google Cloud Web OAuth Client ID via GOOGLE_SERVER_CLIENT_ID and register your Android package and signing SHA-1.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Future<void> _inspectAndConnect(String rawInput) async {
    setState(() {
      _inspecting = true;
      _localError = null;
      _inspectionResult = null;
    });
    try {
      final SpreadsheetConnectionSnapshot result = await ref
          .read(spreadsheetConnectionProvider.notifier)
          .inspectExistingSpreadsheet(rawInput);
      if (!mounted) return;
      setState(() {
        _inspecting = false;
        _inspectionResult = result;
      });

      if (result.status == SpreadsheetConnectionStatus.failed) {
        setState(
          () => _localError = result.failure != null
              ? AppErrorHandler.fromFailure(
                  result.failure!,
                  isSyncContext: true,
                )
              : AppErrorHandler.from(
                  result.warning ?? 'Could not inspect this spreadsheet.',
                  isSyncContext: true,
                ),
        );
        return;
      }

      if (result.status != SpreadsheetConnectionStatus.ready &&
          result.status != SpreadsheetConnectionStatus.needsRepair) {
        return;
      }

      WorkbookInspectionResult? approvedRepair;
      if (result.status == SpreadsheetConnectionStatus.needsRepair &&
          result.inspection != null) {
        final bool consent = await _showRepairConsentDialog(
          name: result.name ?? 'Spreadsheet',
          inspection: result.inspection!,
        );
        if (!consent || !mounted) return;
        approvedRepair = result.inspection;
      }

      final ExpenseDataState currentData = ref.read(expenseDataProvider);
      if (currentData.isConnected && currentData.spreadsheetId != result.id) {
        final bool confirmedSwitch = await _showSafeSwitchDialog(
          currentName: currentData.spreadsheetName ?? 'Current workbook',
          targetName: result.name ?? 'New workbook',
        );
        if (!confirmedSwitch || !mounted) return;
      }

      await ref
          .read(expenseDataProvider.notifier)
          .safeSwitchSpreadsheet(
            targetSpreadsheetId: result.id!,
            targetName: result.name ?? 'Google Spreadsheet',
            ownerName: result.owner ?? '',
            isAppCreated: result.isAppCreated,
            approvedRepair: approvedRepair,
          );
      if (!mounted) return;
      AppFeedback.showSuccess(
        context,
        'Connected to ${result.name ?? 'spreadsheet'}',
      );
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/home');
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _inspecting = false;
          _localError = AppErrorHandler.from(error, isSyncContext: true);
        });
      }
    }
  }

  Future<bool> _showRepairConsentDialog({
    required String name,
    required WorkbookInspectionResult inspection,
  }) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: const Key('repair-consent-dialog'),
        title: const Text('Add missing app tabs or headers?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('“$name” needs minor structure setup to sync properly:'),
            const SizedBox(height: 10),
            if (inspection.missingWorksheets.isNotEmpty)
              Text(
                '• Missing tabs: ${inspection.missingWorksheets.join(', ')}',
              ),
            if (inspection.missingHeaders.isNotEmpty)
              Text(
                '• Empty header rows: ${inspection.missingHeaders.join(', ')}',
              ),
            const SizedBox(height: 10),
            const Text(
              'Only missing app tabs/headers will be added. Other existing tabs and data in this workbook will NOT be touched.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('repair-consent-confirm-btn'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Add & Connect'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<bool> _showSafeSwitchDialog({
    required String currentName,
    required String targetName,
  }) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: const Key('switch-sheet-confirm-dialog'),
        title: const Text('Switch active spreadsheet?'),
        content: Text(
          'Replace “$currentName” with “$targetName”? If loading the new sheet fails, the app automatically rolls back to your previous connection.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('switch-sheet-confirm-btn'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Switch spreadsheet'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _localError = null);
    try {
      await action();
      if (mounted && ref.read(expenseDataProvider).isConnected) {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/home');
        }
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _localError = AppErrorHandler.from(error, isSyncContext: true),
        );
      }
    }
  }

  Future<void> _loadAccessibleWorkbooks() async {
    setState(() {
      _loadingWorkbooks = true;
      _localError = null;
    });
    final bool hasInternet = await ref
        .read(connectivityServiceProvider.notifier)
        .checkNow();
    if (!hasInternet) {
      ref.read(connectivityServiceProvider.notifier).reportOffline();
      if (mounted) {
        setState(() {
          _loadingWorkbooks = false;
          _localError = const AppUserError.noInternet();
        });
      }
      return;
    }
    try {
      final List<drive.File> files = await ref
          .read(expenseRepositoryProvider)
          .listAccessibleWorkbooks();
      ref.read(connectivityServiceProvider.notifier).reportOnline();
      if (mounted) setState(() => _workbooks = files);
    } catch (error) {
      final AppUserError mapped = AppErrorHandler.from(
        error,
        isSyncContext: true,
      );
      if (mapped.type == AppErrorType.noInternet ||
          mapped.type == AppErrorType.timeout) {
        ref.read(connectivityServiceProvider.notifier).reportOffline();
      }
      if (mounted) {
        setState(() => _localError = mapped);
      }
    } finally {
      if (mounted) setState(() => _loadingWorkbooks = false);
    }
  }

  Future<void> _openWorkbook(String id) async {
    final Uri uri = Uri.parse(
      'https://docs.google.com/spreadsheets/d/$id/edit',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class _XlsxGuidanceCard extends StatelessWidget {
  const _XlsxGuidanceCard({this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    final AppThemeColors colors = context.appColors;
    return Container(
      key: const Key('xlsx-guidance-card'),
      padding: const EdgeInsets.all(AppSpacing.x3),
      decoration: BoxDecoration(
        color: colors.amberPillSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.amber.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.description_outlined, color: colors.amberPillText),
              const SizedBox(width: AppSpacing.x2),
              Expanded(
                child: Text(
                  'Convert Excel (.xlsx) to Google Sheets first',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: colors.amberPillText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${name != null ? '“$name” is an Excel (.xlsx) file. ' : ''}The Google Sheets API works only on native Google Sheets.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          const Text(
            '1. Open the file in Google Drive\n2. Select File → Save as Google Sheets\n3. Paste the new Google Sheets URL here',
            style: TextStyle(fontSize: 12.5, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _GuidanceBanner extends StatelessWidget {
  const _GuidanceBanner({
    required this.title,
    required this.body,
    required this.icon,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final String title;
  final String body;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final AppThemeColors colors = context.appColors;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.x3),
      decoration: BoxDecoration(
        color: colors.orangePillSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.brandStart.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 18, color: colors.brandStart),
              const SizedBox(width: AppSpacing.x2),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: colors.brandStart,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(body, style: Theme.of(context).textTheme.bodySmall),
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(height: 8),
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}
