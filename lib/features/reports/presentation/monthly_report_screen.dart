import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/finance_calculator.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../models/expense_category.dart';
import '../../../models/expense_transaction.dart';
import '../../../models/person_model.dart';
import '../../../services/pdf_storage_service.dart';
import '../../../services/single_page_pdf_service.dart';
import '../../data/expense_data_provider.dart';
import 'pdf_reports_screen.dart';

final Provider<SinglePagePdfService> singlePagePdfServiceProvider =
    Provider<SinglePagePdfService>((Ref ref) {
      final SinglePagePdfService service = SinglePagePdfService();
      ref.onDispose(() {
        unawaited(service.cleanupTempArtifacts());
      });
      return service;
    });

final Provider<PdfStorageService> pdfStorageServiceProvider =
    Provider<PdfStorageService>((Ref ref) => PdfStorageService());

class MonthlyReportScreen extends ConsumerStatefulWidget {
  const MonthlyReportScreen({this.initialYear, this.initialMonth, super.key});

  final int? initialYear;
  final int? initialMonth;

  @override
  ConsumerState<MonthlyReportScreen> createState() =>
      _MonthlyReportScreenState();
}

class _MonthlyReportScreenState extends ConsumerState<MonthlyReportScreen> {
  late int _year;
  late int _month;
  PdfSummaryPeriod _period = PdfSummaryPeriod.selectMonthYear;
  DateTime? _customStartDate;
  DateTime? _customEndDate;
  String? _dateRangeError;
  bool _busy = false;
  SavedPdfReport? _lastSavedReport;

  // Lightweight memoization so repeated builds (e.g. animations / keyboard)
  // do not recompute financial summaries unless inputs change.
  List<ExpenseTransaction>? _memoTx;
  List<ExpenseCategory>? _memoCats;
  List<PersonModel>? _memoPeople;
  String? _memoCurrency;
  String? _memoProfileName;
  PdfSummaryPeriod? _memoPeriod;
  int? _memoYear;
  int? _memoMonth;
  DateTime? _memoCustomStart;
  DateTime? _memoCustomEnd;
  SinglePagePdfData? _memoData;

  static const List<String> _monthNames = SinglePagePdfService.monthNames;

  @override
  void initState() {
    super.initState();
    final DateTime now = DateTime.now();
    _year = widget.initialYear ?? now.year;
    _month = widget.initialMonth ?? now.month;
    _customStartDate = DateTime(_year, _month, 1);
    _customEndDate = DateTime(_year, _month + 1, 0);
  }

  SinglePagePdfData _resolvePreparedData(ExpenseDataState data) {
    final String resolvedProfile = SinglePagePdfService.resolveProfileName(
      data,
    );
    final bool cacheHit =
        _memoData != null &&
        identical(_memoTx, data.transactions) &&
        identical(_memoCats, data.categories) &&
        identical(_memoPeople, data.people) &&
        _memoCurrency == data.currency &&
        _memoProfileName == resolvedProfile &&
        _memoPeriod == _period &&
        _memoYear == _year &&
        _memoMonth == _month &&
        _memoCustomStart == _customStartDate &&
        _memoCustomEnd == _customEndDate;
    if (cacheHit) return _memoData!;

    final SinglePagePdfData computed = SinglePagePdfService.prepare(
      data: data,
      period: _period,
      selectedYear: _year,
      selectedMonth: _month,
      customStartDate: _customStartDate,
      customEndDate: _customEndDate,
    );
    _memoTx = data.transactions;
    _memoCats = data.categories;
    _memoPeople = data.people;
    _memoCurrency = data.currency;
    _memoProfileName = resolvedProfile;
    _memoPeriod = _period;
    _memoYear = _year;
    _memoMonth = _month;
    _memoCustomStart = _customStartDate;
    _memoCustomEnd = _customEndDate;
    _memoData = computed;
    return computed;
  }

