import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../core/theme/pdf_themes.dart';
import '../core/utils/date_formatters.dart';
import '../core/utils/finance_calculator.dart';
import '../core/utils/financial_summary.dart';
import '../core/utils/money_formatter.dart';
import '../core/utils/monthly_report_builder.dart';
import '../core/utils/text_capitalizer.dart';
import '../models/expense_transaction.dart';

class PdfReportService {
  pw.Font? _cachedRegularFont;
  Uint8List? _cachedDefaultLogoBytes;

  Future<pw.ThemeData?> _loadTheme() async {
    try {
      _cachedRegularFont ??= pw.Font.ttf(
        await rootBundle.load('assets/fonts/Inter-Variable.ttf'),
      );
      return pw.ThemeData.withFont(
        base: _cachedRegularFont!,
        bold: _cachedRegularFont!,
        italic: _cachedRegularFont!,
        boldItalic: _cachedRegularFont!,
      );
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _loadDefaultLogoBytes() async {
    if (_cachedDefaultLogoBytes != null) return _cachedDefaultLogoBytes;
    try {
      final ByteData data = await rootBundle.load('assets/logo/AppLogo.png');
      _cachedDefaultLogoBytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      return _cachedDefaultLogoBytes;
    } catch (_) {
      return null;
    }
  }

  /// Formats monetary values safely for the PDF font (switching `₹` to `INR `
  /// only when falling back to standard Type1 Helvetica in test environments).
  String _pdfMoney(
    int minor, {
    required String currency,
    required bool hasUnicodeFont,
  }) {
    final String formatted = formatMoney(minor, currency: currency);
    if (hasUnicodeFont) return formatted;
    return formatted.replaceAll('₹', 'INR ');
  }

  String _monthYearLabel(MonthlyReportData report) =>
      formatMonthLabel(DateTime(report.year, report.month, 1));

  String suggestedFileName(MonthlyReportData report) {
    const List<String> monthNames = <String>[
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
    final String monthName = (report.month >= 1 && report.month <= 12)
        ? monthNames[report.month - 1]
        : 'Month_${report.month}';
    if (report.reportType == MonthlyReportType.complete) {
      return 'Expense_Report_${report.year}_$monthName.pdf';
    }
    return 'Expense_Report_${report.year}_${monthName}_${report.reportType.fileSlug}.pdf';
  }

  /// Generates a fast, clean 1-page sample report preview using sample placeholder data
  /// (never reading or exporting user financial records just for theme preview).
  Future<Uint8List> buildThemeSamplePdf(
    PdfThemeSpec pdfTheme, {
    String profileName = 'Kanakupillai User',
    Uint8List? customImageBytes,
  }) async {
    final MonthlyReportData sample = MonthlyReportData(
      year: 2026,
      month: 11,
      reportType: MonthlyReportType.complete,
      profileName: profileName.trim().isNotEmpty
          ? profileName.trim()
          : 'Kanakupillai User',
      currency: 'INR',
      generatedAt: DateTime(2026, 11, 25, 10, 30),
      financialSummary: const MonthlyFinancialSummary(
        expensesMinor: 915000,
        expenseCount: 3,
        effectiveSalaryMinor: 5000000,
        loggedSalaryMinor: 5000000,
        extraIncomeMinor: 0,
        totalIncomeMinor: 5000000,
        remainingBalanceMinor: 4085000,
        savingsRatePercent: 82,
        salaryOverriddenByTransaction: true,
      ),
      budgetProgress: const BudgetGoalProgress(
        budgetMinor: 2000000,
        spentMinor: 915000,
        ratio: 0.4575,
        level: BudgetThresholdLevel.normal,
      ),
      expenseCategories: const <CategorySpendSummary>[
        CategorySpendSummary(
          categoryId: 'food',
          categoryName: 'Food & Dining',
          amountMinor: 420000,
          transactionCount: 1,
          sharePercent: 45.9,
        ),
        CategorySpendSummary(
          categoryId: 'groceries',
          categoryName: 'Groceries',
          amountMinor: 310000,
          transactionCount: 1,
          sharePercent: 33.9,
        ),
        CategorySpendSummary(
          categoryId: 'transport',
          categoryName: 'Transport',
          amountMinor: 185000,
          transactionCount: 1,
          sharePercent: 20.2,
        ),
      ],
      incomeCategories: const <CategorySpendSummary>[
        CategorySpendSummary(
          categoryId: 'salary',
          categoryName: 'Monthly Salary',
          amountMinor: 5000000,
          transactionCount: 1,
          sharePercent: 100,
        ),
      ],
      incomeSources: const <CategorySpendSummary>[
        CategorySpendSummary(
          categoryId: 'salary',
          categoryName: 'Salary',
          amountMinor: 4200000,
          transactionCount: 1,
          sharePercent: 84,
        ),
        CategorySpendSummary(
          categoryId: 'freelance',
          categoryName: 'Client',
          amountMinor: 800000,
          transactionCount: 1,
          sharePercent: 16,
        ),
      ],
      yearlyTrend: const <MonthlyPdfTrendPoint>[
        MonthlyPdfTrendPoint(
          month: 7,
          incomeMinor: 4500000,
          expensesMinor: 1900000,
          balanceMinor: 2600000,
          savingsRatePercent: 58,
        ),
        MonthlyPdfTrendPoint(
          month: 8,
          incomeMinor: 4800000,
          expensesMinor: 2100000,
          balanceMinor: 2700000,
          savingsRatePercent: 56,
        ),
        MonthlyPdfTrendPoint(
          month: 9,
          incomeMinor: 4700000,
          expensesMinor: 1650000,
          balanceMinor: 3050000,
          savingsRatePercent: 65,
        ),
        MonthlyPdfTrendPoint(
          month: 10,
          incomeMinor: 4900000,
          expensesMinor: 1400000,
          balanceMinor: 3500000,
          savingsRatePercent: 71,
        ),
        MonthlyPdfTrendPoint(
          month: 11,
          incomeMinor: 5000000,
          expensesMinor: 915000,
          balanceMinor: 4085000,
          savingsRatePercent: 82,
        ),
      ],
      previousMonthExpensesMinor: 1400000,
      transactions: <ExpenseTransaction>[
        ExpenseTransaction(
          id: 'sample-1',
          type: TransactionType.expense,
          title: 'Weekly Groceries',
          amountMinor: 310000,
          categoryId: 'groceries',
          categoryName: 'Groceries',
          occurredAt: DateTime(2026, 11, 18),
        ),
        ExpenseTransaction(
          id: 'sample-2',
          type: TransactionType.expense,
          title: 'Team Lunch',
          amountMinor: 420000,
          categoryId: 'food',
          categoryName: 'Food & Dining',
          occurredAt: DateTime(2026, 11, 12),
        ),
        ExpenseTransaction(
          id: 'sample-3',
          type: TransactionType.expense,
          title: 'Metro Pass',
          amountMinor: 185000,
          categoryId: 'transport',
          categoryName: 'Transport',
          occurredAt: DateTime(2026, 11, 4),
        ),
      ],
      highestExpenseCategory: const CategorySpendSummary(
        categoryId: 'food',
        categoryName: 'Food & Dining',
        amountMinor: 420000,
        transactionCount: 1,
        sharePercent: 45.9,
      ),
      mostUsedCategory: const CategorySpendSummary(
        categoryId: 'food',
        categoryName: 'Food & Dining',
        amountMinor: 420000,
        transactionCount: 1,
        sharePercent: 45.9,
      ),
      totalTransactionCount: 4,
    );

    return buildReportPdf(
      sample,
      theme: pdfTheme,
      customImageBytes: customImageBytes,
    );
  }

  Future<Uint8List> buildReportPdf(
    MonthlyReportData report, {
    PdfThemeSpec? theme,
    Uint8List? customImageBytes,
  }) async {
    final PdfThemeSpec pdfTheme = theme ?? PdfThemes.byId(PdfThemes.defaultId);
    final pw.ThemeData? customFontTheme = await _loadTheme();
    final bool hasUnicodeFont = customFontTheme != null;
    final pw.Document doc = pw.Document(
      title: 'Kanakupillai - ${_monthYearLabel(report)}',
      author: report.profileName,
      creator: 'Kanakupillai Expense Tracker',
      theme: customFontTheme,
    );

    pw.MemoryImage? decodedLogoImage;
    bool isCustomLogo = false;
    if (customImageBytes != null && customImageBytes.isNotEmpty) {
      try {
        decodedLogoImage = pw.MemoryImage(customImageBytes);
        isCustomLogo = true;
      } catch (_) {
        decodedLogoImage = null;
      }
    }
    if (decodedLogoImage == null) {
      final Uint8List? defaultLogoBytes = await _loadDefaultLogoBytes();
      if (defaultLogoBytes != null && defaultLogoBytes.isNotEmpty) {
        try {
          decodedLogoImage = pw.MemoryImage(defaultLogoBytes);
        } catch (_) {
          decodedLogoImage = null;
        }
      }
    }

    String fmtMoney(int minor) => _pdfMoney(
      minor,
      currency: report.currency,
      hasUnicodeFont: hasUnicodeFont,
    );

    final String monthYear = _monthYearLabel(report);
    final String generatedLabel =
        '${formatDate(report.generatedAt)} at ${formatTime24h(report.generatedAt)}';

    doc.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 32),
          buildBackground: (_) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Container(color: pdfTheme.pageBg),
          ),
        ),
        header: (pw.Context ctx) {
          if (ctx.pageNumber == 1) return pw.SizedBox.shrink();
          return pw.Container(
            padding: const pw.EdgeInsets.only(bottom: 8),
            margin: const pw.EdgeInsets.only(bottom: 10),
            decoration: pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: pdfTheme.dividerColor, width: 0.7),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: <pw.Widget>[
                pw.Text(
                  'KANAKUPILLAI · ${report.reportType.label}',
                  style: pw.TextStyle(
                    fontSize: 9,
                    color: pdfTheme.textSecondary,
                  ),
                ),
                pw.Text(
                  '$monthYear · ${report.profileName}',
                  style: pw.TextStyle(
                    fontSize: 9,
                    color: pdfTheme.textSecondary,
                  ),
                ),
              ],
            ),
          );
        },
        footer: (pw.Context ctx) => pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: pw.BoxDecoration(
            color: pdfTheme.footerBg,
            border: pw.Border(
              top: pw.BorderSide(color: pdfTheme.dividerColor, width: 0.7),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Text(
                'Kanakupillai Expense Tracker · Theme: ${pdfTheme.name}',
                style: pw.TextStyle(fontSize: 8.5, color: pdfTheme.footerText),
              ),
              pw.Text(
                'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: pw.TextStyle(fontSize: 8.5, color: pdfTheme.footerText),
              ),
            ],
          ),
        ),
        build: (pw.Context ctx) => <pw.Widget>[
          _buildCoverHeader(
            report: report,
            theme: pdfTheme,
            monthYear: monthYear,
            generatedLabel: generatedLabel,
            logoImage: decodedLogoImage,
            isCustomLogo: isCustomLogo,
          ),
          pw.SizedBox(height: 14),
          _buildSectionTitle('Monthly Financial Summary', pdfTheme),
          pw.SizedBox(height: 8),
          _buildOverviewGrid(
            report: report,
            theme: pdfTheme,
            fmtMoney: fmtMoney,
          ),
          pw.SizedBox(height: 10),
          _buildMonthlyBalanceOverviewBar(
            report: report,
            theme: pdfTheme,
            fmtMoney: fmtMoney,
          ),
          if (report.budgetProgress.budgetMinor > 0) ...<pw.Widget>[
            pw.SizedBox(height: 10),
            _buildSavingsAndBudgetGoalCard(
              report: report,
              theme: pdfTheme,
              fmtMoney: fmtMoney,
            ),
          ],
          pw.SizedBox(height: 16),
          _buildSectionTitle('Spending Breakdown & Monthly Trends', pdfTheme),
          pw.SizedBox(height: 8),
          if (report.includesExpenses) ...<pw.Widget>[
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Expanded(
                  child: _buildCategoryPieCard(
                    items: report.expenseCategories,
                    theme: pdfTheme,
                    fmtMoney: fmtMoney,
                  ),
                ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  child: _buildCategoryComparisonCard(
                    items: report.expenseCategories,
                    theme: pdfTheme,
                    fmtMoney: fmtMoney,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 10),
          ],
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Expanded(
                child: _buildMonthlyIncomeExpenseBarCard(
                  points: report.yearlyTrend,
                  theme: pdfTheme,
                  fmtMoney: fmtMoney,
                ),
              ),
              pw.SizedBox(width: 10),
              pw.Expanded(
                child: _buildBalanceLineTrendCard(
                  points: report.yearlyTrend,
                  theme: pdfTheme,
                  fmtMoney: fmtMoney,
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 14),
          _buildMonthlyCalendarCard(
            report: report,
            theme: pdfTheme,
            monthYear: monthYear,
            fmtMoney: fmtMoney,
          ),
          if (report.upcomingBills.isNotEmpty) ...<pw.Widget>[
            pw.SizedBox(height: 14),
            _buildSectionTitle('Pending & Upcoming Shared Bills', pdfTheme),
            pw.SizedBox(height: 8),
            _buildUpcomingBillsTable(
              bills: report.upcomingBills,
              theme: pdfTheme,
              fmtMoney: fmtMoney,
            ),
          ],
          if (report.includesExpenses &&
              report.budgetRows.isNotEmpty) ...<pw.Widget>[
            pw.SizedBox(height: 16),
            _buildSectionTitle('Detailed Category Budget Tracker', pdfTheme),
            pw.SizedBox(height: 8),
            _buildDetailedBudgetTable(
              rows: report.budgetRows,
              theme: pdfTheme,
              fmtMoney: fmtMoney,
            ),
          ],
          if (report.includesIncome) ...<pw.Widget>[
            pw.SizedBox(height: 16),
            _buildSectionTitle('Income Breakdown', pdfTheme),
            pw.SizedBox(height: 8),
            _buildCategoryTable(
              items: report.incomeCategories,
              theme: pdfTheme,
              emptyMessage: 'No income records for $monthYear.',
              fmtMoney: fmtMoney,
              isIncome: true,
            ),
            if (report.incomeSources.isNotEmpty) ...<pw.Widget>[
              pw.SizedBox(height: 10),
              _buildSectionTitle('Income Sources (From)', pdfTheme),
              pw.SizedBox(height: 8),
              _buildCategoryTable(
                items: report.incomeSources,
                theme: pdfTheme,
                emptyMessage: 'No income sources recorded for $monthYear.',
                fmtMoney: fmtMoney,
                isIncome: true,
              ),
            ],
          ],
          pw.SizedBox(height: 16),
          _buildSectionTitle('Transaction Details', pdfTheme),
          pw.SizedBox(height: 8),
          _buildTransactionsTable(
            transactions: report.transactions,
            theme: pdfTheme,
            emptyMessage: 'No matching transactions in $monthYear.',
            fmtMoney: fmtMoney,
          ),
          pw.SizedBox(height: 16),
          _buildSectionTitle('Financial Insights & Summary', pdfTheme),
          pw.SizedBox(height: 8),
          _buildMonthlySummaryBox(
            report: report,
            theme: pdfTheme,
            fmtMoney: fmtMoney,
          ),
        ],
      ),
    );

    return doc.save();
  }

  pw.Widget _buildCoverHeader({
    required MonthlyReportData report,
    required PdfThemeSpec theme,
    required String monthYear,
    required String generatedLabel,
    pw.MemoryImage? logoImage,
    bool isCustomLogo = false,
  }) {
    final pw.Widget brandIdentity = pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: <pw.Widget>[
        if (logoImage != null) ...<pw.Widget>[
          pw.Container(
            width: 48,
            height: 48,
            decoration: pw.BoxDecoration(
              color: theme.cardBg,
              borderRadius: pw.BorderRadius.circular(10),
              border: pw.Border.all(color: theme.dividerColor, width: 0.8),
            ),
            padding: const pw.EdgeInsets.all(3),
            child: pw.ClipRRect(
              horizontalRadius: 8,
              verticalRadius: 8,
              child: pw.Opacity(
                opacity: isCustomLogo ? 0.94 : 1.0,
                child: pw.Image(logoImage, fit: pw.BoxFit.contain),
              ),
            ),
          ),
          pw.SizedBox(width: 12),
        ],
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Text(
                'KANAKUPILLAI',
                style: pw.TextStyle(
                  fontSize: 19,
                  fontWeight: pw.FontWeight.bold,
                  color: theme.headerTitleColor,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                'Monthly Expense Report',
                style: pw.TextStyle(
                  fontSize: 10.5,
                  fontWeight: pw.FontWeight.bold,
                  color: theme.headerSubtitleColor,
                ),
              ),
            ],
          ),
        ),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: pw.BoxDecoration(
            color: theme.primary,
            borderRadius: pw.BorderRadius.circular(999),
          ),
          child: pw.Text(
            report.reportType.label,
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: theme.id == 'dark_premium'
                  ? PdfColor.fromInt(0xFF0F172A)
                  : PdfColors.white,
            ),
          ),
        ),
      ],
    );

    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: theme.headerBg,
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: theme.headerBorder, width: 1.2),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          brandIdentity,
          pw.SizedBox(height: 10),
          pw.Divider(color: theme.dividerColor, height: 1),
          pw.SizedBox(height: 8),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Text(
                      'Prepared for: ${report.profileName}',
                      style: pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                        color: theme.id == 'dark_premium'
                            ? PdfColors.white
                            : theme.textPrimary,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Reporting Period: $monthYear',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        color: theme.headerSubtitleColor,
                      ),
                    ),
                  ],
                ),
              ),
              pw.Text(
                'Generated: $generatedLabel',
                style: pw.TextStyle(
                  fontSize: 9,
                  color: theme.headerSubtitleColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildSectionTitle(String title, PdfThemeSpec theme) {
    return pw.Row(
      children: <pw.Widget>[
        pw.Container(width: 4, height: 14, color: theme.primary),
        pw.SizedBox(width: 8),
        pw.Text(
          title,
          style: pw.TextStyle(
            fontSize: 12.5,
            fontWeight: pw.FontWeight.bold,
            color: theme.sectionTitleColor,
          ),
        ),
      ],
    );
  }

  pw.Widget _buildOverviewGrid({
    required MonthlyReportData report,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    final s = report.financialSummary;
    final int savingsMinor = s.remainingBalanceMinor > 0
        ? s.remainingBalanceMinor
        : 0;
    final List<(String, String, String, PdfColor)>
    cards = <(String, String, String, PdfColor)>[
      (
        'TOTAL INCOME',
        fmtMoney(s.totalIncomeMinor),
        s.extraIncomeMinor > 0
            ? 'Salary + extra income'
            : 'Primary monthly inflows',
        theme.incomeColor,
      ),
      (
        'FIXED EXPENSES',
        fmtMoney(report.fixedExpensesMinor),
        'Rent, bills & recurring',
        theme.primary,
      ),
      (
        'VARIABLE EXPENSES',
        fmtMoney(report.variableExpensesMinor),
        'Daily & discretionary',
        theme.expenseColor,
      ),
      (
        'TOTAL SAVINGS',
        fmtMoney(savingsMinor),
        '${s.savingsRatePercent}% savings rate',
        theme.incomeColor,
      ),
      (
        report.totalPaymentsMinor > 0 ? 'SETTLED PAYMENTS' : 'TOTAL EXPENSES',
        fmtMoney(
          report.totalPaymentsMinor > 0
              ? report.totalPaymentsMinor
              : s.expensesMinor,
        ),
        report.totalPaymentsMinor > 0
            ? 'Shared split settlements'
            : '${s.expenseCount} expense${s.expenseCount == 1 ? '' : 's'} recorded',
        theme.expenseColor,
      ),
      (
        'REMAINING BALANCE',
        fmtMoney(s.remainingBalanceMinor),
        s.remainingBalanceMinor >= 0
            ? 'Net monthly surplus'
            : 'Expenses exceeded income',
        s.remainingBalanceMinor >= 0 ? theme.textPrimary : theme.expenseColor,
      ),
    ];

    pw.Widget buildRow(List<(String, String, String, PdfColor)> slice) =>
        pw.Row(
          children: <pw.Widget>[
            for (int i = 0; i < slice.length; i++) ...<pw.Widget>[
              if (i > 0) pw.SizedBox(width: 8),
              pw.Expanded(
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(9),
                  decoration: pw.BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: pw.BorderRadius.circular(8),
                    border: pw.Border.all(
                      color: theme.dividerColor,
                      width: 0.8,
                    ),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: <pw.Widget>[
                      pw.Row(
                        children: <pw.Widget>[
                          pw.Container(
                            width: 6,
                            height: 6,
                            decoration: pw.BoxDecoration(
                              color: slice[i].$4,
                              shape: pw.BoxShape.circle,
                            ),
                          ),
                          pw.SizedBox(width: 5),
                          pw.Expanded(
                            child: pw.Text(
                              slice[i].$1,
                              maxLines: 1,
                              style: pw.TextStyle(
                                fontSize: 7.5,
                                fontWeight: pw.FontWeight.bold,
                                color: theme.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        slice[i].$2,
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.bold,
                          color: slice[i].$4,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        slice[i].$3,
                        maxLines: 1,
                        style: pw.TextStyle(
                          fontSize: 7.5,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );

    return pw.Column(
      children: <pw.Widget>[
        buildRow(cards.sublist(0, 3)),
        pw.SizedBox(height: 8),
        buildRow(cards.sublist(3, 6)),
      ],
    );
  }

  pw.Widget _buildSavingsAndBudgetGoalCard({
    required MonthlyReportData report,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    final gp = report.budgetProgress;
    final double ratio = gp.ratio.clamp(0.0, 1.0);
    final int remaining = gp.remainingMinor;
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: theme.surfaceTint,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: theme.dividerColor),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Text(
                'Monthly Budget & Savings Goal Progress',
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                  color: theme.sectionTitleColor,
                ),
              ),
              pw.Text(
                '${gp.percent}% utilized',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: remaining < 0 ? theme.expenseColor : theme.incomeColor,
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 5),
          pw.CustomPaint(
            size: const PdfPoint(480, 8),
            painter: (PdfGraphics canvas, PdfPoint size) {
              canvas.setFillColor(theme.cardBg);
              canvas.drawRect(0, 0, size.x, size.y);
              canvas.fillPath();
              if (ratio > 0) {
                canvas.setFillColor(
                  remaining < 0 ? theme.expenseColor : theme.primary,
                );
                canvas.drawRect(0, 0, size.x * ratio, size.y);
                canvas.fillPath();
              }
            },
          ),
          pw.SizedBox(height: 5),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Text(
                'Target Limit: ${fmtMoney(gp.budgetMinor)}',
                style: pw.TextStyle(fontSize: 8.5, color: theme.textSecondary),
              ),
              pw.Text(
                'Spent: ${fmtMoney(gp.spentMinor)}',
                style: pw.TextStyle(fontSize: 8.5, color: theme.textPrimary),
              ),
              pw.Text(
                remaining >= 0
                    ? 'Remaining: ${fmtMoney(remaining)}'
                    : 'Over budget: ${fmtMoney(remaining.abs())}',
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                  color: remaining < 0 ? theme.expenseColor : theme.incomeColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildMonthlyCalendarCard({
    required MonthlyReportData report,
    required PdfThemeSpec theme,
    required String monthYear,
    required String Function(int minor) fmtMoney,
  }) {
    final int daysInMonth = DateTime(report.year, report.month + 1, 0).day;
    final int firstWeekday = DateTime(
      report.year,
      report.month,
      1,
    ).weekday; // 1=Mon
    final int leadingEmpty = firstWeekday - 1;
    final int totalCells = ((leadingEmpty + daysInMonth + 6) ~/ 7) * 7;
    final int weeks = totalCells ~/ 7;
    const List<String> weekdayLabels = <String>[
      'Mon',
      'Tue',
      'Wed',
      'Thu',
      'Fri',
      'Sat',
      'Sun',
    ];

    return _chartCardContainer(
      title: 'Monthly Financial Calendar ($monthYear)',
      theme: theme,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.Row(
            children: <pw.Widget>[
              for (final String w in weekdayLabels)
                pw.Expanded(
                  child: pw.Center(
                    child: pw.Text(
                      w,
                      style: pw.TextStyle(
                        fontSize: 7.5,
                        fontWeight: pw.FontWeight.bold,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 4),
          for (int week = 0; week < weeks; week++)
            pw.Row(
              children: <pw.Widget>[
                for (int col = 0; col < 7; col++)
                  pw.Expanded(
                    child: pw.Container(
                      height: 22,
                      margin: const pw.EdgeInsets.all(1),
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 2,
                      ),
                      decoration: pw.BoxDecoration(
                        color: () {
                          final int dayNum =
                              (week * 7 + col) - leadingEmpty + 1;
                          if (dayNum < 1 || dayNum > daysInMonth) {
                            return theme.cardBg;
                          }
                          return report.dailyActivity.containsKey(dayNum)
                              ? theme.surfaceTint
                              : theme.cardBg;
                        }(),
                        borderRadius: pw.BorderRadius.circular(3),
                        border: pw.Border.all(
                          color: () {
                            final int dayNum =
                                (week * 7 + col) - leadingEmpty + 1;
                            return (dayNum == report.highestSpendDay)
                                ? theme.expenseColor
                                : theme.dividerColor;
                          }(),
                          width: () {
                            final int dayNum =
                                (week * 7 + col) - leadingEmpty + 1;
                            return dayNum == report.highestSpendDay ? 1.1 : 0.4;
                          }(),
                        ),
                      ),
                      child: () {
                        final int dayNum = (week * 7 + col) - leadingEmpty + 1;
                        if (dayNum < 1 || dayNum > daysInMonth) {
                          return pw.SizedBox.shrink();
                        }
                        final MonthlyPdfDaySummary? activity =
                            report.dailyActivity[dayNum];
                        return pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: pw.CrossAxisAlignment.center,
                          children: <pw.Widget>[
                            pw.Text(
                              '$dayNum',
                              style: pw.TextStyle(
                                fontSize: 7.5,
                                fontWeight: activity != null
                                    ? pw.FontWeight.bold
                                    : pw.FontWeight.normal,
                                color: theme.textPrimary,
                              ),
                            ),
                            if (activity != null)
                              pw.Row(
                                mainAxisSize: pw.MainAxisSize.min,
                                children: <pw.Widget>[
                                  if (activity.expenseMinor > 0)
                                    pw.Container(
                                      width: 4.5,
                                      height: 4.5,
                                      decoration: pw.BoxDecoration(
                                        color: theme.expenseColor,
                                        shape: pw.BoxShape.circle,
                                      ),
                                    ),
                                  if (activity.expenseMinor > 0 &&
                                      activity.incomeMinor > 0)
                                    pw.SizedBox(width: 2),
                                  if (activity.incomeMinor > 0)
                                    pw.Container(
                                      width: 4.5,
                                      height: 4.5,
                                      decoration: pw.BoxDecoration(
                                        color: theme.incomeColor,
                                        shape: pw.BoxShape.circle,
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        );
                      }(),
                    ),
                  ),
              ],
            ),
          pw.SizedBox(height: 5),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Row(
                children: <pw.Widget>[
                  pw.Container(
                    width: 6,
                    height: 6,
                    decoration: pw.BoxDecoration(
                      color: theme.expenseColor,
                      shape: pw.BoxShape.circle,
                    ),
                  ),
                  pw.SizedBox(width: 4),
                  pw.Text(
                    'Expense day',
                    style: pw.TextStyle(
                      fontSize: 7.5,
                      color: theme.textSecondary,
                    ),
                  ),
                  pw.SizedBox(width: 10),
                  pw.Container(
                    width: 6,
                    height: 6,
                    decoration: pw.BoxDecoration(
                      color: theme.incomeColor,
                      shape: pw.BoxShape.circle,
                    ),
                  ),
                  pw.SizedBox(width: 4),
                  pw.Text(
                    'Income day',
                    style: pw.TextStyle(
                      fontSize: 7.5,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
              if (report.highestSpendDay != null &&
                  report.dailyActivity[report.highestSpendDay] != null)
                pw.Text(
                  'Peak Spend: Day ${report.highestSpendDay} (${fmtMoney(report.dailyActivity[report.highestSpendDay]!.expenseMinor)})',
                  style: pw.TextStyle(
                    fontSize: 7.5,
                    fontWeight: pw.FontWeight.bold,
                    color: theme.expenseColor,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildUpcomingBillsTable({
    required List<MonthlyPdfBillItem> bills,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    final List<List<String>> data = <List<String>>[
      for (final MonthlyPdfBillItem b in bills)
        <String>[
          b.name,
          formatDate(b.dueDate),
          fmtMoney(b.amountMinor),
          b.status,
        ],
    ];
    return pw.TableHelper.fromTextArray(
      headers: const <String>['Bill / Split Item', 'Date', 'Amount', 'Status'],
      data: data,
      headerStyle: pw.TextStyle(
        fontSize: 9,
        fontWeight: pw.FontWeight.bold,
        color: theme.tableHeaderText,
      ),
      headerDecoration: pw.BoxDecoration(color: theme.tableHeaderBg),
      cellStyle: pw.TextStyle(fontSize: 8.5, color: theme.textPrimary),
      oddRowDecoration: pw.BoxDecoration(color: theme.oddRowBg),
      border: pw.TableBorder.all(color: theme.dividerColor, width: 0.6),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      columnWidths: <int, pw.TableColumnWidth>{
        0: const pw.FlexColumnWidth(3.2),
        1: const pw.FlexColumnWidth(1.5),
        2: const pw.FlexColumnWidth(1.5),
        3: const pw.FlexColumnWidth(1.3),
      },
      cellAlignments: <int, pw.Alignment>{
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.centerRight,
        3: pw.Alignment.centerRight,
      },
    );
  }

  pw.Widget _buildDetailedBudgetTable({
    required List<MonthlyPdfBudgetRow> rows,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    final List<List<String>> tableData = <List<String>>[
      for (final MonthlyPdfBudgetRow r in rows)
        <String>[
          TextCapitalizer.label(r.categoryName),
          r.isFixed ? 'Fixed' : 'Variable',
          r.budgetMinor > 0 ? fmtMoney(r.budgetMinor) : '-',
          fmtMoney(r.actualMinor),
          r.budgetMinor > 0
              ? '${r.differenceMinor >= 0 ? '+' : '-'}${fmtMoney(r.differenceMinor.abs())}'
              : '-',
          r.utilizationPercent != null
              ? '${r.utilizationPercent!.toStringAsFixed(0)}%'
              : '-',
          r.status,
        ],
    ];

    return pw.TableHelper.fromTextArray(
      headers: const <String>[
        'Category',
        'Type',
        'Budget',
        'Actual',
        'Difference',
        'Used',
        'Status',
      ],
      data: tableData,
      headerStyle: pw.TextStyle(
        fontSize: 8.5,
        fontWeight: pw.FontWeight.bold,
        color: theme.tableHeaderText,
      ),
      headerDecoration: pw.BoxDecoration(color: theme.tableHeaderBg),
      cellStyle: pw.TextStyle(fontSize: 8.5, color: theme.textPrimary),
      oddRowDecoration: pw.BoxDecoration(color: theme.oddRowBg),
      border: pw.TableBorder.all(color: theme.dividerColor, width: 0.6),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      columnWidths: <int, pw.TableColumnWidth>{
        0: const pw.FlexColumnWidth(2.3),
        1: const pw.FlexColumnWidth(1.1),
        2: const pw.FlexColumnWidth(1.4),
        3: const pw.FlexColumnWidth(1.4),
        4: const pw.FlexColumnWidth(1.4),
        5: const pw.FlexColumnWidth(0.9),
        6: const pw.FlexColumnWidth(1.5),
      },
      cellAlignments: <int, pw.Alignment>{
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.centerRight,
        3: pw.Alignment.centerRight,
        4: pw.Alignment.centerRight,
        5: pw.Alignment.centerRight,
        6: pw.Alignment.centerRight,
      },
    );
  }

  pw.Widget _buildCategoryTable({
    required List<CategorySpendSummary> items,
    required PdfThemeSpec theme,
    required String emptyMessage,
    required String Function(int minor) fmtMoney,
    bool isIncome = false,
  }) {
    if (items.isEmpty) {
      return pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: theme.surfaceTint,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: theme.dividerColor),
        ),
        child: pw.Text(
          emptyMessage,
          style: pw.TextStyle(fontSize: 10, color: theme.textSecondary),
        ),
      );
    }

    final List<List<String>> rows = <List<String>>[
      for (final CategorySpendSummary item in items)
        <String>[
          TextCapitalizer.label(item.categoryName),
          item.transactionCount > 0 ? '${item.transactionCount}' : '-',
          fmtMoney(item.amountMinor),
          '${item.sharePercent.toStringAsFixed(1)}%',
        ],
    ];

    return pw.TableHelper.fromTextArray(
      headers: <String>[
        isIncome ? 'Source / Category' : 'Category',
        'Count',
        'Amount',
        'Share',
      ],
      data: rows,
      headerStyle: pw.TextStyle(
        fontSize: 9.5,
        fontWeight: pw.FontWeight.bold,
        color: theme.tableHeaderText,
      ),
      headerDecoration: pw.BoxDecoration(color: theme.tableHeaderBg),
      cellStyle: pw.TextStyle(fontSize: 9.5, color: theme.textPrimary),
      oddRowDecoration: pw.BoxDecoration(color: theme.oddRowBg),
      border: pw.TableBorder.all(color: theme.dividerColor, width: 0.6),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      columnWidths: <int, pw.TableColumnWidth>{
        0: const pw.FlexColumnWidth(3),
        1: const pw.FlexColumnWidth(1),
        2: const pw.FlexColumnWidth(1.8),
        3: const pw.FlexColumnWidth(1.2),
      },
      cellAlignments: <int, pw.Alignment>{
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerRight,
        2: pw.Alignment.centerRight,
        3: pw.Alignment.centerRight,
      },
    );
  }

  pw.Widget _buildTransactionsTable({
    required List<ExpenseTransaction> transactions,
    required PdfThemeSpec theme,
    required String emptyMessage,
    required String Function(int minor) fmtMoney,
  }) {
    if (transactions.isEmpty) {
      return pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: theme.surfaceTint,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: theme.dividerColor),
        ),
        child: pw.Text(
          emptyMessage,
          style: pw.TextStyle(fontSize: 10, color: theme.textSecondary),
        ),
      );
    }

    final List<List<String>> rows = <List<String>>[
      for (final ExpenseTransaction tx in transactions)
        <String>[
          formatDate(tx.occurredAt),
          tx.notes.trim().isNotEmpty
              ? '${tx.title}\n${tx.notes.trim()}'
              : tx.title,
          TextCapitalizer.label(tx.categoryName),
          tx.type == TransactionType.income ? 'Income' : 'Expense',
          tx.type == TransactionType.income
              ? (tx.incomeFrom.trim().isNotEmpty ? tx.incomeFrom.trim() : '-')
              : tx.paidBy,
          '${tx.type == TransactionType.income ? '+' : '-'}${fmtMoney(tx.amountMinor)}',
        ],
    ];

    return pw.TableHelper.fromTextArray(
      headers: <String>[
        'Date',
        'Description',
        'Category',
        'Type',
        'Paid By',
        'Amount',
      ],
      data: rows,
      headerStyle: pw.TextStyle(
        fontSize: 9,
        fontWeight: pw.FontWeight.bold,
        color: theme.tableHeaderText,
      ),
      headerDecoration: pw.BoxDecoration(
        color: theme.id == 'dark_premium'
            ? theme.tableHeaderBg
            : theme.secondary,
      ),
      cellStyle: pw.TextStyle(fontSize: 8.5, color: theme.textPrimary),
      oddRowDecoration: pw.BoxDecoration(color: theme.oddRowBg),
      border: pw.TableBorder.all(color: theme.dividerColor, width: 0.6),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      columnWidths: <int, pw.TableColumnWidth>{
        0: const pw.FlexColumnWidth(1.4),
        1: const pw.FlexColumnWidth(2.5),
        2: const pw.FlexColumnWidth(1.7),
        3: const pw.FlexColumnWidth(1.0),
        4: const pw.FlexColumnWidth(1.2),
        5: const pw.FlexColumnWidth(1.6),
      },
      cellAlignments: <int, pw.Alignment>{
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.centerLeft,
        3: pw.Alignment.centerLeft,
        4: pw.Alignment.centerLeft,
        5: pw.Alignment.centerRight,
      },
    );
  }

  pw.Widget _buildMonthlySummaryBox({
    required MonthlyReportData report,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    final String highestText = report.highestExpenseCategory != null
        ? '${TextCapitalizer.label(report.highestExpenseCategory!.categoryName)} (${fmtMoney(report.highestExpenseCategory!.amountMinor)}, ${report.highestExpenseCategory!.sharePercent.toStringAsFixed(1)}%)'
        : 'None recorded';
    final String frequentText = report.mostUsedCategory != null
        ? '${TextCapitalizer.label(report.mostUsedCategory!.categoryName)} (${report.mostUsedCategory!.transactionCount} transactions)'
        : 'None recorded';
    final String topSourceText = report.incomeSources.isNotEmpty
        ? '${TextCapitalizer.label(report.incomeSources.first.categoryName)} (${fmtMoney(report.incomeSources.first.amountMinor)})'
        : 'None recorded';
    final int curExp = report.financialSummary.expensesMinor;
    final int prevExp = report.previousMonthExpensesMinor;
    final String momComparison;
    if (prevExp <= 0 && curExp <= 0) {
      momComparison = 'No prior month expense baseline to compare.';
    } else if (prevExp <= 0) {
      momComparison =
          'First month with recorded expenses (${fmtMoney(curExp)}).';
    } else {
      final double diffPct = ((curExp - prevExp) * 100.0) / prevExp;
      final String dir = diffPct >= 0 ? 'higher' : 'lower';
      momComparison =
          'Expenses are ${diffPct.abs().toStringAsFixed(1)}% $dir than last month (${fmtMoney(prevExp)}).';
    }

    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: theme.surfaceTint,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: theme.dividerColor),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.Text(
            'Total Transactions (Period): ${report.totalTransactionCount} (Shown: ${report.transactions.length})',
            style: pw.TextStyle(fontSize: 10, color: theme.textPrimary),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Highest Expense Category: $highestText',
            style: pw.TextStyle(fontSize: 10, color: theme.textPrimary),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Most-Used Category: $frequentText',
            style: pw.TextStyle(fontSize: 10, color: theme.textPrimary),
          ),
          if (report.includesIncome) ...<pw.Widget>[
            pw.SizedBox(height: 4),
            pw.Text(
              'Primary Income Source: $topSourceText',
              style: pw.TextStyle(fontSize: 10, color: theme.textPrimary),
            ),
          ],
          pw.SizedBox(height: 4),
          pw.Text(
            'Month-over-Month Insight: $momComparison',
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: theme.sectionTitleColor,
            ),
          ),
        ],
      ),
    );
  }

  static const List<int> _chartColors = <int>[
    0xFFE25822,
    0xFF2563EB,
    0xFF16A34A,
    0xFFD97706,
    0xFF7C3AED,
    0xFF0D9488,
  ];

  pw.Widget _chartCardContainer({
    required String title,
    required PdfThemeSpec theme,
    required pw.Widget child,
  }) => pw.Container(
    padding: const pw.EdgeInsets.all(10),
    decoration: pw.BoxDecoration(
      color: theme.cardBg,
      borderRadius: pw.BorderRadius.circular(8),
      border: pw.Border.all(color: theme.dividerColor, width: 0.7),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: <pw.Widget>[
        pw.Text(
          title,
          style: pw.TextStyle(
            fontSize: 10,
            fontWeight: pw.FontWeight.bold,
            color: theme.sectionTitleColor,
          ),
        ),
        pw.SizedBox(height: 6),
        child,
      ],
    ),
  );

  pw.Widget _buildMonthlyBalanceOverviewBar({
    required MonthlyReportData report,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    final s = report.financialSummary;
    final int totalFlow = s.totalIncomeMinor + s.expensesMinor;
    final double incomeFlex = totalFlow <= 0
        ? 0.5
        : (s.totalIncomeMinor / totalFlow).clamp(0.05, 0.95);
    return _chartCardContainer(
      title: 'Monthly Balance Overview',
      theme: theme,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.CustomPaint(
            size: const PdfPoint(480, 12),
            painter: (PdfGraphics canvas, PdfPoint size) {
              canvas.setFillColor(theme.surfaceTint);
              canvas.drawRect(0, 0, size.x, size.y);
              canvas.fillPath();

              final double incW = totalFlow <= 0 ? 0 : size.x * incomeFlex;
              if (incW > 0) {
                canvas.setFillColor(theme.incomeColor);
                canvas.drawRect(0, 0, incW, size.y);
                canvas.fillPath();
              }
              final double expW = totalFlow <= 0 ? 0 : size.x - incW;
              if (expW > 0) {
                canvas.setFillColor(theme.expenseColor);
                canvas.drawRect(incW, 0, expW, size.y);
                canvas.fillPath();
              }
            },
          ),
          pw.SizedBox(height: 5),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Text(
                'Income: ${fmtMoney(s.totalIncomeMinor)}',
                style: pw.TextStyle(fontSize: 8.5, color: theme.incomeColor),
              ),
              pw.Text(
                'Net Balance: ${fmtMoney(s.remainingBalanceMinor)} (${s.savingsRatePercent}% saved)',
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                  color: theme.textPrimary,
                ),
              ),
              pw.Text(
                'Expenses: ${fmtMoney(s.expensesMinor)}',
                style: pw.TextStyle(fontSize: 8.5, color: theme.expenseColor),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildCategoryPieCard({
    required List<CategorySpendSummary> items,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    if (items.isEmpty) {
      return _chartCardContainer(
        title: 'Category Expenses (Pie Chart)',
        theme: theme,
        child: pw.Text(
          'No expense categories recorded for this period.',
          style: pw.TextStyle(fontSize: 9, color: theme.textSecondary),
        ),
      );
    }
    final List<CategorySpendSummary> top = items.take(5).toList();
    final int othersMinor = items
        .skip(5)
        .fold<int>(0, (int a, CategorySpendSummary b) => a + b.amountMinor);
    final List<(String, int, double)> slices = <(String, int, double)>[
      for (final CategorySpendSummary c in top)
        (TextCapitalizer.label(c.categoryName), c.amountMinor, c.sharePercent),
      if (othersMinor > 0)
        (
          'Other',
          othersMinor,
          items.skip(5).fold<double>(0, (double a, b) => a + b.sharePercent),
        ),
    ];
    final int total = slices.fold<int>(0, (int a, b) => a + b.$2);

    return _chartCardContainer(
      title: 'Category Expenses (Pie Chart)',
      theme: theme,
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: <pw.Widget>[
          pw.CustomPaint(
            size: const PdfPoint(92, 92),
            painter: (PdfGraphics canvas, PdfPoint size) {
              final double cx = size.x / 2;
              final double cy = size.y / 2;
              final double radius = math.min(cx, cy) - 2;
              double angle = math.pi / 2;
              for (int i = 0; i < slices.length; i++) {
                final double sweep = total <= 0
                    ? 0
                    : (slices[i].$2 / total) * math.pi * 2;
                if (sweep <= 0.001) continue;
                canvas.setFillColor(
                  PdfColor.fromInt(_chartColors[i % _chartColors.length]),
                );
                canvas.moveTo(cx, cy);
                const int steps = 28;
                for (int s = 0; s <= steps; s++) {
                  final double a = angle - (sweep * s / steps);
                  canvas.lineTo(
                    cx + radius * math.cos(a),
                    cy + radius * math.sin(a),
                  );
                }
                canvas.closePath();
                canvas.fillPath();
                angle -= sweep;
              }
              // Inner donut cutout matching card background for clean look.
              final double innerR = radius * 0.48;
              canvas.setFillColor(theme.cardBg);
              const int holeSteps = 32;
              canvas.moveTo(cx + innerR, cy);
              for (int s = 1; s <= holeSteps; s++) {
                final double a = (s / holeSteps) * math.pi * 2;
                canvas.lineTo(
                  cx + innerR * math.cos(a),
                  cy + innerR * math.sin(a),
                );
              }
              canvas.closePath();
              canvas.fillPath();
            },
          ),
          pw.SizedBox(width: 8),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                for (int i = 0; i < slices.length; i++)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 3),
                    child: pw.Row(
                      children: <pw.Widget>[
                        pw.Container(
                          width: 7,
                          height: 7,
                          color: PdfColor.fromInt(
                            _chartColors[i % _chartColors.length],
                          ),
                        ),
                        pw.SizedBox(width: 5),
                        pw.Expanded(
                          child: pw.Text(
                            slices[i].$1,
                            maxLines: 1,
                            style: pw.TextStyle(
                              fontSize: 8,
                              color: theme.textPrimary,
                            ),
                          ),
                        ),
                        pw.Text(
                          '${slices[i].$3.toStringAsFixed(0)}%',
                          style: pw.TextStyle(
                            fontSize: 8,
                            fontWeight: pw.FontWeight.bold,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildCategoryComparisonCard({
    required List<CategorySpendSummary> items,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    if (items.isEmpty) {
      return _chartCardContainer(
        title: 'Category Spending Comparison',
        theme: theme,
        child: pw.Text(
          'No category spending comparison available.',
          style: pw.TextStyle(fontSize: 9, color: theme.textSecondary),
        ),
      );
    }
    final List<CategorySpendSummary> top = items.take(5).toList();
    final int maxMinor = top.fold<int>(
      1,
      (int m, CategorySpendSummary c) => math.max(m, c.amountMinor),
    );

    return _chartCardContainer(
      title: 'Category Spending Comparison',
      theme: theme,
      child: pw.Column(
        children: <pw.Widget>[
          for (int i = 0; i < top.length; i++)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 5),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: <pw.Widget>[
                      pw.Expanded(
                        child: pw.Text(
                          TextCapitalizer.label(top[i].categoryName),
                          maxLines: 1,
                          style: pw.TextStyle(
                            fontSize: 8,
                            color: theme.textPrimary,
                          ),
                        ),
                      ),
                      pw.Text(
                        fmtMoney(top[i].amountMinor),
                        style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 2),
                  pw.CustomPaint(
                    size: const PdfPoint(220, 6),
                    painter: (PdfGraphics canvas, PdfPoint size) {
                      canvas.setFillColor(theme.surfaceTint);
                      canvas.drawRect(0, 0, size.x, size.y);
                      canvas.fillPath();
                      final double ratio = (top[i].amountMinor / maxMinor)
                          .clamp(0.03, 1.0);
                      canvas.setFillColor(
                        PdfColor.fromInt(_chartColors[i % _chartColors.length]),
                      );
                      canvas.drawRect(0, 0, size.x * ratio, size.y);
                      canvas.fillPath();
                    },
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  pw.Widget _buildMonthlyIncomeExpenseBarCard({
    required List<MonthlyPdfTrendPoint> points,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    final List<MonthlyPdfTrendPoint> series = _normalizeYearlySeries(points);
    final int maxMinor = series.fold<int>(
      1,
      (int m, MonthlyPdfTrendPoint p) =>
          math.max(m, math.max(p.incomeMinor, p.expensesMinor)),
    );
    const List<String> months = <String>[
      'J',
      'F',
      'M',
      'A',
      'M',
      'J',
      'J',
      'A',
      'S',
      'O',
      'N',
      'D',
    ];

    return _chartCardContainer(
      title: 'Monthly Income vs Expenses (Bar)',
      theme: theme,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.CustomPaint(
            size: const PdfPoint(235, 86),
            painter: (PdfGraphics canvas, PdfPoint size) {
              canvas.setStrokeColor(theme.dividerColor);
              canvas.setLineWidth(0.6);
              canvas.drawLine(0, 2, size.x, 2);
              canvas.strokePath();

              final double chartH = size.y - 8;
              final double slotW = size.x / 12;
              final double barW = math.max(3.2, slotW * 0.34);

              for (int i = 0; i < 12; i++) {
                final MonthlyPdfTrendPoint pt = series[i];
                final double baseX = i * slotW + (slotW - (barW * 2 + 2)) / 2;
                final double incH = maxMinor <= 0
                    ? 0
                    : (pt.incomeMinor / maxMinor) * chartH;
                final double expH = maxMinor <= 0
                    ? 0
                    : (pt.expensesMinor / maxMinor) * chartH;

                if (incH > 0.5) {
                  canvas.setFillColor(theme.incomeColor);
                  canvas.drawRect(baseX, 2, barW, incH);
                  canvas.fillPath();
                }
                if (expH > 0.5) {
                  canvas.setFillColor(theme.expenseColor);
                  canvas.drawRect(baseX + barW + 2, 2, barW, expH);
                  canvas.fillPath();
                }
              }
            },
          ),
          pw.SizedBox(height: 3),
          pw.Row(
            children: <pw.Widget>[
              for (int i = 0; i < 12; i++)
                pw.Expanded(
                  child: pw.Center(
                    child: pw.Text(
                      months[i],
                      style: pw.TextStyle(
                        fontSize: 7,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 4),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Row(
                children: <pw.Widget>[
                  pw.Container(width: 6, height: 6, color: theme.incomeColor),
                  pw.SizedBox(width: 4),
                  pw.Text(
                    'Income',
                    style: pw.TextStyle(
                      fontSize: 7.5,
                      color: theme.textSecondary,
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Container(width: 6, height: 6, color: theme.expenseColor),
                  pw.SizedBox(width: 4),
                  pw.Text(
                    'Expenses',
                    style: pw.TextStyle(
                      fontSize: 7.5,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
              pw.Text(
                'Peak: ${fmtMoney(maxMinor)}',
                style: pw.TextStyle(fontSize: 7.5, color: theme.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildBalanceLineTrendCard({
    required List<MonthlyPdfTrendPoint> points,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    final List<MonthlyPdfTrendPoint> series = _normalizeYearlySeries(points);
    final int minVal = series.fold<int>(
      0,
      (int m, MonthlyPdfTrendPoint p) => math.min(m, p.balanceMinor),
    );
    final int maxVal = series.fold<int>(
      1,
      (int m, MonthlyPdfTrendPoint p) => math.max(m, p.balanceMinor),
    );
    final int span = math.max(1, maxVal - minVal);
    const List<String> months = <String>[
      'J',
      'F',
      'M',
      'A',
      'M',
      'J',
      'J',
      'A',
      'S',
      'O',
      'N',
      'D',
    ];

    return _chartCardContainer(
      title: 'Financial Net Balance Trend (Line)',
      theme: theme,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.CustomPaint(
            size: const PdfPoint(235, 86),
            painter: (PdfGraphics canvas, PdfPoint size) {
              final double padY = 8;
              final double usableH = size.y - padY * 2;
              double yFor(int v) => padY + ((v - minVal) / span) * usableH;

              // Zero axis baseline
              final double zeroY = yFor(0).clamp(4, size.y - 4);
              canvas.setStrokeColor(theme.dividerColor);
              canvas.setLineWidth(0.6);
              canvas.drawLine(0, zeroY, size.x, zeroY);
              canvas.strokePath();

              final double stepX = size.x / 11;
              canvas.setStrokeColor(theme.primary);
              canvas.setLineWidth(1.6);
              for (int i = 0; i < 12; i++) {
                final double x = i * stepX;
                final double y = yFor(series[i].balanceMinor);
                if (i == 0) {
                  canvas.moveTo(x, y);
                } else {
                  canvas.lineTo(x, y);
                }
              }
              canvas.strokePath();

              canvas.setFillColor(theme.primary);
              for (int i = 0; i < 12; i++) {
                final double x = i * stepX;
                final double y = yFor(series[i].balanceMinor);
                canvas.drawEllipse(x, y, 2.2, 2.2);
                canvas.fillPath();
              }
            },
          ),
          pw.SizedBox(height: 3),
          pw.Row(
            children: <pw.Widget>[
              for (int i = 0; i < 12; i++)
                pw.Expanded(
                  child: pw.Center(
                    child: pw.Text(
                      months[i],
                      style: pw.TextStyle(
                        fontSize: 7,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 4),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Text(
                'Low: ${fmtMoney(minVal)}',
                style: pw.TextStyle(fontSize: 7.5, color: theme.textSecondary),
              ),
              pw.Text(
                'High: ${fmtMoney(maxVal)}',
                style: pw.TextStyle(fontSize: 7.5, color: theme.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<MonthlyPdfTrendPoint> _normalizeYearlySeries(
    List<MonthlyPdfTrendPoint> raw,
  ) {
    final Map<int, MonthlyPdfTrendPoint> byMonth = <int, MonthlyPdfTrendPoint>{
      for (final MonthlyPdfTrendPoint pt in raw) pt.month: pt,
    };
    return <MonthlyPdfTrendPoint>[
      for (int m = 1; m <= 12; m++)
        byMonth[m] ??
            MonthlyPdfTrendPoint(
              month: m,
              incomeMinor: 0,
              expensesMinor: 0,
              balanceMinor: 0,
              savingsRatePercent: 0,
            ),
    ];
  }

  Future<void> shareExistingPdfFile(
    String filePath, {
    required String subject,
    required String text,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(filePath, mimeType: 'application/pdf')],
        subject: subject,
        text: text,
      ),
    );
  }
}
