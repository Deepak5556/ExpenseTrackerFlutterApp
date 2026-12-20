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
    final String monthStr = report.month.toString().padLeft(2, '0');
    return 'Kanakupillai_${report.year}-${monthStr}_${report.reportType.fileSlug}.pdf';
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

    pw.MemoryImage? decodedImage;
    if (customImageBytes != null && customImageBytes.isNotEmpty) {
      try {
        decodedImage = pw.MemoryImage(customImageBytes);
      } catch (_) {
        decodedImage = null;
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
            bannerImage: decodedImage,
          ),
          pw.SizedBox(height: 16),
          _buildSectionTitle('Financial Overview', pdfTheme),
          pw.SizedBox(height: 8),
          _buildOverviewGrid(
            report: report,
            theme: pdfTheme,
            fmtMoney: fmtMoney,
          ),
          if (report.budgetProgress.budgetMinor > 0) ...<pw.Widget>[
            pw.SizedBox(height: 8),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              decoration: pw.BoxDecoration(
                color: pdfTheme.surfaceTint,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: pdfTheme.dividerColor),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: <pw.Widget>[
                  pw.Text(
                    'Monthly Budget Goal: ${fmtMoney(report.budgetProgress.budgetMinor)}',
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: pdfTheme.textPrimary,
                    ),
                  ),
                  pw.Text(
                    'Used: ${report.budgetProgress.percent}% (${report.budgetProgress.remainingMinor >= 0 ? '${fmtMoney(report.budgetProgress.remainingMinor)} remaining' : '${fmtMoney(report.budgetProgress.remainingMinor.abs())} over budget'})',
                    style: pw.TextStyle(
                      fontSize: 10,
                      color: report.budgetProgress.remainingMinor < 0
                          ? pdfTheme.expenseColor
                          : pdfTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (report.includesExpenses) ...<pw.Widget>[
            pw.SizedBox(height: 18),
            _buildSectionTitle('Expense Breakdown', pdfTheme),
            pw.SizedBox(height: 8),
            _buildCategoryTable(
              items: report.expenseCategories,
              theme: pdfTheme,
              emptyMessage: 'No expenses recorded for $monthYear.',
              fmtMoney: fmtMoney,
            ),
          ],
          if (report.includesIncome) ...<pw.Widget>[
            pw.SizedBox(height: 18),
            _buildSectionTitle('Income Breakdown', pdfTheme),
            pw.SizedBox(height: 8),
            _buildCategoryTable(
              items: report.incomeCategories,
              theme: pdfTheme,
              emptyMessage: 'No income records for $monthYear.',
              fmtMoney: fmtMoney,
              isIncome: true,
            ),
          ],
          pw.SizedBox(height: 18),
          _buildSectionTitle('Transaction History', pdfTheme),
          pw.SizedBox(height: 8),
          _buildTransactionsTable(
            transactions: report.transactions,
            theme: pdfTheme,
            emptyMessage: 'No matching transactions in $monthYear.',
            fmtMoney: fmtMoney,
          ),
          pw.SizedBox(height: 18),
          _buildSectionTitle('Monthly Summary', pdfTheme),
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
    pw.MemoryImage? bannerImage,
  }) {
    final pw.Widget headerBody = pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: <pw.Widget>[
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Text(
                  'KANAKUPILLAI',
                  style: pw.TextStyle(
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                    color: theme.headerTitleColor,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  'Expense Tracker',
                  style: pw.TextStyle(
                    fontSize: 10.5,
                    color: theme.headerSubtitleColor,
                  ),
                ),
              ],
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              decoration: pw.BoxDecoration(
                color: theme.primary,
                borderRadius: pw.BorderRadius.circular(999),
              ),
              child: pw.Text(
                report.reportType.label,
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: theme.id == 'dark_premium'
                      ? PdfColor.fromInt(0xFF0F172A)
                      : PdfColors.white,
                ),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 12),
        pw.Divider(color: theme.dividerColor, height: 1),
        pw.SizedBox(height: 10),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: <pw.Widget>[
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  pw.Text(
                    'Profile Name: ${report.profileName}',
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: theme.id == 'dark_premium'
                          ? PdfColors.white
                          : theme.textPrimary,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'Report Period: $monthYear',
                    style: pw.TextStyle(
                      fontSize: 10,
                      color: theme.headerSubtitleColor,
                    ),
                  ),
                ],
              ),
            ),
            pw.Text(
              'Generated: $generatedLabel',
              style: pw.TextStyle(
                fontSize: 9.5,
                color: theme.headerSubtitleColor,
              ),
            ),
          ],
        ),
      ],
    );

    if (bannerImage == null) {
      return pw.Container(
        padding: const pw.EdgeInsets.all(16),
        decoration: pw.BoxDecoration(
          color: theme.headerBg,
          borderRadius: pw.BorderRadius.circular(10),
          border: pw.Border.all(color: theme.headerBorder, width: 1.2),
        ),
        child: headerBody,
      );
    }

    // Subtle right-anchored/background image with protective scrim so text stays readable.
    return pw.Container(
      padding: const pw.EdgeInsets.all(16),
      decoration: pw.BoxDecoration(
        color: theme.headerBg,
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: theme.headerBorder, width: 1.2),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: <pw.Widget>[
          pw.Expanded(child: headerBody),
          pw.SizedBox(width: 12),
          pw.ClipRRect(
            horizontalRadius: 8,
            verticalRadius: 8,
            child: pw.Opacity(
              opacity: 0.9,
              child: pw.Image(
                bannerImage,
                width: 68,
                height: 68,
                fit: pw.BoxFit.cover,
              ),
            ),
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
            fontSize: 13,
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
    final List<(String, String, PdfColor)> cards = <(String, String, PdfColor)>[
      ('Total Income', fmtMoney(s.totalIncomeMinor), theme.incomeColor),
      ('Total Expenses', fmtMoney(s.expensesMinor), theme.expenseColor),
      (
        'Net Balance',
        fmtMoney(s.remainingBalanceMinor),
        s.remainingBalanceMinor >= 0 ? theme.textPrimary : theme.expenseColor,
      ),
      ('Savings Rate', '${s.savingsRatePercent}%', theme.primary),
    ];

    return pw.Row(
      children: <pw.Widget>[
        for (int i = 0; i < cards.length; i++) ...<pw.Widget>[
          if (i > 0) pw.SizedBox(width: 8),
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: theme.cardBg,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: theme.dividerColor),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  pw.Text(
                    cards[i].$1,
                    style: pw.TextStyle(
                      fontSize: 9,
                      color: theme.textSecondary,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    cards[i].$2,
                    style: pw.TextStyle(
                      fontSize: 12.5,
                      fontWeight: pw.FontWeight.bold,
                      color: cards[i].$3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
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
          tx.title,
          TextCapitalizer.label(tx.categoryName),
          tx.type == TransactionType.income ? 'Income' : tx.paidBy,
          '${tx.type == TransactionType.income ? '+' : '-'}${fmtMoney(tx.amountMinor)}',
        ],
    ];

    return pw.TableHelper.fromTextArray(
      headers: <String>['Date', 'Title', 'Category', 'Type / Paid', 'Amount'],
      data: rows,
      headerStyle: pw.TextStyle(
        fontSize: 9.5,
        fontWeight: pw.FontWeight.bold,
        color: theme.tableHeaderText,
      ),
      headerDecoration: pw.BoxDecoration(
        color: theme.id == 'dark_premium'
            ? theme.tableHeaderBg
            : theme.secondary,
      ),
      cellStyle: pw.TextStyle(fontSize: 9, color: theme.textPrimary),
      oddRowDecoration: pw.BoxDecoration(color: theme.oddRowBg),
      border: pw.TableBorder.all(color: theme.dividerColor, width: 0.6),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      columnWidths: <int, pw.TableColumnWidth>{
        0: const pw.FlexColumnWidth(1.5),
        1: const pw.FlexColumnWidth(2.6),
        2: const pw.FlexColumnWidth(1.8),
        3: const pw.FlexColumnWidth(1.4),
        4: const pw.FlexColumnWidth(1.7),
      },
      cellAlignments: <int, pw.Alignment>{
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.centerLeft,
        3: pw.Alignment.centerLeft,
        4: pw.Alignment.centerRight,
      },
    );
  }

  pw.Widget _buildMonthlySummaryBox({
    required MonthlyReportData report,
    required PdfThemeSpec theme,
    required String Function(int minor) fmtMoney,
  }) {
    final String highestText = report.highestExpenseCategory != null
        ? '${TextCapitalizer.label(report.highestExpenseCategory!.categoryName)} (${fmtMoney(report.highestExpenseCategory!.amountMinor)})'
        : 'None recorded';
    final String frequentText = report.mostUsedCategory != null
        ? '${TextCapitalizer.label(report.mostUsedCategory!.categoryName)} (${report.mostUsedCategory!.transactionCount} transactions)'
        : 'None recorded';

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
        ],
      ),
    );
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
