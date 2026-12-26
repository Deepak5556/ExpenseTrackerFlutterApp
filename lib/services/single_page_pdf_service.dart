import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../core/utils/date_formatters.dart';
import '../core/utils/money_formatter.dart';
import '../core/utils/text_capitalizer.dart';
import '../core/utils/transaction_deduplicator.dart';
import '../features/data/expense_data_provider.dart';
import '../models/expense_category.dart';
import '../models/expense_transaction.dart';

/// All 11 reporting periods supported by the single-page PDF export flow.
enum PdfSummaryPeriod {
  today,
  yesterday,
  thisWeek,
  lastWeek,
  thisMonth,
  lastMonth,
  selectMonthYear,
  thisYear,
  lastYear,
  customRange,
  allTime;

  String get label => switch (this) {
    PdfSummaryPeriod.today => 'Today',
    PdfSummaryPeriod.yesterday => 'Yesterday',
    PdfSummaryPeriod.thisWeek => 'This Week',
    PdfSummaryPeriod.lastWeek => 'Last Week',
    PdfSummaryPeriod.thisMonth => 'This Month',
    PdfSummaryPeriod.lastMonth => 'Last Month',
    PdfSummaryPeriod.selectMonthYear => 'Select Month & Year',
    PdfSummaryPeriod.thisYear => 'This Year',
    PdfSummaryPeriod.lastYear => 'Last Year',
    PdfSummaryPeriod.customRange => 'Custom Date Range',
    PdfSummaryPeriod.allTime => 'All Time',
  };
}

class PdfSummaryPeriodRange {
  const PdfSummaryPeriodRange({
    required this.startDate,
    required this.endDate,
    required this.calendarDays,
    required this.label,
    required this.isAllTime,
  });

  /// Inclusive local calendar start date (`00:00:00`).
  final DateTime startDate;

  /// Inclusive local calendar end date (`00:00:00`).
  final DateTime endDate;

  final int calendarDays;
  final String label;
  final bool isAllTime;
}

class SinglePageCategoryRow {
  const SinglePageCategoryRow({
    required this.categoryName,
    required this.totalMinor,
    required this.percentage,
    required this.transactionCount,
    this.isOtherGroup = false,
  });

  final String categoryName;
  final int totalMinor;
  final double percentage;
  final int transactionCount;
  final bool isOtherGroup;
}

class SinglePagePdfData {
  const SinglePagePdfData({
    required this.period,
    required this.range,
    required this.profileName,
    required this.currency,
    required this.generatedAt,
    required this.totalIncomeMinor,
    required this.totalExpensesMinor,
    required this.totalSavingsMinor,
    required this.totalTransactions,
    required this.incomeCount,
    required this.expenseCount,
    required this.averageTransactionMinor,
    required this.averageDailyExpenseMinor,
    required this.highestExpense,
    required this.lowestExpense,
    required this.categories,
    required this.allTransactions,
    required this.displayedTransactions,
    required this.omittedTransactionCount,
    required this.storageYear,
    this.storageMonth,
  });

  final PdfSummaryPeriod period;
  final PdfSummaryPeriodRange range;
  final String profileName;
  final String currency;
  final DateTime generatedAt;
  final int totalIncomeMinor;
  final int totalExpensesMinor;
  final int totalSavingsMinor;
  final int totalTransactions;
  final int incomeCount;
  final int expenseCount;
  final int averageTransactionMinor;
  final int averageDailyExpenseMinor;
  final ExpenseTransaction? highestExpense;
  final ExpenseTransaction? lowestExpense;
  final List<SinglePageCategoryRow> categories;
  final List<ExpenseTransaction> allTransactions;
  final List<ExpenseTransaction> displayedTransactions;
  final int omittedTransactionCount;
  final int storageYear;
  final int? storageMonth;

  bool get isPartialTransactionList => omittedTransactionCount > 0;
  int get displayedTransactionCount => displayedTransactions.length;
}

/// Read-only financial calculator and strict single-page A4 PDF generator.
///
/// Guarantees:
/// - Output is ALWAYS exactly 1 A4 page (`pw.Page`).
/// - Uses `assets/logo/AppLogo.png` as official Kanakupillai logo.
/// - Never modifies Google Sheets data or invents placeholder figures.
/// - Clearly discloses when large transaction sets require partial overview
///   and supports full CSV export of every filtered record.
class SinglePagePdfService {
  Uint8List? _cachedLogoBytes;
  pw.ThemeData? _cachedUnicodeTheme;