  void _validateCustomDates() {
    if (_period != PdfSummaryPeriod.customRange) {
      _dateRangeError = null;
      return;
    }
    if (_customStartDate != null &&
        _customEndDate != null &&
        _customStartDate!.isAfter(_customEndDate!)) {
      _dateRangeError = 'Start date cannot be after end date.';
    } else {
      _dateRangeError = null;
    }
  }

  Future<void> _pickCustomDate({required bool isStart}) async {
    if (_busy) return;
    final DateTime fallback = isStart
        ? (_customStartDate ?? DateTime.now())
        : (_customEndDate ?? DateTime.now());
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: fallback,
      firstDate: DateTime(2015, 1, 1),
      lastDate: DateTime(DateTime.now().year + 5, 12, 31),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final DateTime normalized = DateTime(
        picked.year,
        picked.month,
        picked.day,
      );
      if (isStart) {
        _customStartDate = normalized;
      } else {
        _customEndDate = normalized;
      }
      _validateCustomDates();
    });
  }

  Future<void> _previewPdf(SinglePagePdfData summaryData) async {
    if (_busy) return;
    if (_dateRangeError != null) {
      AppFeedback.showError(context, _dateRangeError!);
      return;
    }
    setState(() => _busy = true);
    try {
      final bytes = await ref
          .read(singlePagePdfServiceProvider)
          .buildFinancialReportPdf(summaryData);
      if (!mounted) return;
      setState(() => _busy = false);
      final String fileName = SinglePagePdfService.canonicalFileName(
        summaryData,
      );
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text('Preview · ${summaryData.range.label}')),
            body: PdfPreview(
              build: (_) async => bytes,
              pdfFileName: fileName,
              canChangePageFormat: false,
              canChangeOrientation: false,
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        AppFeedback.showUserError(
          context,
          error,
          fallbackMessage: 'Could not generate PDF preview. Please try again.',
        );
      }
    }
  }

  Future<void> _downloadPdf(SinglePagePdfData summaryData) async {
    if (_busy) return;
    if (_dateRangeError != null) {
      AppFeedback.showError(context, _dateRangeError!);
      return;
    }
    final PdfStorageService storage = ref.read(pdfStorageServiceProvider);
    final String fileName = SinglePagePdfService.canonicalFileName(summaryData);

    DuplicatePdfAction action = DuplicatePdfAction.rename;
    final bool exists = await storage.reportExists(
      year: summaryData.storageYear,
      month: summaryData.storageMonth,
      customFileName: fileName,
    );
    if (exists && mounted) {
      final DuplicatePdfAction? chosen = await showDialog<DuplicatePdfAction>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('Report Already Exists'),
          content: Text(
            '“$fileName” already exists in your Kanakupillai/PDF Reports/${summaryData.storageYear} folder.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(DuplicatePdfAction.replace),
              child: const Text('Replace Existing'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(DuplicatePdfAction.rename),
              child: const Text('Save New Copy'),
            ),
          ],
        ),
      );
      if (chosen == null || !mounted) return;
      action = chosen;
    }

    setState(() => _busy = true);
    try {
      final bytes = await ref
          .read(singlePagePdfServiceProvider)
          .buildFinancialReportPdf(summaryData);
      final SavedPdfReport saved = await storage.saveReportPdf(
        bytes: bytes,
        year: summaryData.storageYear,
        month: summaryData.storageMonth,
        customFileName: fileName,
        onDuplicate: action,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _lastSavedReport = saved;
      });
      AppFeedback.showSuccess(
        context,
        'Saved ${saved.fileName} to Kanakupillai/PDF Reports/${saved.year}',
      );
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        AppFeedback.showUserError(
          context,
          error,
          fallbackMessage: 'Could not save the PDF report. Please try again.',
        );
      }
    }
  }

  Future<void> _sharePdf(SinglePagePdfData summaryData) async {
    if (_busy) return;
    if (_dateRangeError != null) {
      AppFeedback.showError(context, _dateRangeError!);
      return;
    }
    setState(() => _busy = true);
    try {
      final SinglePagePdfService pdfService = ref.read(
        singlePagePdfServiceProvider,
      );
      final PdfStorageService storage = ref.read(pdfStorageServiceProvider);
      final bytes = await pdfService.buildFinancialReportPdf(summaryData);
      final String fileName = SinglePagePdfService.canonicalFileName(
        summaryData,
      );
      final SavedPdfReport saved = await storage.saveReportPdf(
        bytes: bytes,
        year: summaryData.storageYear,
        month: summaryData.storageMonth,
        customFileName: fileName,
        onDuplicate: DuplicatePdfAction.rename,
      );
      if (!mounted) return;
      setState(() => _lastSavedReport = saved);
      await pdfService.shareExistingFile(
        saved.file.path,
        mimeType: 'application/pdf',
        subject: 'Kanakupillai Expense Report - ${summaryData.range.label}',
        text:
            'Kanakupillai Expense & Financial Analysis Report (${summaryData.profileName}).',
      );
      if (mounted) {
        setState(() => _busy = false);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        AppFeedback.showUserError(
          context,
          error,
          fallbackMessage: 'Could not share the PDF report. Please try again.',
        );
      }
    }
  }

  Future<void> _exportCsv(SinglePagePdfData summaryData) async {
    if (_busy || _dateRangeError != null) return;
    setState(() => _busy = true);
    try {
      final SinglePagePdfService pdfService = ref.read(
        singlePagePdfServiceProvider,
      );
      final File csvFile = await pdfService.saveTransactionsCsvToTemp(
        summaryData,
      );
      await pdfService.shareExistingFile(
        csvFile.path,
        mimeType: 'text/csv',
        subject: 'Kanakupillai Transactions CSV - ${summaryData.range.label}',
        text:
            'Complete transaction export (${summaryData.totalTransactions} records).',
      );
      if (mounted) setState(() => _busy = false);
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        AppFeedback.showUserError(
          context,
          error,
          fallbackMessage: 'Could not export the CSV file. Please try again.',
        );
      }
    }
  }

  void _openSavedReportsManager(BuildContext context) {
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/pdf-reports');
    } else {
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const PdfReportsScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final List<int> years = FinanceCalculator.availableYears(data.transactions);
    if (!years.contains(_year)) {
      years.add(_year);
      years.sort((int a, int b) => b.compareTo(a));
    }

    final SinglePagePdfData summaryData = _resolvePreparedData(data);
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final bool stackActionButtons =
        MediaQuery.sizeOf(context).width < 360 || textScale >= 1.35;
    final bool narrowScreen =
        MediaQuery.sizeOf(context).width < 360 || textScale >= 1.45;
    final bool hasError = _dateRangeError != null;
    final String previewFileName = SinglePagePdfService.canonicalFileName(
      summaryData,
    );

    final Widget monthDropdown = DropdownButtonFormField<int>(
      key: const Key('report-month-selector'),
      initialValue: _month,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Month'),
      items: <DropdownMenuItem<int>>[
        for (int m = 1; m <= 12; m++)
          DropdownMenuItem<int>(
            value: m,
            child: Text(
              _monthNames[m - 1],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: _busy
          ? null
          : (int? value) {
              if (value != null) setState(() => _month = value);
            },
    );

    final Widget yearDropdown = DropdownButtonFormField<int>(
      key: const Key('report-year-selector'),
      initialValue: _year,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Year'),
      items: <DropdownMenuItem<int>>[
        for (final int y in years)
          DropdownMenuItem<int>(
            value: y,
            child: Text('$y', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: _busy
          ? null
          : (int? value) {
              if (value != null) setState(() => _year = value);
            },
    );

    final Widget previewBtn = OutlinedButton.icon(
      key: const Key('report-preview-btn'),
      onPressed: (_busy || hasError) ? null : () => _previewPdf(summaryData),
      icon: const Icon(Icons.visibility_outlined, size: 18),
      label: const Text('Preview PDF'),
    );

    final Widget downloadBtn = FilledButton.icon(
      key: const Key('report-download-btn'),
      onPressed: (_busy || hasError) ? null : () => _downloadPdf(summaryData),
      icon: _busy
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(Icons.save_alt_rounded, size: 18),
      label: const Text('Download PDF'),
    );

    final Widget shareBtn = OutlinedButton.icon(
      key: const Key('report-share-btn'),
      onPressed: (_busy || hasError) ? null : () => _sharePdf(summaryData),
      icon: const Icon(Icons.share_outlined, size: 18),
      label: const Text('Share PDF'),
    );

    final Widget savedBtn = OutlinedButton.icon(
      key: const Key('report-manage-saved-btn'),
      onPressed: () => _openSavedReportsManager(context),
      icon: const Icon(Icons.folder_outlined, size: 18),
      label: const Text('PDF Reports'),
    );

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        title: const Text('Export PDF'),
        actions: <Widget>[
          TextButton.icon(
            key: const Key('report-open-saved-btn'),
            onPressed: () => _openSavedReportsManager(context),
            icon: const Icon(Icons.folder_copy_outlined, size: 18),
            label: const Text('Saved'),
          ),
        ],
      ),
      body: ResponsiveListView(
        children: <Widget>[
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SectionHeader(
                  title: 'Export Financial Summary PDF',
                  subtitle: 'Multi-page red-orange A4 expense report with all matching transactions.',
                  leading: Icon(
                    Icons.picture_as_pdf_rounded,
                    color: colors.brandStart,
                  ),
                ),
                const SizedBox(height: AppSpacing.x3),
                DropdownButtonFormField<PdfSummaryPeriod>(
                  key: const Key('report-period-selector'),
                  initialValue: _period,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Reporting period',
                  ),
                  items: <DropdownMenuItem<PdfSummaryPeriod>>[
                    for (final PdfSummaryPeriod period
                        in PdfSummaryPeriod.values)
                      DropdownMenuItem<PdfSummaryPeriod>(
                        value: period,
                        child: Text(
                          period.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (PdfSummaryPeriod? value) {
                          if (value != null) {
                            setState(() {
                              _period = value;
                              _validateCustomDates();
                            });
                          }
                        },
                ),
                if (_period == PdfSummaryPeriod.selectMonthYear) ...<Widget>[
                  const SizedBox(height: AppSpacing.x3),
                  if (narrowScreen) ...<Widget>[
                    monthDropdown,
                    const SizedBox(height: AppSpacing.x3),
                    yearDropdown,
                  ] else
                    Row(
                      children: <Widget>[
                        Expanded(flex: 3, child: monthDropdown),
                        const SizedBox(width: AppSpacing.x2),
                        Expanded(flex: 2, child: yearDropdown),
                      ],
                    ),
                ] else if (_period == PdfSummaryPeriod.customRange) ...<Widget>[
                  const SizedBox(height: AppSpacing.x3),
                  if (narrowScreen) ...<Widget>[
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const Key('report-custom-start-btn'),
                        onPressed: _busy
                            ? null
                            : () => _pickCustomDate(isStart: true),
                        icon: const Icon(AppIcons.calendar, size: 16),
                        label: Text(
                          _customStartDate == null
                              ? 'Start Date'
                              : formatDate(_customStartDate!),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.x2),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const Key('report-custom-end-btn'),
                        onPressed: _busy
                            ? null
                            : () => _pickCustomDate(isStart: false),
                        icon: const Icon(AppIcons.calendar, size: 16),
                        label: Text(
                          _customEndDate == null
                              ? 'End Date'
                              : formatDate(_customEndDate!),
                        ),
                      ),
                    ),
                  ] else
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('report-custom-start-btn'),
                            onPressed: _busy
                                ? null
                                : () => _pickCustomDate(isStart: true),
                            icon: const Icon(AppIcons.calendar, size: 16),
                            label: Text(
                              _customStartDate == null
                                  ? 'Start Date'
                                  : formatDate(_customStartDate!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.x2),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('report-custom-end-btn'),
                            onPressed: _busy
                                ? null
                                : () => _pickCustomDate(isStart: false),
                            icon: const Icon(AppIcons.calendar, size: 16),
                            label: Text(
                              _customEndDate == null
                                  ? 'End Date'
                                  : formatDate(_customEndDate!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (_dateRangeError != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.x2),
                    Text(
                      _dateRangeError!,
                      key: const Key('report-date-range-error'),
                      style: TextStyle(
                        color: colors.error,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          SurfaceCard(
            key: const Key('report-preview-summary-card'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SectionHeader(
                  title: summaryData.range.label,
                  subtitle: 'Profile: ${summaryData.profileName}',
                  leading: Icon(AppIcons.analytics, color: colors.brandStart),
                ),
                const SizedBox(height: AppSpacing.x2),
                Text(
                  '${summaryData.totalTransactions} transaction${summaryData.totalTransactions == 1 ? '' : 's'} '
                  '(${summaryData.incomeCount} income · ${summaryData.expenseCount} expense)',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: colors.textSecondary),
                ),
                const SizedBox(height: AppSpacing.x3),
                Wrap(
                  spacing: AppSpacing.x2,
                  runSpacing: AppSpacing.x2,
                  children: <Widget>[
                    _SummaryChip(
                      label: 'Total Income',
                      value: formatMoney(
                        summaryData.totalIncomeMinor,
                        currency: summaryData.currency,
                      ),
                      color: colors.income,
                    ),
                    _SummaryChip(
                      label: 'Total Expenses',
                      value: formatMoney(
                        summaryData.totalExpensesMinor,
                        currency: summaryData.currency,
                      ),
                      color: colors.brandStart,
                    ),
                    _SummaryChip(
                      label: 'Total Savings',
                      value: formatMoney(
                        summaryData.totalSavingsMinor,
                        currency: summaryData.currency,
                      ),
                      color: summaryData.totalSavingsMinor >= 0
                          ? colors.income
                          : colors.error,
                    ),
                    _SummaryChip(
                      label: 'Total Transactions',
                      value: '${summaryData.totalTransactions}',
                      color: colors.textPrimary,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x3),
                Text(
                  'PDF file: $previewFileName · Includes all ${summaryData.expenseCount} expenses',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: colors.textSecondary),
                ),
                if (summaryData.totalTransactions > 0) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  TextButton.icon(
                    key: const Key('report-export-csv-btn'),
                    onPressed: _busy ? null : () => _exportCsv(summaryData),
                    icon: const Icon(Icons.table_view_rounded, size: 16),
                    label: const Text('Export Complete Transactions CSV'),
                  ),
                ],
                if (_lastSavedReport != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  Text(
                    'Saved: ${_lastSavedReport!.fileName} (${_lastSavedReport!.formattedSize})',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: colors.income),
                  ),
                ],
                const SizedBox(height: AppSpacing.x4),
                if (stackActionButtons) ...<Widget>[
                  SizedBox(width: double.infinity, child: previewBtn),
                  const SizedBox(height: AppSpacing.x2),
                  SizedBox(width: double.infinity, child: downloadBtn),
                  const SizedBox(height: AppSpacing.x2),
                  SizedBox(width: double.infinity, child: shareBtn),
                  const SizedBox(height: AppSpacing.x2),
                  SizedBox(width: double.infinity, child: savedBtn),
                ] else ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(child: previewBtn),
                      const SizedBox(width: AppSpacing.x2),
                      Expanded(child: downloadBtn),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.x2),
                  Row(
                    children: <Widget>[
                      Expanded(child: shareBtn),
                      const SizedBox(width: AppSpacing.x2),
                      Expanded(child: savedBtn),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpacing.x2),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const Key('report-cancel-btn'),
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).maybePop(),
                    child: const Text('Cancel'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.x3,
        vertical: AppSpacing.x2,
      ),
      decoration: BoxDecoration(
        color: colors.mutedSurface,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: colors.labels),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
