import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_error_handler.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/widgets/app_error_widgets.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../services/connectivity_monitor.dart';
import '../../../services/connectivity_service.dart';
import '../../../services/google_drive_service.dart';
import '../../../services/year_workspace_service.dart';
import '../../data/expense_data_provider.dart';
import '../../data/spreadsheet_connection_provider.dart';
import '../../authentication/auth_controller.dart';
import '../../../repositories/spreadsheet_connection_repository.dart';

class SpreadsheetSelectionScreen extends ConsumerStatefulWidget {
  const SpreadsheetSelectionScreen({super.key});

  @override
  ConsumerState<SpreadsheetSelectionScreen> createState() =>
      _SpreadsheetSelectionScreenState();
}

class _SpreadsheetSelectionScreenState
    extends ConsumerState<SpreadsheetSelectionScreen> {
  int _year = DateTime.now().year;
  String? _yearFolderId;
  String? _pendingSetupId;
  List<drive.File> _spreadsheets = const <drive.File>[];
  bool _loading = true;
  String? _connectingId;
  bool _isCreating = false;
  AppUserError? _error;
  ConnectivityMonitor? _monitor;

  @override
  void initState() {
    super.initState();
    _monitor = ref.read(connectivityMonitorProvider);
    Future<void>.microtask(_loadSpreadsheets);
  }

  @override
  void dispose() {
    _monitor?.stop();
    super.dispose();
  }

  Future<void> _loadSpreadsheets() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    final ConnectivityService conn = ref.read(
      connectivityServiceProvider.notifier,
    );
    final bool hasInternet = await conn.checkNow();
    if (!hasInternet && _spreadsheets.isEmpty) {
      conn.reportOffline();
      if (mounted) {
        setState(() {
          _loading = false;
          _error = const AppUserError.noInternet();
        });
      }
      return;
    }

    try {
      final controller = ref.read(spreadsheetConnectionProvider.notifier);
      final drive.File yearFolder = await controller.getOrCreateYearFolder(
        year: _year,
      );
      _yearFolderId = yearFolder.id;

      // Ensure year subfolders (Expense, Income, Reports, Backup) idempotently.
      final String acctKey = ref.read(activeAccountKeyProvider);
      await ref
          .read(yearWorkspaceServiceProvider)
          .ensureCloudYearWorkspace(year: _year, accountKey: acctKey)
          .catchError(
            (_) => YearWorkspaceFolders(
              year: _year,
              yearFolderId: _yearFolderId ?? '',
              expenseFolderId: '',
              incomeFolderId: '',
              reportsFolderId: '',
              backupFolderId: '',
            ),
          );

      final List<drive.File> files = await controller
          .listCurrentYearSpreadsheets(year: _year, folderId: _yearFolderId);
      final String? pendingId = await controller
          .loadPendingSetupSpreadsheetId();

      conn.reportOnline();
      if (mounted) {
        setState(() {
          _spreadsheets = files;
          _pendingSetupId = pendingId;
          _loading = false;
        });
      }
    } catch (e) {
      final AppUserError mapped = AppErrorHandler.from(
        e,
        stage: 'folder_lookup',
        isSyncContext: true,
      );
      if (mapped.type == AppErrorType.noInternet ||
          mapped.type == AppErrorType.timeout) {
        conn.reportOffline();
      }
      if (mounted) {
        setState(() {
          _loading = false;
          _error = mapped;
        });
      }
    }
  }

  Future<void> _selectSpreadsheet(drive.File file) async {
    if (_connectingId != null || _isCreating) return;
    setState(() {
      _connectingId = file.id;
      _error = null;
    });

    try {
      await ref
          .read(spreadsheetConnectionProvider.notifier)
          .selectSpreadsheet(file, parentFolderId: _yearFolderId, year: _year);
      final SpreadsheetConnectionSnapshot state = ref.read(
        spreadsheetConnectionProvider,
      );

      if (state.status == SpreadsheetConnectionStatus.ready) {
        ref.read(connectivityServiceProvider.notifier).reportOnline();
        await _completeSalaryAndFinish(state);
      } else {
        final String? pendingId = await ref
            .read(spreadsheetConnectionProvider.notifier)
            .loadPendingSetupSpreadsheetId();
        final AppUserError mapped = state.failure != null
            ? AppErrorHandler.fromFailure(state.failure!, isSyncContext: true)
            : AppErrorHandler.from(
                state.warning ??
                    'The selected spreadsheet could not be verified.',
                isSyncContext: true,
              );
        if (mounted) {
          setState(() {
            _connectingId = null;
            _pendingSetupId = pendingId;
            _error = mapped;
          });
        }
      }
    } catch (e) {
      final AppUserError mapped = AppErrorHandler.from(
        e,
        stage: 'spreadsheet_verify',
        isSyncContext: true,
      );
      if (mapped.type == AppErrorType.noInternet ||
          mapped.type == AppErrorType.timeout) {
        ref.read(connectivityServiceProvider.notifier).reportOffline();
      }
      if (mounted) {
        setState(() {
          _connectingId = null;
          _error = mapped;
        });
      }
    }
  }

  Future<void> _confirmCreateNew() async {
    if (_connectingId != null || _isCreating) return;

    final String nextName = GoogleDriveService.generateNextSpreadsheetName(
      _spreadsheets.map((drive.File e) => e.name ?? ''),
    );

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Create New Spreadsheet?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'A new expense tracking spreadsheet will be created in your Google Drive:',
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.mutedSurface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.description_outlined,
                        size: 20,
                        color: AppColors.brandStart,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          nextName,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.folder_outlined,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'ExpenseTracker/$_year/',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isCreating = true;
      _error = null;
    });

    try {
      String? folderId = _yearFolderId;
      if (folderId == null) {
        final drive.File yearFolder = await ref
            .read(spreadsheetConnectionProvider.notifier)
            .getOrCreateYearFolder(year: _year);
        folderId = yearFolder.id;
        _yearFolderId = folderId;
      }

      await ref
          .read(spreadsheetConnectionProvider.notifier)
          .createSpreadsheetInFolder(
            folderId: folderId!,
            name: nextName,
            year: _year,
          );

      final SpreadsheetConnectionSnapshot state = ref.read(
        spreadsheetConnectionProvider,
      );

      if (state.status == SpreadsheetConnectionStatus.ready) {
        ref.read(connectivityServiceProvider.notifier).reportOnline();
        await _completeSalaryAndFinish(state);
      } else {
        final String? pendingId = await ref
            .read(spreadsheetConnectionProvider.notifier)
            .loadPendingSetupSpreadsheetId();
        final AppUserError mapped = state.failure != null
            ? AppErrorHandler.fromFailure(state.failure!, isSyncContext: true)
            : AppErrorHandler.from(
                state.warning ?? 'Failed to create spreadsheet.',
                isSyncContext: true,
              );
        if (mounted) {
          setState(() {
            _isCreating = false;
            _pendingSetupId = pendingId;
            _error = mapped;
          });
        }
      }
    } catch (e) {
      final String? pendingId = await ref
          .read(spreadsheetConnectionProvider.notifier)
          .loadPendingSetupSpreadsheetId();
      final AppUserError mapped = AppErrorHandler.from(
        e,
        stage: 'spreadsheet_create',
        isSyncContext: true,
      );
      if (mapped.type == AppErrorType.noInternet ||
          mapped.type == AppErrorType.timeout) {
        ref.read(connectivityServiceProvider.notifier).reportOffline();
      }
      if (mounted) {
        setState(() {
          _isCreating = false;
          _pendingSetupId = pendingId;
          _error = mapped;
        });
      }
    }
  }

  Future<void> _completeSalaryAndFinish(
    SpreadsheetConnectionSnapshot state,
  ) async {
    if (!mounted) return;
    setState(() {
      _connectingId = null;
      _isCreating = false;
    });
    if (!state.setupCompleted) {
      final int? value = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        builder: (BuildContext sheetContext) => const _SalarySetupSheet(),
      );
      if (!mounted) return;
      try {
        await ref
            .read(spreadsheetConnectionProvider.notifier)
            .completeSetup(value ?? 0);
      } catch (e) {
        if (mounted) {
          setState(() {
            _connectingId = null;
            _isCreating = false;
            _error = AppErrorHandler.from(
              e,
              stage: 'settings_update',
              isSyncContext: true,
            );
          });
        }
        return;
      }
    }

    if (state.id != null) {
      await ref
          .read(expenseDataProvider.notifier)
          .onSpreadsheetSelected(state.id!, spreadsheetName: state.name);
    }
    if (mounted) {
      context.go('/home');
    }
  }

  String _formatDate(DateTime? dateTime) {
    if (dateTime == null) return 'Unknown date';
    try {
      return DateFormat('d MMM yyyy, h:mm a').format(dateTime.toLocal());
    } catch (_) {
      return dateTime.toIso8601String();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ConnectivityState>(connectivityServiceProvider, (
      ConnectivityState? prev,
      ConnectivityState next,
    ) {
      if (prev != null &&
          !prev.isOnline &&
          next.isOnline &&
          _spreadsheets.isEmpty &&
          !_loading &&
          !_isCreating &&
          _error?.type == AppErrorType.noInternet) {
        unawaited(_loadSpreadsheets());
      }
    });

    final authState = ref.watch(authControllerProvider);
    final String userEmail = authState.account?.email ?? '';
    final AppThemeColors colors = context.appColors;
    final int currentCalendarYear = DateTime.now().year;
    final List<int> selectableYears = <int>[
      for (int y = currentCalendarYear; y >= currentCalendarYear - 3; y--) y,
    ];

    final bool showFullScreenError =
        !_loading &&
        !_isCreating &&
        _spreadsheets.isEmpty &&
        _error != null &&
        (_error!.type == AppErrorType.noInternet ||
            _error!.type == AppErrorType.timeout);

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        title: const Text('Spreadsheet Selection'),
        actions: <Widget>[
          if (!_loading && !_isCreating)
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh spreadsheets',
              onPressed: _loadSpreadsheets,
            ),
        ],
      ),
      body: showFullScreenError
          ? AppErrorScreen(
              key: const Key('spreadsheet-selection-error-screen'),
              error: _error!,
              onRetry: _loadSpreadsheets,
            )
          : ResponsiveListView(
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: AppSpacing.x2),
                Text(
                  'Select Your Expense Spreadsheet',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Choose an existing spreadsheet to continue or create a new one.',
                  style: TextStyle(color: colors.textSecondary),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.x3),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    if (userEmail.isNotEmpty)
                      PillBadge(
                        label: userEmail,
                        icon: Icons.account_circle_outlined,
                      ),
                    PillBadge(
                      label: 'ExpenseTracker/$_year',
                      icon: Icons.folder_outlined,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x3),
                Center(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: <Widget>[
                      for (final int yr in selectableYears)
                        ChoiceChip(
                          label: Text('$yr'),
                          selected: _year == yr,
                          onSelected: (_loading || _isCreating)
                              ? null
                              : (bool selected) {
                                  if (!selected || _year == yr) return;
                                  setState(() => _year = yr);
                                  _loadSpreadsheets();
                                },
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.x4),

                if (_error != null) ...<Widget>[
                  ErrorMessageWidget(
                    error: _error!,
                    onRetry: _loadSpreadsheets,
                    onDismiss: () => setState(() => _error = null),
                  ),
                  const SizedBox(height: AppSpacing.x3),
                ],

                if (!_loading &&
                    !_isCreating &&
                    _pendingSetupId != null) ...<Widget>[
                  for (final drive.File pending in _spreadsheets.where(
                    (drive.File f) => f.id == _pendingSetupId,
                  ))
                    Card(
                      color: colors.warningSurface,
                      margin: const EdgeInsets.only(bottom: AppSpacing.x3),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.x3),
                        child: Row(
                          children: <Widget>[
                            Icon(Icons.restore_rounded, color: colors.warning),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    'Resume interrupted setup: ${pending.name ?? 'ExpenseTracker'}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'This spreadsheet was created earlier. Tap Resume to finish setup without creating a duplicate.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: _connectingId == null
                                  ? () => _selectSpreadsheet(pending)
                                  : null,
                              child: const Text('Resume'),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],

                if (_loading) ...<Widget>[
                  const SizedBox(height: 48),
                  Center(
                    child: Column(
                      children: <Widget>[
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(
                          'Searching Google Drive for spreadsheets…',
                          style: TextStyle(color: colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ] else if (_isCreating) ...<Widget>[
                  const SizedBox(height: 48),
                  Center(
                    child: Column(
                      children: <Widget>[
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(
                          'Creating and initializing spreadsheet…',
                          style: TextStyle(color: colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ] else if (_spreadsheets.isEmpty) ...<Widget>[
                  // Empty state when no spreadsheets found in the current year's folder
                  SurfaceCard(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 24,
                        horizontal: 16,
                      ),
                      child: Column(
                        children: <Widget>[
                          Icon(
                            Icons.table_chart_outlined,
                            size: 56,
                            color: colors.brandStart,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No spreadsheets available',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            "You haven't created an Expense Tracker spreadsheet for $_year yet.",
                            style: TextStyle(color: colors.textSecondary),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),
                          FilledButton.icon(
                            onPressed: _confirmCreateNew,
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('+ Create New Spreadsheet'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else ...<Widget>[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Text(
                        'SPREADSHEETS IN $_year',
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(letterSpacing: 1.1),
                      ),
                      TextButton.icon(
                        onPressed: _confirmCreateNew,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('New'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final drive.File file in _spreadsheets) ...<Widget>[
                    Card(
                      color: colors.card,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: _connectingId == file.id
                              ? colors.brandStart
                              : colors.border,
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        leading: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colors.brandStart.withAlpha(20),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.table_chart_rounded,
                            color: colors.brandStart,
                            size: 24,
                          ),
                        ),
                        title: Text(
                          file.name ?? 'Untitled Spreadsheet',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Modified: ${_formatDate(file.modifiedTime)}',
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        trailing: _connectingId == file.id
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                ),
                              )
                            : Icon(
                                Icons.chevron_right_rounded,
                                color: colors.textSecondary,
                              ),
                        onTap: () => _selectSpreadsheet(file),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _confirmCreateNew,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('+ Create New Spreadsheet'),
                  ),
                ],
                const SizedBox(height: AppSpacing.x4),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SalarySetupSheet extends StatefulWidget {
  const _SalarySetupSheet();

  @override
  State<_SalarySetupSheet> createState() => _SalarySetupSheetState();
}

class _SalarySetupSheetState extends State<_SalarySetupSheet> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppThemeColors colors = context.appColors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        28,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'What’s your monthly salary?',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            'This is used as the default base income for your monthly calculations.',
            style: TextStyle(color: colors.textSecondary),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              prefixText: '₹ ',
              labelText: 'Monthly salary (INR)',
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                final double amount =
                    double.tryParse(_controller.text.trim()) ?? -1;
                if (amount < 0) return;
                Navigator.pop(context, amount.round());
              },
              child: const Text('Save and continue'),
            ),
          ),
        ],
      ),
    );
  }
}