  static const List<String> monthNames = <String>[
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

  static const PdfColor _navyPrimary = PdfColor.fromInt(0xFF1E3A8A);
  static const PdfColor _slateDark = PdfColor.fromInt(0xFF0F172A);
  static const PdfColor _slateMuted = PdfColor.fromInt(0xFF475569);
  static const PdfColor _borderGrey = PdfColor.fromInt(0xFFCBD5E1);
  static const PdfColor _softTint = PdfColor.fromInt(0xFFF8FAFC);
  static const PdfColor _incomeGreen = PdfColor.fromInt(0xFF15803D);
  static const PdfColor _expenseRed = PdfColor.fromInt(0xFFB91C1C);
  static const PdfColor _amberBannerBg = PdfColor.fromInt(0xFFFFFBEB);
  static const PdfColor _amberBannerBorder = PdfColor.fromInt(0xFFF59E0B);

  static DateTime _dayOnly(DateTime d) {
    final DateTime local = d.isUtc ? d.toLocal() : d;
    return DateTime(local.year, local.month, local.day);
  }

  static int _inclusiveDays(DateTime start, DateTime end) {
    final DateTime utcStart = DateTime.utc(start.year, start.month, start.day);
    final DateTime utcEnd = DateTime.utc(end.year, end.month, end.day);
    final int diff = utcEnd.difference(utcStart).inDays + 1;
    return diff < 1 ? 1 : diff;
  }

  static String resolveProfileName(ExpenseDataState data) {
    final String profile = (data.settings['profile_name'] ?? '').trim();
    if (profile.isNotEmpty) return profile;
    final String account = (data.accountName ?? '').trim();
    if (account.isNotEmpty) return account;
    return 'Kanakupillai User';
  }

  static PdfSummaryPeriodRange resolveRange({
    required PdfSummaryPeriod period,
    required List<ExpenseTransaction> cleanTransactions,
    int? selectedYear,
    int? selectedMonth,
    DateTime? customStartDate,
    DateTime? customEndDate,
    DateTime? now,
  }) {
    final DateTime ref = _dayOnly(now ?? DateTime.now());
    final int y = selectedYear ?? ref.year;
    final int m = (selectedMonth ?? ref.month).clamp(1, 12);

    switch (period) {
      case PdfSummaryPeriod.today:
        return PdfSummaryPeriodRange(
          startDate: ref,
          endDate: ref,
          calendarDays: 1,
          label: 'Today (${formatDate(ref)})',
          isAllTime: false,
        );
      case PdfSummaryPeriod.yesterday:
        final DateTime yest = DateTime(ref.year, ref.month, ref.day - 1);
        return PdfSummaryPeriodRange(
          startDate: yest,
          endDate: yest,
          calendarDays: 1,
          label: 'Yesterday (${formatDate(yest)})',
          isAllTime: false,
        );
      case PdfSummaryPeriod.thisWeek:
        final DateTime monday = DateTime(
          ref.year,
          ref.month,
          ref.day - (ref.weekday - 1),
        );
        return PdfSummaryPeriodRange(
          startDate: monday,
          endDate: ref,
          calendarDays: _inclusiveDays(monday, ref),
          label: 'This Week (${formatDate(monday)} – ${formatDate(ref)})',
          isAllTime: false,
        );
      case PdfSummaryPeriod.lastWeek:
        final DateTime thisMonday = DateTime(
          ref.year,
          ref.month,
          ref.day - (ref.weekday - 1),
        );
        final DateTime lastMonday = DateTime(
          thisMonday.year,
          thisMonday.month,
          thisMonday.day - 7,
        );
        final DateTime lastSunday = DateTime(
          lastMonday.year,
          lastMonday.month,
          lastMonday.day + 6,
        );
        return PdfSummaryPeriodRange(
          startDate: lastMonday,
          endDate: lastSunday,
          calendarDays: 7,
          label:
              'Last Week (${formatDate(lastMonday)} – ${formatDate(lastSunday)})',
          isAllTime: false,
        );
      case PdfSummaryPeriod.thisMonth:
        final DateTime start = DateTime(ref.year, ref.month, 1);
        final DateTime end = DateTime(ref.year, ref.month + 1, 0);
        return PdfSummaryPeriodRange(
          startDate: start,
          endDate: end,
          calendarDays: end.day,
          label: '${monthNames[ref.month - 1]} ${ref.year}',
          isAllTime: false,
        );
      case PdfSummaryPeriod.lastMonth:
        final DateTime prev = DateTime(ref.year, ref.month - 1, 1);
        final DateTime end = DateTime(prev.year, prev.month + 1, 0);
        return PdfSummaryPeriodRange(
          startDate: prev,
          endDate: end,
          calendarDays: end.day,
          label: '${monthNames[prev.month - 1]} ${prev.year}',
          isAllTime: false,
        );
      case PdfSummaryPeriod.selectMonthYear:
        final DateTime start = DateTime(y, m, 1);
        final DateTime end = DateTime(y, m + 1, 0);
        return PdfSummaryPeriodRange(
          startDate: start,
          endDate: end,
          calendarDays: end.day,
          label: '${monthNames[m - 1]} $y',
          isAllTime: false,
        );
      case PdfSummaryPeriod.thisYear:
        final DateTime start = DateTime(ref.year, 1, 1);
        final DateTime end = DateTime(ref.year, 12, 31);
        return PdfSummaryPeriodRange(
          startDate: start,
          endDate: end,
          calendarDays: _inclusiveDays(start, end),
          label: '${ref.year}',
          isAllTime: false,
        );
      case PdfSummaryPeriod.lastYear:
        final int prevY = ref.year - 1;
        final DateTime start = DateTime(prevY, 1, 1);
        final DateTime end = DateTime(prevY, 12, 31);
        return PdfSummaryPeriodRange(
          startDate: start,
          endDate: end,
          calendarDays: _inclusiveDays(start, end),
          label: '$prevY',
          isAllTime: false,
        );
      case PdfSummaryPeriod.customRange:
        final DateTime s = _dayOnly(customStartDate ?? ref);
        final DateTime eRaw = _dayOnly(customEndDate ?? s);
        final DateTime e = eRaw.isBefore(s) ? s : eRaw;
        return PdfSummaryPeriodRange(
          startDate: s,
          endDate: e,
          calendarDays: _inclusiveDays(s, e),
          label: '${formatDate(s)} – ${formatDate(e)}',
          isAllTime: false,
        );
      case PdfSummaryPeriod.allTime:
        if (cleanTransactions.isEmpty) {
          return PdfSummaryPeriodRange(
            startDate: ref,
            endDate: ref,
            calendarDays: 1,
            label: 'All Time',
            isAllTime: true,
          );
        }
        DateTime earliest = _dayOnly(cleanTransactions.first.occurredAt);
        DateTime latest = earliest;
        for (final ExpenseTransaction tx in cleanTransactions) {
          final DateTime d = _dayOnly(tx.occurredAt);
          if (d.isBefore(earliest)) earliest = d;
          if (d.isAfter(latest)) latest = d;
        }
        return PdfSummaryPeriodRange(
          startDate: earliest,
          endDate: latest,
          calendarDays: _inclusiveDays(earliest, latest),
          label: 'All Time (${formatDate(earliest)} – ${formatDate(latest)})',
          isAllTime: true,
        );
    }
  }

  /// Computes a read-only [SinglePagePdfData] snapshot for the chosen period.
  static SinglePagePdfData prepare({
    required ExpenseDataState data,
    required PdfSummaryPeriod period,
    int? selectedYear,
    int? selectedMonth,
    DateTime? customStartDate,
    DateTime? customEndDate,
    DateTime? now,
    int? maxDisplayedTransactionsOverride,
  }) {
    final DateTime stamp = now ?? DateTime.now();
    final List<ExpenseTransaction> cleanAll =
        deduplicateExpenseTransactions(data.transactions)
            .where(
              (ExpenseTransaction tx) =>
                  tx.id.trim().isNotEmpty && tx.amountMinor > 0,
            )
            .toList(growable: false);

    final PdfSummaryPeriodRange range = resolveRange(
      period: period,
      cleanTransactions: cleanAll,
      selectedYear: selectedYear,
      selectedMonth: selectedMonth,
      customStartDate: customStartDate,
      customEndDate: customEndDate,
      now: stamp,
    );

    final List<ExpenseTransaction> inPeriod =
        cleanAll
            .where((ExpenseTransaction tx) {
              if (range.isAllTime) return true;
              final DateTime day = _dayOnly(tx.occurredAt);
              return !day.isBefore(range.startDate) &&
                  !day.isAfter(range.endDate);
            })
            .toList(growable: false)
          ..sort(
            (ExpenseTransaction a, ExpenseTransaction b) =>
                b.occurredAt.compareTo(a.occurredAt),
          );

    int totalIncomeMinor = 0;
    int totalExpensesMinor = 0;
    int incomeCount = 0;
    int expenseCount = 0;
    ExpenseTransaction? highestExpense;
    ExpenseTransaction? lowestExpense;

    final Map<String, ExpenseCategory> categoryById = <String, ExpenseCategory>{
      for (final ExpenseCategory cat in data.categories) cat.id.trim(): cat,
    };
    final Map<String, _CategoryAccumulator> categoryMap =
        <String, _CategoryAccumulator>{};

    for (final ExpenseTransaction tx in inPeriod) {
      if (tx.type == TransactionType.income) {
        totalIncomeMinor += tx.amountMinor;
        incomeCount++;
      } else {
        totalExpensesMinor += tx.amountMinor;
        expenseCount++;
        if (highestExpense == null ||
            tx.amountMinor > highestExpense.amountMinor) {
          highestExpense = tx;
        }
        if (lowestExpense == null ||
            tx.amountMinor < lowestExpense.amountMinor) {
          lowestExpense = tx;
        }

        final String cid = tx.categoryId.trim();
        final ExpenseCategory? matched = categoryById[cid];
        final String rawName = (matched?.name ?? tx.categoryName).trim();
        final String displayName = rawName.isEmpty
            ? 'Uncategorized'
            : TextCapitalizer.label(rawName);
        final String bucketKey = displayName.toLowerCase();
        final _CategoryAccumulator acc = categoryMap.putIfAbsent(
          bucketKey,
          () => _CategoryAccumulator(displayName),
        );
        acc.totalMinor += tx.amountMinor;
        acc.count++;
      }
    }

    final List<_CategoryAccumulator> sortedCats = categoryMap.values.toList()
      ..sort(
        (_CategoryAccumulator a, _CategoryAccumulator b) =>
            b.totalMinor.compareTo(a.totalMinor),
      );

    final List<SinglePageCategoryRow> categories = <SinglePageCategoryRow>[];
    if (sortedCats.length <= 6) {
      for (final _CategoryAccumulator item in sortedCats) {
        categories.add(
          SinglePageCategoryRow(
            categoryName: item.name,
            totalMinor: item.totalMinor,
            percentage: totalExpensesMinor <= 0
                ? 0
                : (item.totalMinor * 100.0) / totalExpensesMinor,
            transactionCount: item.count,
          ),
        );
      }
    } else {
      for (int i = 0; i < 5; i++) {
        final _CategoryAccumulator item = sortedCats[i];
        categories.add(
          SinglePageCategoryRow(
            categoryName: item.name,
            totalMinor: item.totalMinor,
            percentage: totalExpensesMinor <= 0
                ? 0
                : (item.totalMinor * 100.0) / totalExpensesMinor,
            transactionCount: item.count,
          ),
        );
      }
      int otherMinor = 0;
      int otherCount = 0;
      for (int i = 5; i < sortedCats.length; i++) {
        otherMinor += sortedCats[i].totalMinor;
        otherCount += sortedCats[i].count;
      }
      categories.add(
        SinglePageCategoryRow(
          categoryName: 'Other Categories',
          totalMinor: otherMinor,
          percentage: totalExpensesMinor <= 0
              ? 0
              : (otherMinor * 100.0) / totalExpensesMinor,
          transactionCount: otherCount,
          isOtherGroup: true,
        ),
      );
    }

    final int totalTransactions = incomeCount + expenseCount;
    final int combinedMinor = totalIncomeMinor + totalExpensesMinor;
    final int averageTransactionMinor = totalTransactions == 0
        ? 0
        : (combinedMinor / totalTransactions).round();
    final int averageDailyExpenseMinor = range.calendarDays <= 0
        ? 0
        : (totalExpensesMinor / range.calendarDays).round();

    // Exact A4 single-page transaction row capacity so page never overflows.
    final int autoRowCapacity = (24 - categories.length).clamp(14, 24);
    final int maxRows = maxDisplayedTransactionsOverride ?? autoRowCapacity;
    final List<ExpenseTransaction> displayed = inPeriod.length <= maxRows
        ? inPeriod
        : inPeriod.sublist(0, maxRows);
    final int omittedCount = inPeriod.length - displayed.length;

    final int storageYear = switch (period) {
      PdfSummaryPeriod.thisMonth => stamp.year,
      PdfSummaryPeriod.lastMonth => DateTime(
        stamp.year,
        stamp.month - 1,
        1,
      ).year,
      PdfSummaryPeriod.selectMonthYear => selectedYear ?? range.endDate.year,
      PdfSummaryPeriod.thisYear => stamp.year,
      PdfSummaryPeriod.lastYear => stamp.year - 1,
      _ => range.endDate.year,
    };
    final int? storageMonth = switch (period) {
      PdfSummaryPeriod.thisMonth => stamp.month,
      PdfSummaryPeriod.lastMonth => DateTime(
        stamp.year,
        stamp.month - 1,
        1,
      ).month,
      PdfSummaryPeriod.selectMonthYear =>
        (selectedMonth ?? range.endDate.month).clamp(1, 12),
      _ => null,
    };

    return SinglePagePdfData(
      period: period,
      range: range,
      profileName: resolveProfileName(data),
      currency: data.currency,
      generatedAt: stamp,
      totalIncomeMinor: totalIncomeMinor,
      totalExpensesMinor: totalExpensesMinor,
      totalSavingsMinor: totalIncomeMinor - totalExpensesMinor,
      totalTransactions: totalTransactions,
      incomeCount: incomeCount,
      expenseCount: expenseCount,
      averageTransactionMinor: averageTransactionMinor,
      averageDailyExpenseMinor: averageDailyExpenseMinor,
      highestExpense: highestExpense,
      lowestExpense: lowestExpense,
      categories: categories,
      allTransactions: inPeriod,
      displayedTransactions: displayed,
      omittedTransactionCount: omittedCount,
      storageYear: storageYear,
      storageMonth: storageMonth,
    );
  }

  static String canonicalFileName(SinglePagePdfData data) {
    switch (data.period) {
      case PdfSummaryPeriod.thisMonth:
      case PdfSummaryPeriod.lastMonth:
      case PdfSummaryPeriod.selectMonthYear:
        final int m = (data.storageMonth ?? data.range.endDate.month).clamp(
          1,
          12,
        );
        return 'Kanakupillai_Summary_${monthNames[m - 1]}_${data.storageYear}.pdf';
      case PdfSummaryPeriod.thisYear:
      case PdfSummaryPeriod.lastYear:
        return 'Kanakupillai_Summary_${data.storageYear}.pdf';
      case PdfSummaryPeriod.customRange:
        return 'Kanakupillai_Summary_Custom_Date.pdf';
      case PdfSummaryPeriod.today:
        return 'Kanakupillai_Summary_Today.pdf';
      case PdfSummaryPeriod.yesterday:
        return 'Kanakupillai_Summary_Yesterday.pdf';
      case PdfSummaryPeriod.thisWeek:
        return 'Kanakupillai_Summary_This_Week.pdf';
      case PdfSummaryPeriod.lastWeek:
        return 'Kanakupillai_Summary_Last_Week.pdf';
      case PdfSummaryPeriod.allTime:
        return 'Kanakupillai_Summary_All_Time.pdf';
    }
  }

  Future<pw.ThemeData?> _loadFontTheme() async {
    if (_cachedUnicodeTheme != null) return _cachedUnicodeTheme;
    try {
      final ByteData fontData = await rootBundle.load(
        'assets/fonts/Inter-Variable.ttf',
      );
      final pw.Font ttf = pw.Font.ttf(fontData);
      _cachedUnicodeTheme = pw.ThemeData.withFont(
        base: ttf,
        bold: ttf,
        italic: ttf,
        boldItalic: ttf,
      );
      return _cachedUnicodeTheme;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _loadOfficialLogo() async {
    if (_cachedLogoBytes != null) return _cachedLogoBytes;
    try {
      final ByteData bytes = await rootBundle.load('assets/logo/AppLogo.png');
      _cachedLogoBytes = bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
      return _cachedLogoBytes;
    } catch (_) {
      return null;
    }
  }

  String _fmtMoney(
    int minor, {
    required String currency,
    required bool hasUnicodeFont,
  }) {
    final String formatted = formatMoney(minor, currency: currency);
    if (hasUnicodeFont) return formatted;
    return formatted
        .replaceAll('₹', 'Rs. ')
        .replaceAll('−', '-')
        .replaceAll('\u2212', '-');
  }

  static String _truncate(String value, int maxChars) {
    final String cleaned = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.length <= maxChars) return cleaned;
    return '${cleaned.substring(0, maxChars - 1)}…';
  }

  /// Generates a strictly 1-page A4 financial summary PDF.
  Future<Uint8List> buildSinglePageSummaryPdf(SinglePagePdfData data) async {
    final pw.ThemeData? fontTheme = await _loadFontTheme();
    final bool hasUnicodeFont = fontTheme != null;
    final Uint8List? logoBytes = await _loadOfficialLogo();
    final pw.MemoryImage? logoImage = logoBytes == null
        ? null
        : pw.MemoryImage(logoBytes);

    String money(int minor) => _fmtMoney(
      minor,
      currency: data.currency,
      hasUnicodeFont: hasUnicodeFont,
    );

    final pw.Document doc = pw.Document(
      title: 'Kanakupillai Financial Summary - ${data.range.label}',
      author: 'Kanakupillai',
    );

    final String generatedLabel =
        '${formatDate(data.generatedAt)} · ${DateFormat('HH:mm').format(data.generatedAt)}';

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(22, 18, 22, 18),
        theme: fontTheme,
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: <pw.Widget>[
              _buildHeader(
                logoImage: logoImage,
                profileName: data.profileName,
                periodLabel: data.range.label,
                generatedLabel: generatedLabel,
              ),
              pw.SizedBox(height: 8),
              _sectionHeader('FINANCIAL SUMMARY'),
              pw.SizedBox(height: 4),
              _buildSummaryGrid(data: data, money: money),
              pw.SizedBox(height: 8),
              _sectionHeader(
                'CATEGORY SUMMARY (${data.categories.length} ${data.categories.length == 1 ? 'category' : 'categories'})',
              ),
              pw.SizedBox(height: 4),
              _buildCategoryTable(data: data, money: money),
              pw.SizedBox(height: 8),
              _buildTransactionsHeader(data),
              pw.SizedBox(height: 4),
              _buildTransactionsTable(data: data, money: money),
              if (data.isPartialTransactionList) ...<pw.Widget>[
                pw.SizedBox(height: 5),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: pw.BoxDecoration(
                    color: _amberBannerBg,
                    borderRadius: pw.BorderRadius.circular(4),
                    border: pw.Border.all(
                      color: _amberBannerBorder,
                      width: 0.7,
                    ),
                  ),
                  child: pw.Text(
                    'Note: Showing recent ${data.displayedTransactionCount} of ${data.totalTransactions} transactions '
                    '(${data.omittedTransactionCount} older transactions not listed to fit one A4 page). '
                    'Export the complete transaction list as CSV from the Export screen.',
                    style: pw.TextStyle(
                      fontSize: 7.5,
                      fontWeight: pw.FontWeight.bold,
                      color: _slateDark,
                    ),
                  ),
                ),
              ] else if (data.totalTransactions > 0) ...<pw.Widget>[
                pw.SizedBox(height: 4),
                pw.Text(
                  'All ${data.totalTransactions} transactions in this period are listed above.',
                  style: const pw.TextStyle(fontSize: 7.5, color: _slateMuted),
                ),
              ],
              pw.Spacer(),
              pw.Container(
                padding: const pw.EdgeInsets.only(top: 5),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    top: pw.BorderSide(color: _borderGrey, width: 0.6),
                  ),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: <pw.Widget>[
                    pw.Text(
                      'KANAKUPILLAI · Single-Page Financial Summary · ${data.profileName}',
                      style: const pw.TextStyle(
                        fontSize: 7.5,
                        color: _slateMuted,
                      ),
                    ),
                    pw.Text(
                      'Page 1 of 1',
                      style: pw.TextStyle(
                        fontSize: 7.5,
                        fontWeight: pw.FontWeight.bold,
                        color: _navyPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  pw.Widget _buildHeader({
    required pw.MemoryImage? logoImage,
    required String profileName,
    required String periodLabel,
    required String generatedLabel,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _navyPrimary, width: 0.9),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: <pw.Widget>[
          if (logoImage != null) ...<pw.Widget>[
            pw.Container(
              width: 36,
              height: 36,
              padding: const pw.EdgeInsets.all(2),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                borderRadius: pw.BorderRadius.circular(6),
                border: pw.Border.all(color: _borderGrey, width: 0.6),
              ),
              child: pw.Image(logoImage, fit: pw.BoxFit.contain),
            ),
            pw.SizedBox(width: 10),
          ],
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Text(
                  'KANAKUPILLAI',
                  style: pw.TextStyle(
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                    color: _navyPrimary,
                  ),
                ),
                pw.SizedBox(height: 1),
                pw.Text(
                  'Personal Financial Summary',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    color: _slateDark,
                  ),
                ),
              ],
            ),
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: <pw.Widget>[
              pw.Text(
                'Prepared for: ${_truncate(profileName, 28)}',
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                  color: _slateDark,
                ),
              ),
              pw.Text(
                'Period: ${_truncate(periodLabel, 34)}',
                style: const pw.TextStyle(fontSize: 8, color: _slateMuted),
              ),
              pw.Text(
                'Generated: $generatedLabel',
                style: const pw.TextStyle(fontSize: 7.5, color: _slateMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _sectionHeader(String title) {
    return pw.Row(
      children: <pw.Widget>[
        pw.Container(width: 3, height: 10, color: _navyPrimary),
        pw.SizedBox(width: 5),
        pw.Text(
          title,
          style: pw.TextStyle(
            fontSize: 8.5,
            fontWeight: pw.FontWeight.bold,
            color: _navyPrimary,
          ),
        ),
      ],
    );
  }

  pw.Widget _buildSummaryGrid({
    required SinglePagePdfData data,
    required String Function(int) money,
  }) {
    final String highestValue = data.highestExpense == null
        ? '—'
        : money(data.highestExpense!.amountMinor);
    final String lowestValue = data.lowestExpense == null
        ? '—'
        : money(data.lowestExpense!.amountMinor);
    final String highestSub = data.highestExpense == null
        ? 'No expenses'
        : _truncate(data.highestExpense!.title, 18);
    final String lowestSub = data.lowestExpense == null
        ? 'No expenses'
        : _truncate(data.lowestExpense!.title, 18);

    return pw.Column(
      children: <pw.Widget>[
        pw.Row(
          children: <pw.Widget>[
            _kpiCell(
              'Total Income',
              money(data.totalIncomeMinor),
              valueColor: _incomeGreen,
            ),
            pw.SizedBox(width: 5),
            _kpiCell(
              'Total Expenses',
              money(data.totalExpensesMinor),
              valueColor: _expenseRed,
            ),
            pw.SizedBox(width: 5),
            _kpiCell(
              'Total Savings',
              money(data.totalSavingsMinor),
              valueColor: data.totalSavingsMinor >= 0
                  ? _incomeGreen
                  : _expenseRed,
            ),
            pw.SizedBox(width: 5),
            _kpiCell('Total Transactions', '${data.totalTransactions}'),
            pw.SizedBox(width: 5),
            _kpiCell('Avg. Transaction', money(data.averageTransactionMinor)),
          ],
        ),
        pw.SizedBox(height: 5),
        pw.Row(
          children: <pw.Widget>[
            _kpiCell(
              'Avg. Daily Expense',
              money(data.averageDailyExpenseMinor),
            ),
            pw.SizedBox(width: 5),
            _kpiCell(
              'Highest Expense',
              highestValue,
              sub: highestSub,
              valueColor: _expenseRed,
            ),
            pw.SizedBox(width: 5),
            _kpiCell('Lowest Expense', lowestValue, sub: lowestSub),
            pw.SizedBox(width: 5),
            _kpiCell(
              'Income Txns',
              '${data.incomeCount}',
              valueColor: _incomeGreen,
            ),
            pw.SizedBox(width: 5),
            _kpiCell(
              'Expense Txns',
              '${data.expenseCount}',
              valueColor: _expenseRed,
            ),
          ],
        ),
      ],
    );
  }

  pw.Widget _kpiCell(
    String label,
    String value, {
    String? sub,
    PdfColor valueColor = _slateDark,
  }) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: pw.BoxDecoration(
          color: _softTint,
          borderRadius: pw.BorderRadius.circular(4),
          border: pw.Border.all(color: _borderGrey, width: 0.6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Text(
              label,
              maxLines: 1,
              style: const pw.TextStyle(fontSize: 7, color: _slateMuted),
            ),
            pw.SizedBox(height: 1.5),
            pw.Text(
              value,
              maxLines: 1,
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: valueColor,
              ),
            ),
            if (sub != null && sub.isNotEmpty) ...<pw.Widget>[
              pw.SizedBox(height: 1),
              pw.Text(
                sub,
                maxLines: 1,
                style: const pw.TextStyle(fontSize: 6.5, color: _slateMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  pw.Widget _buildCategoryTable({
    required SinglePagePdfData data,
    required String Function(int) money,
  }) {
    if (data.categories.isEmpty) {
      return pw.Container(
        padding: const pw.EdgeInsets.all(6),
        decoration: pw.BoxDecoration(
          color: _softTint,
          borderRadius: pw.BorderRadius.circular(4),
          border: pw.Border.all(color: _borderGrey, width: 0.6),
        ),
        child: pw.Text(
          'No expense categories recorded for this reporting period.',
          style: const pw.TextStyle(fontSize: 8, color: _slateMuted),
        ),
      );
    }

    final List<List<String>> rows = <List<String>>[
      for (final SinglePageCategoryRow c in data.categories)
        <String>[
          _truncate(c.categoryName, 34),
          '${c.transactionCount}',
          '${c.percentage.toStringAsFixed(1)}%',
          money(c.totalMinor),
        ],
      <String>[
        'Grand Total',
        '${data.expenseCount}',
        data.totalExpensesMinor > 0 ? '100.0%' : '0.0%',
        money(data.totalExpensesMinor),
      ],
    ];

    return pw.TableHelper.fromTextArray(
      headers: const <String>['Category', 'Count', 'Share %', 'Total Amount'],
      data: rows,
      headerStyle: pw.TextStyle(
        fontSize: 7.5,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
      ),
      headerDecoration: const pw.BoxDecoration(color: _navyPrimary),
      cellStyle: const pw.TextStyle(fontSize: 7.5, color: _slateDark),
      oddRowDecoration: const pw.BoxDecoration(color: _softTint),
      border: pw.TableBorder.all(color: _borderGrey, width: 0.5),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 2.5),
      columnWidths: const <int, pw.TableColumnWidth>{
        0: pw.FlexColumnWidth(3.2),
        1: pw.FlexColumnWidth(0.9),
        2: pw.FlexColumnWidth(1.0),
        3: pw.FlexColumnWidth(1.5),
      },
      cellAlignments: const <int, pw.Alignment>{
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerRight,
        2: pw.Alignment.centerRight,
        3: pw.Alignment.centerRight,
      },
    );
  }

  pw.Widget _buildTransactionsHeader(SinglePagePdfData data) {
    final String heading = data.totalTransactions == 0
        ? 'TRANSACTION OVERVIEW (0 records)'
        : data.isPartialTransactionList
        ? 'TRANSACTION OVERVIEW (Recent ${data.displayedTransactionCount} of ${data.totalTransactions} · Newest First)'
        : 'COMPLETE TRANSACTION LIST (${data.totalTransactions} of ${data.totalTransactions} · Newest First)';
    return _sectionHeader(heading);
  }

  pw.Widget _buildTransactionsTable({
    required SinglePagePdfData data,
    required String Function(int) money,
  }) {
    if (data.displayedTransactions.isEmpty) {
      return pw.Container(
        padding: const pw.EdgeInsets.all(7),
        decoration: pw.BoxDecoration(
          color: _softTint,
          borderRadius: pw.BorderRadius.circular(4),
          border: pw.Border.all(color: _borderGrey, width: 0.6),
        ),
        child: pw.Text(
          'No income or expense transactions recorded in this period.',
          style: const pw.TextStyle(fontSize: 8, color: _slateMuted),
        ),
      );
    }

    final DateFormat dateFmt = DateFormat('dd MMM yyyy');
    final List<List<String>> rows = <List<String>>[
      for (int i = 0; i < data.displayedTransactions.length; i++)
        () {
          final ExpenseTransaction tx = data.displayedTransactions[i];
          final String cat = tx.categoryName.trim().isEmpty
              ? 'General'
              : TextCapitalizer.label(tx.categoryName);
          return <String>[
            '${i + 1}',
            dateFmt.format(tx.occurredAt),
            tx.type == TransactionType.income ? 'Income' : 'Expense',
            _truncate(cat, 18),
            _truncate(tx.title, 28),
            money(tx.amountMinor),
          ];
        }(),
    ];

    return pw.TableHelper.fromTextArray(
      headers: const <String>[
        'S.No',
        'Date',
        'Type',
        'Category',
        'Description',
        'Amount',
      ],
      data: rows,
      headerStyle: pw.TextStyle(
        fontSize: 7.5,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
      ),
      headerDecoration: const pw.BoxDecoration(color: _navyPrimary),
      cellStyle: const pw.TextStyle(fontSize: 7.3, color: _slateDark),
      oddRowDecoration: const pw.BoxDecoration(color: _softTint),
      border: pw.TableBorder.all(color: _borderGrey, width: 0.45),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.2),
      columnWidths: const <int, pw.TableColumnWidth>{
        0: pw.FlexColumnWidth(0.55),
        1: pw.FlexColumnWidth(1.25),
        2: pw.FlexColumnWidth(0.85),
        3: pw.FlexColumnWidth(1.55),
        4: pw.FlexColumnWidth(2.4),
        5: pw.FlexColumnWidth(1.35),
      },
      cellAlignments: const <int, pw.Alignment>{
        0: pw.Alignment.center,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.centerLeft,
        3: pw.Alignment.centerLeft,
        4: pw.Alignment.centerLeft,
        5: pw.Alignment.centerRight,
      },
    );
  }

  /// Generates RFC-4180 UTF-8 CSV containing EVERY transaction in [data.allTransactions]
  /// for optional full export when a single-page PDF shows a partial overview.
  String buildTransactionsCsv(SinglePagePdfData data) {
    String csvCell(String raw) {
      final String escaped = raw.replaceAll('"', '""');
      return '"$escaped"';
    }

    final StringBuffer out = StringBuffer('\uFEFF');
    out.writeln(
      'S.No,Date,Time,Type,Category,Description,Amount,Payment Method,Notes,Transaction ID',
    );
    final DateFormat dateFmt = DateFormat('yyyy-MM-dd');
    final DateFormat timeFmt = DateFormat('HH:mm');
    for (int i = 0; i < data.allTransactions.length; i++) {
      final ExpenseTransaction tx = data.allTransactions[i];
      out.writeln(
        <String>[
          '${i + 1}',
          csvCell(dateFmt.format(tx.occurredAt)),
          csvCell(timeFmt.format(tx.occurredAt)),
          csvCell(tx.type == TransactionType.income ? 'Income' : 'Expense'),
          csvCell(TextCapitalizer.label(tx.categoryName)),
          csvCell(tx.title),
          csvCell((tx.amountMinor / 100).toStringAsFixed(2)),
          csvCell(tx.paymentMethod),
          csvCell(tx.notes),
          csvCell(tx.id),
        ].join(','),
      );
    }
    return out.toString();
  }

  Future<File> saveTransactionsCsvToTemp(SinglePagePdfData data) async {
    final String csv = buildTransactionsCsv(data);
    final String base = canonicalFileName(data).replaceAll('.pdf', '_Full.csv');
    final File file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}$base',
    );
    await file.writeAsBytes(utf8.encode(csv), flush: true);
    return file;
  }

  Future<void> shareExistingFile(
    String filePath, {
    required String mimeType,
    required String subject,
    required String text,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(filePath, mimeType: mimeType)],
        subject: subject,
        text: text,
      ),
    );
  }
}

class _CategoryAccumulator {
  _CategoryAccumulator(this.name);

  final String name;
  int totalMinor = 0;
  int count = 0;
}
