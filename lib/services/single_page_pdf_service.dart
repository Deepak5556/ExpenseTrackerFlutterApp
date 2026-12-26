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
import '../models/person_model.dart';

/// All 11 reporting periods supported by the Kanakupillai PDF export flow.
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
    required this.highestCategory,
    required this.lowestCategory,
    required this.allTransactions,
    required this.expenseTransactions,
    required this.displayedTransactions,
    required this.paidByByTxId,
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
  final SinglePageCategoryRow? highestCategory;
  final SinglePageCategoryRow? lowestCategory;
  final List<ExpenseTransaction> allTransactions;
  final List<ExpenseTransaction> expenseTransactions;
  final List<ExpenseTransaction> displayedTransactions;
  final Map<String, String> paidByByTxId;
  final int omittedTransactionCount;
  final int storageYear;
  final int? storageMonth;

  bool get isPartialTransactionList => omittedTransactionCount > 0;
  int get displayedTransactionCount => displayedTransactions.length;
}

/// Read-only financial calculator and multi-page A4 red-orange PDF generator.
///
/// Guarantees:
/// - Includes every matching expense transaction across as many A4 pages as needed.
/// - Uses `assets/logo/AppLogo.png` as the official Kanakupillai logo.
/// - Never truncates descriptions, categories, or transaction lists.
/// - Never modifies Google Sheets data or fabricates summary numbers.
class SinglePagePdfService {
  Uint8List? _cachedLogoBytes;
  pw.ThemeData? _cachedUnicodeTheme;
  File? _lastTempCsvFile;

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

  // Kanakupillai official red-orange theme colors matching AppColors
  static const PdfColor _brandRed = PdfColor.fromInt(0xFFB3260F);
  static const PdfColor _brandMiddle = PdfColor.fromInt(0xFFC23212);
  static const PdfColor _brandOrange = PdfColor.fromInt(0xFFC93B12);
  static const PdfColor _accentOrange = PdfColor.fromInt(0xFFEA580C);
  static const PdfColor _slateDark = PdfColor.fromInt(0xFF1C1917);
  static const PdfColor _slateMuted = PdfColor.fromInt(0xFF57534E);
  static const PdfColor _borderWarm = PdfColor.fromInt(0xFFE7DDD9);
  static const PdfColor _rowAltBg = PdfColor.fromInt(0xFFFAF7F6);
  static const PdfColor _peachSurface = PdfColor.fromInt(0xFFFFF4ED);
  static const PdfColor _roseSurface = PdfColor.fromInt(0xFFFDECEC);
  static const PdfColor _orangePillBg = PdfColor.fromInt(0xFFFFEADD);
  static const PdfColor _incomeGreen = PdfColor.fromInt(0xFF0B7A3B);
  static const PdfColor _expenseRed = PdfColor.fromInt(0xFFB3261E);

  static const pw.LinearGradient _heroGradient = pw.LinearGradient(
    colors: <PdfColor>[_brandRed, _brandMiddle, _brandOrange],
    begin: pw.Alignment.topLeft,
    end: pw.Alignment.bottomRight,
  );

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

