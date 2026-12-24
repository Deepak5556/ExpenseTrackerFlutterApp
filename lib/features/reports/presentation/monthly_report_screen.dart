import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/pdf_themes.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/finance_calculator.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/monthly_report_builder.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../services/pdf_report_service.dart';
import '../../../services/pdf_storage_service.dart';
import '../../../services/pdf_theme_image_service.dart';
import '../../data/expense_data_provider.dart';
import '../../settings/appearance_preferences_controller.dart';
import 'pdf_reports_screen.dart';

final Provider<PdfReportService> pdfReportServiceProvider =
    Provider<PdfReportService>((Ref ref) => PdfReportService());

final Provider<PdfStorageService> pdfStorageServiceProvider =
    Provider<PdfStorageService>((Ref ref) => PdfStorageService());

final Provider<PdfThemeImageService> pdfThemeImageServiceProvider =
    Provider<PdfThemeImageService>((Ref ref) => PdfThemeImageService());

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
  MonthlyReportType _reportType = MonthlyReportType.complete;
  bool _busy = false;
  SavedPdfReport? _lastSavedReport;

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
    final DateTime now = DateTime.now();
    _year = widget.initialYear ?? now.year;
    _month = widget.initialMonth ?? now.month;
  }

  Future<Uint8List?> _resolveActiveCustomImage(
    AppearancePreferencesState prefs,
  ) {
    return ref
        .read(pdfThemeImageServiceProvider)
        .resolveOptionalImageBytes(
          localPath: prefs.pdfCustomLocalImagePath,
          imageUrl: prefs.pdfCustomImageUrl,
        );
  }

  Future<void> _openPdfThemeDialog(
    BuildContext context,
    AppearancePreferencesState currentPrefs,
    String profileName,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _PdfThemeCustomizationDialog(
        initialThemeId: currentPrefs.pdfThemeId,
        initialImageUrl: currentPrefs.pdfCustomImageUrl,
        initialLocalImagePath: currentPrefs.pdfCustomLocalImagePath,
        profileName: profileName,
        imageService: ref.read(pdfThemeImageServiceProvider),
        reportService: ref.read(pdfReportServiceProvider),
        onApply:
            ({
              required String themeId,
              required String? imageUrl,
              required String? localImagePath,
            }) async {
              final AppearancePreferencesController ctrl = ref.read(
                appearancePreferencesProvider.notifier,
              );
              await ctrl.setPdfTheme(themeId);
              await ctrl.setPdfCustomImage(
                imageUrl: imageUrl,
                clearUrl: imageUrl == null || imageUrl.isEmpty,
                localImagePath: localImagePath,
                clearLocal: localImagePath == null || localImagePath.isEmpty,
              );
            },
      ),
    );
  }

  Future<void> _previewPdf(MonthlyReportData report) async {
    setState(() => _busy = true);
    try {
      final AppearancePreferencesState prefs = ref.read(
        appearancePreferencesProvider,
      );
      final Uint8List? imageBytes = await _resolveActiveCustomImage(prefs);
      final PdfReportService service = ref.read(pdfReportServiceProvider);
      final Uint8List bytes = await service.buildReportPdf(
        report,
        theme: prefs.resolvedPdfTheme,
        customImageBytes: imageBytes,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text('Preview · ${report.reportType.label}')),
            body: PdfPreview(
              build: (_) async => bytes,
              pdfFileName: PdfStorageService.canonicalFileName(
                year: report.year,
                month: report.month,
                reportType: report.reportType,
              ),
              canChangePageFormat: false,
              canChangeOrientation: false,
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        AppFeedback.showError(context, 'Could not generate preview: $error');
      }
    }
  }

  Future<void> _downloadPdf(MonthlyReportData report) async {
    final PdfStorageService storage = ref.read(pdfStorageServiceProvider);
    DuplicatePdfAction action = DuplicatePdfAction.rename;
    final bool exists = await storage.reportExists(
      year: report.year,
      month: report.month,
      reportType: report.reportType,
    );
    if (exists && mounted) {
      final DuplicatePdfAction? chosen = await showDialog<DuplicatePdfAction>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('Report Already Exists'),
          content: Text(
            '“${PdfStorageService.canonicalFileName(year: report.year, month: report.month, reportType: report.reportType)}” already exists in this year’s PDF Reports folder.',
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
      final AppearancePreferencesState prefs = ref.read(
        appearancePreferencesProvider,
      );
      final Uint8List? imageBytes = await _resolveActiveCustomImage(prefs);
      final Uint8List bytes = await ref
          .read(pdfReportServiceProvider)
          .buildReportPdf(
            report,
            theme: prefs.resolvedPdfTheme,
            customImageBytes: imageBytes,
          );
      final SavedPdfReport saved = await storage.saveReportPdf(
        bytes: bytes,
        year: report.year,
        month: report.month,
        reportType: report.reportType,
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
        AppFeedback.showError(context, 'Could not save PDF: $error');
      }
    }
  }

  Future<void> _sharePdf(MonthlyReportData report) async {
    setState(() => _busy = true);
    try {
      final AppearancePreferencesState prefs = ref.read(
        appearancePreferencesProvider,
      );
      final Uint8List? imageBytes = await _resolveActiveCustomImage(prefs);
      final PdfReportService reportService = ref.read(pdfReportServiceProvider);
      final Uint8List bytes = await reportService.buildReportPdf(
        report,
        theme: prefs.resolvedPdfTheme,
        customImageBytes: imageBytes,
      );
      final SavedPdfReport saved = await ref
          .read(pdfStorageServiceProvider)
          .saveReportPdf(
            bytes: bytes,
            year: report.year,
            month: report.month,
            reportType: report.reportType,
            onDuplicate: DuplicatePdfAction.rename,
          );
      if (!mounted) return;
      setState(() => _lastSavedReport = saved);
      await reportService.shareExistingPdfFile(
        saved.file.path,
        subject:
            'Kanakupillai Report - ${formatMonthLabel(DateTime(report.year, report.month, 1))}',
        text:
            'Kanakupillai ${report.reportType.label} (${report.profileName}).',
      );
      if (mounted) {
        setState(() => _busy = false);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        AppFeedback.showError(context, 'Could not share PDF: $error');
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
    final AppearancePreferencesState prefs = ref.watch(
      appearancePreferencesProvider,
    );
    final PdfThemeSpec activePdfTheme = prefs.resolvedPdfTheme;
    final List<int> years = FinanceCalculator.availableYears(data.transactions);
    if (!years.contains(_year)) {
      years.add(_year);
      years.sort((int a, int b) => b.compareTo(a));
    }

    final MonthlyReportData report = MonthlyReportBuilder.build(
      data: data,
      year: _year,
      month: _month,
      reportType: _reportType,
    );
    final s = report.financialSummary;
    final bool narrowScreen = MediaQuery.sizeOf(context).width < 360;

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
              if (value != null) {
                setState(() => _month = value);
              }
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
              if (value != null) {
                setState(() => _year = value);
              }
            },
    );

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        title: const Text('Monthly PDF Reports'),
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
                  title: 'Configure monthly report',
                  subtitle:
                      'Reports save locally into Kanakupillai/PDF Reports/$_year/.',
                  leading: Icon(
                    Icons.picture_as_pdf_outlined,
                    color: colors.brandStart,
                  ),
                ),
                const SizedBox(height: AppSpacing.x4),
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
                const SizedBox(height: AppSpacing.x3),
                DropdownButtonFormField<MonthlyReportType>(
                  key: const Key('report-type-selector'),
                  initialValue: _reportType,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Report type'),
                  items: <DropdownMenuItem<MonthlyReportType>>[
                    for (final MonthlyReportType type
                        in MonthlyReportType.values)
                      DropdownMenuItem<MonthlyReportType>(
                        value: type,
                        child: Text(
                          type.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (MonthlyReportType? value) {
                          if (value != null) {
                            setState(() => _reportType = value);
                          }
                        },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          SurfaceCard(
            key: const Key('pdf-theme-section'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SectionHeader(
                  title: 'PDF Theme',
                  subtitle: activePdfTheme.description,
                  leading: Icon(Icons.style_outlined, color: colors.brandStart),
                ),
                const SizedBox(height: AppSpacing.x3),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.x3),
                  decoration: BoxDecoration(
                    color: activePdfTheme.uiSurface,
                    borderRadius: BorderRadius.circular(AppRadius.tile),
                    border: Border.all(
                      color: activePdfTheme.uiPrimary.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: activePdfTheme.uiPrimary,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.description_outlined,
                              size: 18,
                              color: activePdfTheme.id == 'dark_premium'
                                  ? activePdfTheme.uiSecondary
                                  : Colors.white,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.x3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  activePdfTheme.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: activePdfTheme.id == 'dark_premium'
                                        ? Colors.white
                                        : const Color(0xFF1C1917),
                                  ),
                                ),
                                Text(
                                  prefs.hasCustomPdfImage
                                      ? 'Custom header logo attached'
                                      : 'Official Kanakupillai App Logo active',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: activePdfTheme.id == 'dark_premium'
                                        ? Colors.white70
                                        : const Color(0xFF57534E),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!narrowScreen) ...<Widget>[
                            const SizedBox(width: AppSpacing.x2),
                            FilledButton.tonal(
                              key: const Key('pdf-choose-theme-btn'),
                              onPressed: _busy
                                  ? null
                                  : () => _openPdfThemeDialog(
                                      context,
                                      prefs,
                                      report.profileName,
                                    ),
                              child: const Text('Customize'),
                            ),
                          ],
                        ],
                      ),
                      if (narrowScreen) ...<Widget>[
                        const SizedBox(height: AppSpacing.x2),
                        FilledButton.tonal(
                          key: const Key('pdf-choose-theme-btn'),
                          onPressed: _busy
                              ? null
                              : () => _openPdfThemeDialog(
                                  context,
                                  prefs,
                                  report.profileName,
                                ),
                          child: const Text('Customize PDF Theme'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SectionHeader(
                  title:
                      '${formatMonthLabel(DateTime(_year, _month, 1))} Overview',
                  subtitle: 'Profile: ${report.profileName}',
                  leading: Icon(
                    Icons.analytics_outlined,
                    color: colors.brandStart,
                  ),
                ),
                const SizedBox(height: AppSpacing.x3),
                Wrap(
                  spacing: AppSpacing.x2,
                  runSpacing: AppSpacing.x2,
                  children: <Widget>[
                    _SummaryChip(
                      label: 'Income',
                      value: formatMoney(
                        s.totalIncomeMinor,
                        currency: report.currency,
                      ),
                      color: colors.income,
                    ),
                    _SummaryChip(
                      label: 'Expenses',
                      value: formatMoney(
                        s.expensesMinor,
                        currency: report.currency,
                      ),
                      color: colors.brandStart,
                    ),
                    _SummaryChip(
                      label: 'Net balance',
                      value: formatMoney(
                        s.remainingBalanceMinor,
                        currency: report.currency,
                      ),
                      color: colors.textPrimary,
                    ),
                    _SummaryChip(
                      label: 'Savings rate',
                      value: '${s.savingsRatePercent}%',
                      color: colors.brandStart,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x3),
                if (report.transactions.isEmpty)
                  Text(
                    'No matching transactions recorded in ${formatMonthLabel(DateTime(_year, _month, 1))}. You can still preview or download the summary PDF.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.textSecondary),
                  )
                else
                  Text(
                    '${report.transactions.length} transaction${report.transactions.length == 1 ? '' : 's'} included · Highest category: ${report.highestExpenseCategory != null ? TextCapitalizer.label(report.highestExpenseCategory!.categoryName) : 'None'}',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.textSecondary),
                  ),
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
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('report-preview-btn'),
                        onPressed: _busy ? null : () => _previewPdf(report),
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        label: const Text('Preview'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.x2),
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('report-download-btn'),
                        onPressed: _busy ? null : () => _downloadPdf(report),
                        icon: _busy
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.save_alt_rounded, size: 18),
                        label: const Text('Save PDF'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x2),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('report-share-btn'),
                        onPressed: _busy ? null : () => _sharePdf(report),
                        icon: const Icon(Icons.share_outlined, size: 18),
                        label: const Text('Share PDF'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.x2),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('report-manage-saved-btn'),
                        onPressed: () => _openSavedReportsManager(context),
                        icon: const Icon(Icons.folder_outlined, size: 18),
                        label: const Text('PDF Reports'),
                      ),
                    ),
                  ],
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

class _PdfThemeCustomizationDialog extends StatefulWidget {
  const _PdfThemeCustomizationDialog({
    required this.initialThemeId,
    required this.initialImageUrl,
    required this.initialLocalImagePath,
    required this.profileName,
    required this.imageService,
    required this.reportService,
    required this.onApply,
  });

  final String initialThemeId;
  final String? initialImageUrl;
  final String? initialLocalImagePath;
  final String profileName;
  final PdfThemeImageService imageService;
  final PdfReportService reportService;
  final Future<void> Function({
    required String themeId,
    required String? imageUrl,
    required String? localImagePath,
  })
  onApply;

  @override
  State<_PdfThemeCustomizationDialog> createState() =>
      _PdfThemeCustomizationDialogState();
}

class _PdfThemeCustomizationDialogState
    extends State<_PdfThemeCustomizationDialog> {
  late String _selectedThemeId;
  late TextEditingController _urlController;
  String? _localImagePath;
  Uint8List? _previewImageBytes;
  String? _imageError;
  bool _loadingImage = false;
  bool _generatingPreview = false;

  @override
  void initState() {
    super.initState();
    _selectedThemeId = widget.initialThemeId;
    _localImagePath = widget.initialLocalImagePath;
    _urlController = TextEditingController(text: widget.initialImageUrl ?? '');
    Future<void>.microtask(_loadInitialPreview);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialPreview() async {
    final Uint8List? bytes = await widget.imageService
        .resolveOptionalImageBytes(
          localPath: _localImagePath,
          imageUrl: _urlController.text,
        );
    if (mounted && bytes != null) {
      setState(() => _previewImageBytes = bytes);
    }
  }

  Future<void> _validateAndPreviewUrl() async {
    final String raw = _urlController.text.trim();
    final String? err = PdfThemeImageService.validateImageUrl(raw);
    if (err != null) {
      setState(() {
        _imageError = err;
        _previewImageBytes = null;
      });
      return;
    }
    setState(() {
      _loadingImage = true;
      _imageError = null;
    });
    try {
      final Uint8List bytes = await widget.imageService.fetchAndValidateUrl(
        raw,
      );
      if (!mounted) return;
      setState(() {
        _previewImageBytes = bytes;
        _localImagePath = null;
        _loadingImage = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingImage = false;
        _previewImageBytes = null;
        _imageError = e.toString();
      });
    }
  }

  Future<void> _pickLocalImage() async {
    setState(() {
      _loadingImage = true;
      _imageError = null;
    });
    try {
      final String? pickedPath = await widget.imageService.pickLocalImage();
      if (!mounted) return;
      if (pickedPath == null) {
        setState(() => _loadingImage = false);
        return;
      }
      final Uint8List bytes = await widget.imageService.loadLocalImage(
        pickedPath,
      );
      if (!mounted) return;
      setState(() {
        _localImagePath = pickedPath;
        _urlController.clear();
        _previewImageBytes = bytes;
        _loadingImage = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingImage = false;
        _imageError = e.toString();
      });
    }
  }

  Future<void> _previewSamplePdf() async {
    setState(() => _generatingPreview = true);
    try {
      final PdfThemeSpec theme = PdfThemes.byId(_selectedThemeId);
      final Uint8List pdfBytes = await widget.reportService.buildThemeSamplePdf(
        theme,
        profileName: widget.profileName,
        customImageBytes: _previewImageBytes,
      );
      if (!mounted) return;
      setState(() => _generatingPreview = false);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text('${theme.name} Sample')),
            body: PdfPreview(
              build: (_) async => pdfBytes,
              canChangePageFormat: false,
              canChangeOrientation: false,
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _generatingPreview = false);
        AppFeedback.showError(context, 'Preview error: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    return AlertDialog(
      title: const Text('Customize PDF Theme'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final PdfThemeSpec theme in PdfThemes.all)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.x2),
                  child: InkWell(
                    key: Key('pdf-theme-card-${theme.id}'),
                    onTap: () => setState(() => _selectedThemeId = theme.id),
                    borderRadius: BorderRadius.circular(AppRadius.tile),
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacing.x2),
                      decoration: BoxDecoration(
                        color: theme.uiSurface,
                        borderRadius: BorderRadius.circular(AppRadius.tile),
                        border: Border.all(
                          color: _selectedThemeId == theme.id
                              ? colors.brandStart
                              : colors.border,
                          width: _selectedThemeId == theme.id ? 2 : 1,
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: <Color>[
                                  theme.uiPrimary,
                                  theme.uiSecondary,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.x2),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  theme.name,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: theme.id == 'dark_premium'
                                        ? Colors.white
                                        : const Color(0xFF1C1917),
                                  ),
                                ),
                                Text(
                                  theme.description,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: theme.id == 'dark_premium'
                                        ? Colors.white70
                                        : const Color(0xFF57534E),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_selectedThemeId == theme.id)
                            Icon(
                              Icons.check_circle_rounded,
                              color: colors.brandStart,
                              size: 20,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.x2),
              Text(
                'Header Logo (Official App Logo by Default)',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: AppSpacing.x1),
              Container(
                padding: const EdgeInsets.all(AppSpacing.x2),
                decoration: BoxDecoration(
                  color: colors.mutedSurface,
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: _previewImageBytes != null
                          ? Image.memory(
                              _previewImageBytes!,
                              width: 44,
                              height: 44,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => Image.asset(
                                'assets/logo/AppLogo.png',
                                width: 44,
                                height: 44,
                                fit: BoxFit.contain,
                              ),
                            )
                          : Image.asset(
                              'assets/logo/AppLogo.png',
                              width: 44,
                              height: 44,
                              fit: BoxFit.contain,
                            ),
                    ),
                    const SizedBox(width: AppSpacing.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            _previewImageBytes != null
                                ? 'Custom header logo'
                                : 'Official Kanakupillai App Logo',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            _previewImageBytes != null
                                ? 'Tap "Restore Default App Logo" to switch back.'
                                : 'Included automatically in every PDF header.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.x2),
              TextField(
                key: const Key('pdf-custom-image-url-field'),
                controller: _urlController,
                keyboardType: TextInputType.url,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Optional custom logo URL (https://...)',
                  hintText: 'https://example.com/logo.png',
                ),
              ),
              const SizedBox(height: AppSpacing.x2),
              Wrap(
                spacing: AppSpacing.x2,
                runSpacing: AppSpacing.x1,
                children: <Widget>[
                  OutlinedButton.icon(
                    key: const Key('pdf-validate-url-btn'),
                    onPressed: _loadingImage ? null : _validateAndPreviewUrl,
                    icon: const Icon(Icons.image_search_outlined, size: 16),
                    label: Text(_loadingImage ? 'Loading…' : 'Preview URL'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('pdf-pick-local-image-btn'),
                    onPressed: _loadingImage ? null : _pickLocalImage,
                    icon: const Icon(Icons.photo_library_outlined, size: 16),
                    label: const Text('Local Image'),
                  ),
                  if (_previewImageBytes != null ||
                      _urlController.text.isNotEmpty ||
                      _localImagePath != null)
                    TextButton.icon(
                      key: const Key('pdf-restore-default-logo-btn'),
                      onPressed: () => setState(() {
                        _urlController.clear();
                        _localImagePath = null;
                        _previewImageBytes = null;
                        _imageError = null;
                      }),
                      icon: const Icon(Icons.restart_alt_rounded, size: 16),
                      label: const Text('Restore Default App Logo'),
                    ),
                ],
              ),
              if (_imageError != null) ...<Widget>[
                const SizedBox(height: AppSpacing.x2),
                Text(
                  _imageError!,
                  key: const Key('pdf-image-error-text'),
                  style: TextStyle(color: colors.error, fontSize: 12),
                ),
              ],
              const SizedBox(height: AppSpacing.x2),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('pdf-restore-default-theme-btn'),
                  onPressed: () => setState(() {
                    _selectedThemeId = PdfThemes.defaultId;
                    _urlController.clear();
                    _localImagePath = null;
                    _previewImageBytes = null;
                    _imageError = null;
                  }),
                  icon: const Icon(Icons.restart_alt_rounded, size: 16),
                  label: const Text('Restore Default Theme'),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('pdf-theme-cancel-btn'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        OutlinedButton.icon(
          key: const Key('pdf-theme-preview-btn'),
          onPressed: _generatingPreview ? null : _previewSamplePdf,
          icon: const Icon(Icons.visibility_outlined, size: 16),
          label: const Text('Preview'),
        ),
        FilledButton(
          key: const Key('pdf-theme-apply-btn'),
          onPressed: () async {
            final String typedUrl = _urlController.text.trim();
            if (typedUrl.isNotEmpty) {
              final String? err = PdfThemeImageService.validateImageUrl(
                typedUrl,
              );
              if (err != null) {
                setState(() => _imageError = err);
                return;
              }
            }
            await widget.onApply(
              themeId: _selectedThemeId,
              imageUrl: typedUrl.isNotEmpty ? typedUrl : null,
              localImagePath: _localImagePath,
            );
            if (context.mounted) {
              Navigator.of(context).pop();
              AppFeedback.showSuccess(
                context,
                'Applied ${PdfThemes.byId(_selectedThemeId).name} PDF theme',
              );
            }
          },
          child: const Text('Apply Theme'),
        ),
      ],
    );
  }
}
