import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../core/errors/app_error_handler.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/widgets/app_pagination_bar.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../services/pdf_storage_service.dart';
import 'monthly_report_screen.dart';

class PdfReportsScreen extends ConsumerStatefulWidget {
  const PdfReportsScreen({super.key});

  @override
  ConsumerState<PdfReportsScreen> createState() => _PdfReportsScreenState();
}

class _PdfReportsScreenState extends ConsumerState<PdfReportsScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<SavedPdfReport> _reports = const <SavedPdfReport>[];
  bool _loading = true;
  String? _error;
  String _query = '';
  int? _yearFilter;
  int? _monthFilter;
  int _pageIndex = 0;
  int _pageSize = 10;

  static const List<String> _monthNames = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_loadReports);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadReports() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<SavedPdfReport> items = await ref
          .read(pdfStorageServiceProvider)
          .listSavedReports();
      if (!mounted) return;
      setState(() {
        _reports = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AppErrorHandler.friendlyMessage(
          e,
          fallbackMessage:
              'Unable to read saved PDF reports from device storage. Please try again.',
        );
      });
    }
  }

  Future<void> _openReport(SavedPdfReport report) async {
    try {
      if (!await report.file.exists()) {
        if (mounted) {
          AppFeedback.showError(context, 'File missing from device storage.');
        }
        await _loadReports();
        return;
      }
      final Uint8List bytes = await report.file.readAsBytes();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(report.fileName)),
            body: PdfPreview(
              build: (_) async => bytes,
              pdfFileName: report.fileName,
              canChangePageFormat: false,
              canChangeOrientation: false,
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        AppFeedback.showUserError(
          context,
          e,
          fallbackMessage: 'Could not open this PDF file. Please try again.',
        );
      }
    }
  }

  Future<void> _shareReport(SavedPdfReport report) async {
    try {
      if (!await report.file.exists()) {
        if (mounted) {
          AppFeedback.showError(context, 'File no longer exists.');
        }
        await _loadReports();
        return;
      }
      await ref
          .read(singlePagePdfServiceProvider)
          .shareExistingFile(
            report.file.path,
            mimeType: 'application/pdf',
            subject: 'Kanakupillai Summary - ${report.fileName}',
            text: 'Saved Kanakupillai financial summary (${report.fileName}).',
          );
    } catch (e) {
      if (mounted) {
        AppFeedback.showUserError(
          context,
          e,
          fallbackMessage: 'Could not share this PDF file. Please try again.',
        );
      }
    }
  }

  Future<void> _exportToDownloads(SavedPdfReport report) async {
    try {
      final String savedLocation = await ref
          .read(pdfStorageServiceProvider)
          .exportToDownloads(report);
      if (mounted) {
        AppFeedback.showSuccess(context, 'Exported to $savedLocation');
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showUserError(
          context,
          e,
          fallbackMessage:
              'Could not export the report to Downloads. Check device storage and try again.',
        );
      }
    }
  }

  Future<void> _confirmDelete(SavedPdfReport report) async {
    final bool confirmed = await AppFeedback.showConfirmationDialog(
      context,
      title: 'Delete PDF Report?',
      message:
          'Are you sure you want to delete “${report.fileName}”? This removes the local file permanently.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await ref.read(pdfStorageServiceProvider).deleteReport(report);
      if (mounted) {
        AppFeedback.showSuccess(context, 'Deleted ${report.fileName}');
        await _loadReports();
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showUserError(
          context,
          e,
          fallbackMessage: 'Could not delete the report. Please try again.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final Set<int> availableYears = <int>{
      for (final SavedPdfReport r in _reports) r.year,
    };
    final List<int> sortedYears = availableYears.toList()
      ..sort((int a, int b) => b.compareTo(a));

    final String normalized = _query.trim().toLowerCase();
    final List<SavedPdfReport> filtered = _reports
        .where((SavedPdfReport r) {
          if (_yearFilter != null && r.year != _yearFilter) return false;
          if (_monthFilter != null && r.month != _monthFilter) return false;
          if (normalized.isNotEmpty) {
            final String monthLabel =
                r.month != null && r.month! >= 1 && r.month! <= 12
                ? _monthNames[r.month! - 1].toLowerCase()
                : '';
            final String hay =
                '${r.fileName.toLowerCase()} $monthLabel ${r.year}';
            if (!hay.contains(normalized)) return false;
          }
          return true;
        })
        .toList(growable: false);
    final PaginatedSlice<SavedPdfReport> pageSlice = ListPaginator.paginate(
      filtered,
      pageIndex: _pageIndex,
      pageSize: _pageSize,
    );

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        title: const Text('PDF Reports'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Create new report',
            onPressed: () {
              final GoRouter? router = GoRouter.maybeOf(context);
              if (router != null) {
                router.push('/reports');
              } else {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const MonthlyReportScreen(),
                  ),
                );
              }
            },
            icon: const Icon(Icons.note_add_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadReports,
        child: ResponsiveListView(
          children: <Widget>[
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  TextField(
                    key: const Key('pdf-reports-search-field'),
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search by month, year or filename…',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _query = '';
                                  _pageIndex = 0;
                                });
                              },
                              icon: const Icon(Icons.clear_rounded),
                            )
                          : null,
                    ),
                    onChanged: (String v) => setState(() {
                      _query = v;
                      _pageIndex = 0;
                    }),
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: DropdownButtonFormField<int?>(
                          key: const Key('pdf-reports-year-filter'),
                          initialValue: _yearFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Year'),
                          items: <DropdownMenuItem<int?>>[
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('All years'),
                            ),
                            for (final int y in sortedYears)
                              DropdownMenuItem<int?>(
                                value: y,
                                child: Text('$y'),
                              ),
                          ],
                          onChanged: (int? v) => setState(() {
                            _yearFilter = v;
                            _pageIndex = 0;
                          }),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.x2),
                      Expanded(
                        child: DropdownButtonFormField<int?>(
                          key: const Key('pdf-reports-month-filter'),
                          initialValue: _monthFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Month'),
                          items: <DropdownMenuItem<int?>>[
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('All months'),
                            ),
                            for (int m = 1; m <= 12; m++)
                              DropdownMenuItem<int?>(
                                value: m,
                                child: Text(
                                  _monthNames[m - 1],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (int? v) => setState(() {
                            _monthFilter = v;
                            _pageIndex = 0;
                          }),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.x3),
            if (_loading)
              const AppLoadingIndicator(message: 'Scanning saved PDF reports…')
            else if (_error != null)
              AppErrorState(message: _error!, onRetry: _loadReports)
            else if (filtered.isEmpty)
              SurfaceCard(
                child: EmptyState(
                  icon: Icons.folder_open_rounded,
                  title: _reports.isEmpty
                      ? 'No saved PDF reports yet'
                      : 'No reports match your filter',
                  message: _reports.isEmpty
                      ? 'Generated reports are saved automatically into Kanakupillai/PDF Reports/ on your device.'
                      : 'Try clearing the month, year, or search filter.',
                  actionLabel: _reports.isEmpty
                      ? 'Create report'
                      : 'Reset filters',
                  onAction: () {
                    if (_reports.isEmpty) {
                      final GoRouter? router = GoRouter.maybeOf(context);
                      if (router != null) {
                        router.push('/reports');
                      } else {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const MonthlyReportScreen(),
                          ),
                        );
                      }
                    } else {
                      _searchController.clear();
                      setState(() {
                        _query = '';
                        _yearFilter = null;
                        _monthFilter = null;
                        _pageIndex = 0;
                      });
                    }
                  },
                ),
              )
            else ...<Widget>[
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Saved Reports (${filtered.length})',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: AppSpacing.x2),
                    for (
                      int i = 0;
                      i < pageSlice.items.length;
                      i++
                    ) ...<Widget>[
                      if (i > 0) const Divider(height: 1),
                      _SavedReportTile(
                        report: pageSlice.items[i],
                        monthLabel: pageSlice.items[i].month != null
                            ? '${_monthNames[pageSlice.items[i].month! - 1]} ${pageSlice.items[i].year}'
                            : '${pageSlice.items[i].year}',
                        onOpen: () => _openReport(pageSlice.items[i]),
                        onShare: () => _shareReport(pageSlice.items[i]),
                        onExport: () => _exportToDownloads(pageSlice.items[i]),
                        onDelete: () => _confirmDelete(pageSlice.items[i]),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.x3),
              AppPaginationBar(
                key: const Key('pdf-reports-pagination-bar'),
                previousKey: const Key('pdf-reports-prev-page-btn'),
                nextKey: const Key('pdf-reports-next-page-btn'),
                currentPage: pageSlice.pageIndex,
                totalPages: pageSlice.totalPages,
                totalItems: pageSlice.totalItems,
                pageSize: pageSlice.pageSize,
                startOrdinal: pageSlice.startOrdinal,
                endOrdinal: pageSlice.endOrdinal,
                onPageSelected: (int page) => setState(() => _pageIndex = page),
                onPageSizeChanged: (int size) => setState(() {
                  _pageSize = size;
                  _pageIndex = 0;
                }),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SavedReportTile extends StatelessWidget {
  const _SavedReportTile({
    required this.report,
    required this.monthLabel,
    required this.onOpen,
    required this.onShare,
    required this.onExport,
    required this.onDelete,
  });

  final SavedPdfReport report;
  final String monthLabel;
  final VoidCallback onOpen;
  final VoidCallback onShare;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.orangePillSurface,
                  borderRadius: BorderRadius.circular(AppRadius.tile - 4),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.picture_as_pdf_rounded,
                  color: colors.brandStart,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppSpacing.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      report.fileName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$monthLabel · ${report.formattedSize} · ${formatDate(report.createdAt)}',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.x2),
          Wrap(
            spacing: AppSpacing.x2,
            runSpacing: AppSpacing.x1,
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: onOpen,
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open'),
              ),
              OutlinedButton.icon(
                onPressed: onShare,
                icon: const Icon(Icons.share_outlined, size: 16),
                label: const Text('Share'),
              ),
              OutlinedButton.icon(
                onPressed: onExport,
                icon: const Icon(Icons.download_for_offline_outlined, size: 16),
                label: const Text('Export to Downloads'),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: colors.error),
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: const Text('Delete'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