  static String _resolvePaidBy(
    ExpenseTransaction tx,
    Map<String, String> peopleById,
  ) {
    final String id = tx.paidById.trim();
    if (id.isNotEmpty) {
      if (id == PersonModel.selfId) return 'Me';
      final String? matched = peopleById[id];
      if (matched != null && matched.trim().isNotEmpty) {
        return TextCapitalizer.label(matched.trim());
      }
    }
    final String raw = tx.paidBy.trim();
    if (raw.isEmpty || raw.toLowerCase() == PersonModel.selfId) return 'Me';
    return TextCapitalizer.label(raw);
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
          label: 'This Week (${formatDate(monday)} - ${formatDate(ref)})',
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
              'Last Week (${formatDate(lastMonday)} - ${formatDate(lastSunday)})',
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
          label: '${formatDate(s)} - ${formatDate(e)}',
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
          label: 'All Time (${formatDate(earliest)} - ${formatDate(latest)})',
          isAllTime: true,
        );
    }
  }

  /// Computes a read-only [SinglePagePdfData] snapshot for the chosen period,
  /// preserving EVERY matching expense record and all active expense categories.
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

    // Filter cleanly using device local calendar dates, sorted chronologically
    // (oldest -> newest) for clear ledger statement reading.
    final List<ExpenseTransaction> inPeriod =
        cleanAll
            .where((ExpenseTransaction tx) {
              if (range.isAllTime) return true;
              final DateTime day = _dayOnly(tx.occurredAt);
              return !day.isBefore(range.startDate) &&
                  !day.isAfter(range.endDate);
            })
            .toList(growable: false)
          ..sort((ExpenseTransaction a, ExpenseTransaction b) {
            final int cmp = a.occurredAt.compareTo(b.occurredAt);
            return cmp != 0 ? cmp : a.id.compareTo(b.id);
          });

    int totalIncomeMinor = 0;
    int totalExpensesMinor = 0;
    int incomeCount = 0;
    int expenseCount = 0;
    ExpenseTransaction? highestExpense;
    ExpenseTransaction? lowestExpense;

    final Map<String, ExpenseCategory> categoryById = <String, ExpenseCategory>{
      for (final ExpenseCategory cat in data.categories) cat.id.trim(): cat,
    };
    final Map<String, String> peopleById = <String, String>{
      for (final PersonModel p in data.people) p.id.trim(): p.name.trim(),
    };
    final Map<String, _CategoryAccumulator> categoryMap =
        <String, _CategoryAccumulator>{};
    final List<ExpenseTransaction> expenseTransactions = <ExpenseTransaction>[];
    final Map<String, String> paidByByTxId = <String, String>{};

    for (final ExpenseTransaction tx in inPeriod) {
      if (tx.type == TransactionType.income) {
        totalIncomeMinor += tx.amountMinor;
        incomeCount++;
      } else {
        expenseTransactions.add(tx);
        paidByByTxId[tx.id] = _resolvePaidBy(tx, peopleById);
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

    // Include ALL categories that have recorded expenses (never omit any).
    final List<_CategoryAccumulator> sortedCats = categoryMap.values.toList()
      ..sort(
        (_CategoryAccumulator a, _CategoryAccumulator b) =>
            b.totalMinor.compareTo(a.totalMinor),
      );

    final List<SinglePageCategoryRow> categories = <SinglePageCategoryRow>[
      for (final _CategoryAccumulator item in sortedCats)
        SinglePageCategoryRow(
          categoryName: item.name,
          totalMinor: item.totalMinor,
          percentage: totalExpensesMinor <= 0
              ? 0
              : (item.totalMinor * 100.0) / totalExpensesMinor,
          transactionCount: item.count,
        ),
    ];

    final SinglePageCategoryRow? highestCategory = categories.isEmpty
        ? null
        : categories.first;
    final SinglePageCategoryRow? lowestCategory = categories.isEmpty
        ? null
        : categories.last;

    final int totalTransactions = incomeCount + expenseCount;
    final int combinedMinor = totalIncomeMinor + totalExpensesMinor;
    final int averageTransactionMinor = totalTransactions == 0
        ? 0
        : (combinedMinor / totalTransactions).round();
    final int averageDailyExpenseMinor = range.calendarDays <= 0
        ? 0
        : (totalExpensesMinor / range.calendarDays).round();

    // Respect optional test override if explicitly supplied, otherwise include ALL expenses.
    final List<ExpenseTransaction> displayed =
        maxDisplayedTransactionsOverride != null &&
            expenseTransactions.length > maxDisplayedTransactionsOverride
        ? expenseTransactions.sublist(0, maxDisplayedTransactionsOverride)
        : expenseTransactions;
    final int omittedCount = expenseTransactions.length - displayed.length;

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
      highestCategory: highestCategory,
      lowestCategory: lowestCategory,
      allTransactions: inPeriod,
      expenseTransactions: expenseTransactions,
      displayedTransactions: displayed,
      paidByByTxId: paidByByTxId,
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

  static String _cleanText(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');

  static String _compactTitle(String value, int maxChars) {
    final String cleaned = _cleanText(value);
    if (cleaned.length <= maxChars) return cleaned;
    return '${cleaned.substring(0, maxChars - 1)}…';
  }

  /// Backwards-compatible entry point delegating to [buildFinancialReportPdf].
  Future<Uint8List> buildSinglePageSummaryPdf(SinglePagePdfData data) =>
      buildFinancialReportPdf(data);

  /// Generates a complete multi-page A4 red-orange Kanakupillai Expense Report PDF.
  Future<Uint8List> buildFinancialReportPdf(SinglePagePdfData data) async {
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
      title: 'Kanakupillai Expense Report - ${data.range.label}',
      author: 'Kanakupillai',
    );

    final String generatedLabel =
        '${formatDate(data.generatedAt)} · ${DateFormat('hh:mm a').format(data.generatedAt)}';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(26, 22, 26, 26),
        theme: fontTheme,
        header: (pw.Context context) {
          if (context.pageNumber == 1) {
            return pw.SizedBox.shrink();
          }
          return _buildContinuationHeader(
            periodLabel: data.range.label,
            profileName: data.profileName,
          );
        },
        footer: (pw.Context context) => _buildFooter(
          profileName: data.profileName,
          generatedLabel: generatedLabel,
          pageNumber: context.pageNumber,
          pagesCount: context.pagesCount,
        ),
        build: (pw.Context context) {
          final List<pw.Widget> content = <pw.Widget>[
            _buildGradientHeader(
              logoImage: logoImage,
              profileName: data.profileName,
              periodLabel: data.range.label,
              generatedLabel: generatedLabel,
            ),
            pw.SizedBox(height: 14),
            _sectionHeader('OVERALL FINANCIAL SUMMARY'),
            pw.SizedBox(height: 8),
            _buildSummaryGrid(data: data, money: money),
            pw.SizedBox(height: 14),
            _sectionHeader(
              'CATEGORY-WISE EXPENSE ANALYSIS (${data.categories.length})',
            ),
            pw.SizedBox(height: 8),
            ..._buildCategoryAnalysis(data: data, money: money),
            pw.SizedBox(height: 14),
            _sectionHeader(
              'EXPENSE TRANSACTIONS (${data.displayedTransactions.length} ${data.displayedTransactions.length == 1 ? 'record' : 'records'})',
            ),
            pw.SizedBox(height: 8),
          ];

          if (data.displayedTransactions.isEmpty) {
            content.add(_buildEmptyTransactionsBox());
          } else {
            content.add(
              _buildExpenseTransactionsTable(data: data, money: money),
            );
            content.add(pw.SizedBox(height: 8));
            content.add(_buildPeriodTotalBanner(data: data, money: money));
          }
          return content;
        },
      ),
    );

    return doc.save();
  }

  pw.Widget _buildGradientHeader({
    required pw.MemoryImage? logoImage,
    required String profileName,
    required String periodLabel,
    required String generatedLabel,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: pw.BoxDecoration(
        gradient: _heroGradient,
        borderRadius: pw.BorderRadius.circular(10),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: <pw.Widget>[
          if (logoImage != null) ...<pw.Widget>[
            pw.Container(
              width: 44,
              height: 44,
              padding: const pw.EdgeInsets.all(4),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Image(logoImage, fit: pw.BoxFit.contain),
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
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                    letterSpacing: 0.6,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  'Expense & Financial Analysis Report',
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColor.fromInt(0xFFFCF2EE),
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 10),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: <pw.Widget>[
              pw.Text(
                'Prepared for: $profileName',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.white,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                'Period: $periodLabel',
                style: const pw.TextStyle(
                  fontSize: 8.5,
                  color: PdfColor.fromInt(0xFFFCF2EE),
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                'Generated: $generatedLabel',
                style: const pw.TextStyle(
                  fontSize: 7.5,
                  color: PdfColor.fromInt(0xFFFDE6DC),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildContinuationHeader({
    required String periodLabel,
    required String profileName,
  }) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 10),
      padding: const pw.EdgeInsets.only(bottom: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: _brandOrange, width: 1.0),
        ),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: <pw.Widget>[
          pw.Text(
            'KANAKUPILLAI · Expense Report',
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: _brandRed,
            ),
          ),
          pw.Text(
            '$periodLabel · $profileName',
            style: const pw.TextStyle(fontSize: 8, color: _slateMuted),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildFooter({
    required String profileName,
    required String generatedLabel,
    required int pageNumber,
    required int pagesCount,
  }) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 8),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _borderWarm, width: 0.7)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: <pw.Widget>[
          pw.Text(
            'Kanakupillai · $profileName · Generated $generatedLabel',
            style: const pw.TextStyle(fontSize: 7.5, color: _slateMuted),
          ),
          pw.Text(
            'Page $pageNumber of $pagesCount',
            style: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: _brandRed,
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _sectionHeader(String title) {
    return pw.Row(
      children: <pw.Widget>[
        pw.Container(
          width: 4,
          height: 12,
          decoration: pw.BoxDecoration(
            gradient: _heroGradient,
            borderRadius: pw.BorderRadius.circular(2),
          ),
        ),
        pw.SizedBox(width: 6),
        pw.Text(
          title,
          style: pw.TextStyle(
            fontSize: 9.5,
            fontWeight: pw.FontWeight.bold,
            color: _brandRed,
            letterSpacing: 0.3,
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
        : _compactTitle(data.highestExpense!.title, 20);
    final String lowestSub = data.lowestExpense == null
        ? 'No expenses'
        : _compactTitle(data.lowestExpense!.title, 20);

    return pw.Column(
      children: <pw.Widget>[
        pw.Row(
          children: <pw.Widget>[
            _kpiCell(
              'Total Income',
              money(data.totalIncomeMinor),
              valueColor: _incomeGreen,
              bgColor: _rowAltBg,
            ),
            pw.SizedBox(width: 6),
            _kpiCell(
              'Total Expenses',
              money(data.totalExpensesMinor),
              valueColor: _expenseRed,
              bgColor: _roseSurface,
            ),
            pw.SizedBox(width: 6),
            _kpiCell(
              'Total Savings',
              money(data.totalSavingsMinor),
              valueColor: data.totalSavingsMinor >= 0
                  ? _incomeGreen
                  : _expenseRed,
              bgColor: _peachSurface,
            ),
            pw.SizedBox(width: 6),
            _kpiCell(
              'Total Transactions',
              '${data.totalTransactions}',
              bgColor: _rowAltBg,
            ),
            pw.SizedBox(width: 6),
            _kpiCell(
              'Avg. Transaction',
              money(data.averageTransactionMinor),
              bgColor: _rowAltBg,
            ),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Row(
          children: <pw.Widget>[
            _kpiCell(
              'Avg. Daily Expense',
              money(data.averageDailyExpenseMinor),
              bgColor: _peachSurface,
            ),
            pw.SizedBox(width: 6),
            _kpiCell(
              'Highest Expense',
              highestValue,
              sub: highestSub,
              valueColor: _expenseRed,
              bgColor: _roseSurface,
            ),
            pw.SizedBox(width: 6),
            _kpiCell(
              'Lowest Expense',
              lowestValue,
              sub: lowestSub,
              bgColor: _rowAltBg,
            ),
            pw.SizedBox(width: 6),
            _kpiCell(
              'Income Txns',
              '${data.incomeCount}',
              valueColor: _incomeGreen,
              bgColor: _rowAltBg,
            ),
            pw.SizedBox(width: 6),
            _kpiCell(
              'Expense Txns',
              '${data.expenseCount}',
              valueColor: _expenseRed,
              bgColor: _rowAltBg,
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
    PdfColor bgColor = _rowAltBg,
  }) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
        decoration: pw.BoxDecoration(
          color: bgColor,
          borderRadius: pw.BorderRadius.circular(5),
          border: pw.Border.all(color: _borderWarm, width: 0.6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Text(
              label,
              maxLines: 1,
              style: const pw.TextStyle(fontSize: 7, color: _slateMuted),
            ),
            pw.SizedBox(height: 2),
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
              pw.SizedBox(height: 1.5),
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

  List<pw.Widget> _buildCategoryAnalysis({
    required SinglePagePdfData data,
    required String Function(int) money,
  }) {
    if (data.categories.isEmpty) {
      return <pw.Widget>[
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: _rowAltBg,
            borderRadius: pw.BorderRadius.circular(5),
            border: pw.Border.all(color: _borderWarm, width: 0.6),
          ),
          child: pw.Text(
            'No expense categories recorded for this reporting period.',
            style: const pw.TextStyle(fontSize: 8.5, color: _slateMuted),
          ),
        ),
      ];
    }

    final SinglePageCategoryRow? highCat = data.highestCategory;
    final SinglePageCategoryRow? lowCat = data.lowestCategory;

    final pw.Widget highlightRow = pw.Row(
      children: <pw.Widget>[
        if (highCat != null)
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 6,
              ),
              decoration: pw.BoxDecoration(
                color: _roseSurface,
                borderRadius: pw.BorderRadius.circular(5),
                border: pw.Border.all(color: _brandRed, width: 0.7),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  pw.Text(
                    'HIGHEST SPENDING CATEGORY',
                    style: pw.TextStyle(
                      fontSize: 6.8,
                      fontWeight: pw.FontWeight.bold,
                      color: _brandRed,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    '${highCat.categoryName} · ${money(highCat.totalMinor)} (${highCat.percentage.toStringAsFixed(1)}%)',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                      color: _slateDark,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (highCat != null && lowCat != null) pw.SizedBox(width: 8),
        if (lowCat != null)
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 6,
              ),
              decoration: pw.BoxDecoration(
                color: _peachSurface,
                borderRadius: pw.BorderRadius.circular(5),
                border: pw.Border.all(color: _accentOrange, width: 0.7),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  pw.Text(
                    'LOWEST SPENDING CATEGORY',
                    style: pw.TextStyle(
                      fontSize: 6.8,
                      fontWeight: pw.FontWeight.bold,
                      color: _brandOrange,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    '${lowCat.categoryName} · ${money(lowCat.totalMinor)} (${lowCat.percentage.toStringAsFixed(1)}%)',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                      color: _slateDark,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );

    final List<pw.TableRow> rows = <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(gradient: _heroGradient),
        children: <pw.Widget>[
          _tableHeaderCell('Category', align: pw.TextAlign.left),
          _tableHeaderCell('Transactions', align: pw.TextAlign.right),
          _tableHeaderCell('Share %', align: pw.TextAlign.right),
          _tableHeaderCell('Total Amount', align: pw.TextAlign.right),
        ],
      ),
      for (int i = 0; i < data.categories.length; i++)
        () {
          final SinglePageCategoryRow c = data.categories[i];
          final bool isHigh =
              highCat != null &&
              c.categoryName == highCat.categoryName &&
              data.categories.length > 1;
          final bool isLow =
              lowCat != null &&
              c.categoryName == lowCat.categoryName &&
              data.categories.length > 1 &&
              !isHigh;
          final String badge = isHigh
              ? ' (Highest)'
              : isLow
              ? ' (Lowest)'
              : '';
          final pw.BoxDecoration rowDeco = isHigh
              ? const pw.BoxDecoration(color: _roseSurface)
              : isLow
              ? const pw.BoxDecoration(color: _peachSurface)
              : i.isOdd
              ? const pw.BoxDecoration(color: _rowAltBg)
              : const pw.BoxDecoration(color: PdfColors.white);
          return pw.TableRow(
            decoration: rowDeco,
            children: <pw.Widget>[
              _tableBodyCell(
                '${c.categoryName}$badge',
                bold: isHigh || isLow,
                color: isHigh ? _brandRed : _slateDark,
              ),
              _tableBodyCell(
                '${c.transactionCount}',
                align: pw.TextAlign.right,
              ),
              _tableBodyCell(
                '${c.percentage.toStringAsFixed(1)}%',
                align: pw.TextAlign.right,
              ),
              _tableBodyCell(
                money(c.totalMinor),
                align: pw.TextAlign.right,
                bold: true,
              ),
            ],
          );
        }(),
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _orangePillBg),
        children: <pw.Widget>[
          _tableBodyCell('Grand Total', bold: true, color: _brandRed),
          _tableBodyCell(
            '${data.expenseCount}',
            align: pw.TextAlign.right,
            bold: true,
            color: _brandRed,
          ),
          _tableBodyCell(
            data.totalExpensesMinor > 0 ? '100.0%' : '0.0%',
            align: pw.TextAlign.right,
            bold: true,
            color: _brandRed,
          ),
          _tableBodyCell(
            money(data.totalExpensesMinor),
            align: pw.TextAlign.right,
            bold: true,
            color: _brandRed,
          ),
        ],
      ),
    ];

    return <pw.Widget>[
      highlightRow,
      pw.SizedBox(height: 8),
      pw.Table(
        border: pw.TableBorder.all(color: _borderWarm, width: 0.6),
        columnWidths: const <int, pw.TableColumnWidth>{
          0: pw.FlexColumnWidth(3.2),
          1: pw.FlexColumnWidth(1.1),
          2: pw.FlexColumnWidth(1.0),
          3: pw.FlexColumnWidth(1.6),
        },
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        children: rows,
      ),
    ];
  }

  pw.Widget _buildEmptyTransactionsBox() {
    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: _rowAltBg,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _borderWarm, width: 0.7),
      ),
      child: pw.Text(
        'No transactions found for this reporting period.',
        style: const pw.TextStyle(fontSize: 9, color: _slateMuted),
      ),
    );
  }

  pw.Widget _buildExpenseTransactionsTable({
    required SinglePagePdfData data,
    required String Function(int) money,
  }) {
    final DateFormat dateFmt = DateFormat('dd MMM yyyy');
    final List<pw.TableRow> rows = <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(gradient: _heroGradient),
        children: <pw.Widget>[
          _tableHeaderCell('Date', align: pw.TextAlign.left),
          _tableHeaderCell('Category', align: pw.TextAlign.left),
          _tableHeaderCell('Description', align: pw.TextAlign.left),
          _tableHeaderCell('Paid By', align: pw.TextAlign.left),
          _tableHeaderCell('Amount', align: pw.TextAlign.right),
        ],
      ),
      for (int i = 0; i < data.displayedTransactions.length; i++)
        () {
          final ExpenseTransaction tx = data.displayedTransactions[i];
          final String cat = tx.categoryName.trim().isEmpty
              ? 'General'
              : TextCapitalizer.label(tx.categoryName);
          final String desc = _cleanText(tx.title).isEmpty
              ? 'Expense'
              : _cleanText(tx.title);
          final String paidBy = data.paidByByTxId[tx.id] ?? 'Me';
          return pw.TableRow(
            decoration: pw.BoxDecoration(
              color: i.isOdd ? _rowAltBg : PdfColors.white,
            ),
            children: <pw.Widget>[
              _tableBodyCell(dateFmt.format(tx.occurredAt)),
              _tableBodyCell(cat),
              _tableBodyCell(desc),
              _tableBodyCell(paidBy),
              _tableBodyCell(
                money(tx.amountMinor),
                align: pw.TextAlign.right,
                bold: true,
              ),
            ],
          );
        }(),
    ];

    return pw.Table(
      border: pw.TableBorder.all(color: _borderWarm, width: 0.55),
      columnWidths: const <int, pw.TableColumnWidth>{
        0: pw.FlexColumnWidth(1.35),
        1: pw.FlexColumnWidth(1.65),
        2: pw.FlexColumnWidth(2.8),
        3: pw.FlexColumnWidth(1.2),
        4: pw.FlexColumnWidth(1.5),
      },
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.top,
      children: rows,
    );
  }

  pw.Widget _buildPeriodTotalBanner({
    required SinglePagePdfData data,
    required String Function(int) money,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: pw.BoxDecoration(
        color: _peachSurface,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _brandRed, width: 0.9),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: <pw.Widget>[
          pw.Text(
            'Total Expense Amount (${data.displayedTransactions.length} transactions)',
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: _slateDark,
            ),
          ),
          pw.Text(
            money(data.totalExpensesMinor),
            style: pw.TextStyle(
              fontSize: 10.5,
              fontWeight: pw.FontWeight.bold,
              color: _brandRed,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _tableHeaderCell(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
    );
  }

  static pw.Widget _tableBodyCell(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool bold = false,
    PdfColor color = _slateDark,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4.5),
      child: pw.Text(
        text,
        textAlign: align,
        softWrap: true,
        style: pw.TextStyle(
          fontSize: 7.8,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color,
          lineSpacing: 1.25,
        ),
      ),
    );
  }

  /// Generates RFC-4180 UTF-8 CSV containing EVERY transaction in [data.allTransactions].
  String buildTransactionsCsv(SinglePagePdfData data) {
    String csvCell(String raw) {
      final String escaped = raw.replaceAll('"', '""');
      return '"$escaped"';
    }

    final StringBuffer out = StringBuffer('\uFEFF');
    out.writeln(
      'S.No,Date,Time,Type,Category,Description,Paid By,Amount,Payment Method,Notes,Transaction ID',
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
          csvCell(data.paidByByTxId[tx.id] ?? tx.paidBy),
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
    await cleanupTempArtifacts();
    final String csv = buildTransactionsCsv(data);
    final String base = canonicalFileName(data).replaceAll('.pdf', '_Full.csv');
    final File file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}$base',
    );
    await file.writeAsBytes(utf8.encode(csv), flush: true);
    _lastTempCsvFile = file;
    return file;
  }

  /// Safely deletes temporary CSV export files generated earlier by this service
  /// without touching permanent user-saved PDF reports.
  Future<void> cleanupTempArtifacts() async {
    final File? previous = _lastTempCsvFile;
    _lastTempCsvFile = null;
    if (previous != null) {
      try {
        if (await previous.exists()) {
          await previous.delete();
        }
      } catch (_) {}
    }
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
