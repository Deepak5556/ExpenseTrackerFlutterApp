import '../../models/expense_category.dart';
import '../../models/expense_transaction.dart';
import 'financial_summary.dart';
import 'transaction_deduplicator.dart';

enum AnalyticsPeriodMode { month, year }

class MonthlySpendPoint {
  const MonthlySpendPoint({
    required this.year,
    required this.month,
    required this.expensesMinor,
    required this.incomeMinor,
    required this.extraIncomeMinor,
    required this.effectiveSalaryMinor,
    required this.savingsMinor,
    required this.savingsRatePercent,
    required this.expenseCount,
  });

  final int year;
  final int month;
  final int expensesMinor;
  final int incomeMinor;
  final int extraIncomeMinor;
  final int effectiveSalaryMinor;
  final int savingsMinor;
  final int savingsRatePercent;
  final int expenseCount;
}

class PeriodComparisonDelta {
  const PeriodComparisonDelta({
    required this.currentMinor,
    required this.previousMinor,
    required this.previousLabel,
    required this.percentChange,
    required this.hasPreviousData,
  });

  final int currentMinor;
  final int previousMinor;
  final String previousLabel;
  final double? percentChange;
  final bool hasPreviousData;

  bool get isLower => hasPreviousData && currentMinor < previousMinor;
  bool get isHigher => hasPreviousData && currentMinor > previousMinor;
  int get roundedPercent => (percentChange ?? 0).round();
}

class CategorySpendSummary {
  const CategorySpendSummary({
    required this.categoryId,
    required this.categoryName,
    required this.amountMinor,
    required this.transactionCount,
    required this.sharePercent,
  });

  final String categoryId;
  final String categoryName;
  final int amountMinor;
  final int transactionCount;
  final double sharePercent;
}

class DailyAverageStats {
  const DailyAverageStats({
    required this.currentDailyMinor,
    required this.previousDailyMinor,
    required this.currentTotalMinor,
    required this.previousTotalMinor,
    required this.currentDays,
    required this.previousDays,
    required this.percentChange,
    required this.hasPreviousData,
  });

  final int currentDailyMinor;
  final int previousDailyMinor;
  final int currentTotalMinor;
  final int previousTotalMinor;
  final int currentDays;
  final int previousDays;
  final double? percentChange;
  final bool hasPreviousData;
}

class CategoryMonthlyComparisonItem {
  const CategoryMonthlyComparisonItem({
    required this.categoryId,
    required this.categoryName,
    required this.currentMinor,
    required this.previousMinor,
    required this.deltaMinor,
    required this.percentChange,
  });

  final String categoryId;
  final String categoryName;
  final int currentMinor;
  final int previousMinor;
  final int deltaMinor;
  final double? percentChange;
}

/// Pure, zero-safe financial and chart calculations shared across Dashboard and Analytics.
abstract final class FinanceCalculator {
  static MonthlyFinancialSummary monthlySummary({
    required List<ExpenseTransaction> transactions,
    required DateTime targetMonth,
    required int salarySettingMinor,
    String setupMonth = '',
  }) => computeMonthlySummary(
    transactions: transactions,
    targetMonth: targetMonth,
    salarySettingMinor: salarySettingMinor,
    setupMonth: setupMonth,
  );

  static BudgetGoalProgress budgetGoalProgress({
    required int spentMinor,
    required int monthlyBudgetMinor,
  }) => evaluateBudgetGoal(
    spentMinor: spentMinor,
    monthlyBudgetMinor: monthlyBudgetMinor,
  );

  /// Distinct years available in [transactions], always including [now.year], sorted descending.
  static List<int> availableYears(
    List<ExpenseTransaction> transactions, {
    DateTime? now,
  }) {
    final int currentYear = (now ?? DateTime.now()).year;
    final Set<int> years = <int>{currentYear};
    for (final ExpenseTransaction tx in transactions) {
      years.add(tx.occurredAt.year);
    }
    final List<int> sorted = years.toList()
      ..sort((int a, int b) => b.compareTo(a));
    return sorted;
  }

  /// Generates 12 monthly data points (Jan–Dec) for [year].
  static List<MonthlySpendPoint> yearlySeries({
    required List<ExpenseTransaction> transactions,
    required int year,
    required int salarySettingMinor,
    String setupMonth = '',
  }) {
    return List<MonthlySpendPoint>.generate(12, (int index) {
      final int month = index + 1;
      final MonthlyFinancialSummary summary = monthlySummary(
        transactions: transactions,
        targetMonth: DateTime(year, month, 1),
        salarySettingMinor: salarySettingMinor,
        setupMonth: setupMonth,
      );
      return MonthlySpendPoint(
        year: year,
        month: month,
        expensesMinor: summary.expensesMinor,
        incomeMinor: summary.totalIncomeMinor,
        extraIncomeMinor: summary.extraIncomeMinor,
        effectiveSalaryMinor: summary.effectiveSalaryMinor,
        savingsMinor: summary.remainingBalanceMinor,
        savingsRatePercent: summary.savingsRatePercent,
        expenseCount: summary.expenseCount,
      );
    }, growable: false);
  }

  /// Sum of expenses for the active period (`mode == month` picks [selectedMonth]; `mode == year` sums all 12).
  static int periodExpensesMinor({
    required List<MonthlySpendPoint> yearlyPoints,
    required AnalyticsPeriodMode mode,
    required int selectedMonth,
  }) {
    if (yearlyPoints.isEmpty) return 0;
    if (mode == AnalyticsPeriodMode.year) {
      return yearlyPoints.fold<int>(
        0,
        (int sum, MonthlySpendPoint p) => sum + p.expensesMinor,
      );
    }
    final int clamped = selectedMonth.clamp(1, yearlyPoints.length);
    return yearlyPoints[clamped - 1].expensesMinor;
  }

  /// Filters transactions matching [mode], [year], and (when `mode == month`) [month].
  static List<ExpenseTransaction> periodTransactions({
    required List<ExpenseTransaction> transactions,
    required AnalyticsPeriodMode mode,
    required int year,
    required int month,
  }) {
    return transactions
        .where((ExpenseTransaction tx) {
          if (tx.occurredAt.year != year) return false;
          if (mode == AnalyticsPeriodMode.month &&
              tx.occurredAt.month != month) {
            return false;
          }
          return true;
        })
        .toList(growable: false);
  }

  /// Compares current period expense total against the immediately preceding period.
  /// Returns `hasPreviousData == false` when previous period has no recorded spend (`<= 0`).
  static PeriodComparisonDelta periodComparison({
    required List<ExpenseTransaction> transactions,
    required AnalyticsPeriodMode mode,
    required int year,
    required int month,
  }) {
    const List<String> shortMonths = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    int sumExpensesFor({required int targetYear, int? targetMonth}) {
      return transactions
          .where((ExpenseTransaction tx) {
            if (tx.type != TransactionType.expense) return false;
            if (tx.occurredAt.year != targetYear) return false;
            if (targetMonth != null && tx.occurredAt.month != targetMonth) {
              return false;
            }
            return true;
          })
          .fold<int>(0, (int s, ExpenseTransaction tx) => s + tx.amountMinor);
    }

    final int currentMinor = sumExpensesFor(
      targetYear: year,
      targetMonth: mode == AnalyticsPeriodMode.month ? month : null,
    );

    final int prevYear = mode == AnalyticsPeriodMode.month
        ? (month == 1 ? year - 1 : year)
        : year - 1;
    final int? prevMonth = mode == AnalyticsPeriodMode.month
        ? (month == 1 ? 12 : month - 1)
        : null;
    final int previousMinor = sumExpensesFor(
      targetYear: prevYear,
      targetMonth: prevMonth,
    );

    final String previousLabel = prevMonth != null
        ? shortMonths[prevMonth - 1]
        : '$prevYear';

    if (previousMinor <= 0) {
      return PeriodComparisonDelta(
        currentMinor: currentMinor,
        previousMinor: 0,
        previousLabel: previousLabel,
        percentChange: null,
        hasPreviousData: false,
      );
    }

    final double pct =
        ((currentMinor - previousMinor).abs() / previousMinor) * 100;
    return PeriodComparisonDelta(
      currentMinor: currentMinor,
      previousMinor: previousMinor,
      previousLabel: previousLabel,
      percentChange: pct,
      hasPreviousData: true,
    );
  }

  /// Aggregates expense transactions by category (preserving category metadata when available),
  /// sorted descending by amount then transaction count. Zero-safe share percentage.
  static List<CategorySpendSummary> categoryBreakdown({
    required List<ExpenseTransaction> transactions,
    required List<ExpenseCategory> categories,
  }) {
    final Map<String, ExpenseCategory> categoryById = <String, ExpenseCategory>{
      for (final ExpenseCategory cat in categories) cat.id: cat,
    };

    final Map<String, int> totals = <String, int>{};
    final Map<String, int> counts = <String, int>{};
    final Map<String, String> names = <String, String>{};
    int grandTotal = 0;

    for (final ExpenseTransaction tx in transactions) {
      if (tx.type != TransactionType.expense) continue;
      final String id = tx.categoryId.trim().isEmpty ? 'other' : tx.categoryId;
      final String fallbackName = tx.categoryName.trim().isEmpty
          ? 'Other'
          : tx.categoryName.trim();
      totals.update(
        id,
        (int v) => v + tx.amountMinor,
        ifAbsent: () => tx.amountMinor,
      );
      counts.update(id, (int v) => v + 1, ifAbsent: () => 1);
      names.putIfAbsent(id, () => categoryById[id]?.name ?? fallbackName);
      grandTotal += tx.amountMinor;
    }

    final List<CategorySpendSummary> result =
        totals.entries
            .where((MapEntry<String, int> e) => e.value > 0)
            .map((MapEntry<String, int> e) {
              final int amount = e.value;
              final double share = grandTotal <= 0
                  ? 0.0
                  : (amount * 100.0) / grandTotal;
              return CategorySpendSummary(
                categoryId: e.key,
                categoryName: names[e.key] ?? 'Other',
                amountMinor: amount,
                transactionCount: counts[e.key] ?? 0,
                sharePercent: share,
              );
            })
            .toList(growable: false)
          ..sort((CategorySpendSummary a, CategorySpendSummary b) {
            final int byAmount = b.amountMinor.compareTo(a.amountMinor);
            if (byAmount != 0) return byAmount;
            final int byCount = b.transactionCount.compareTo(
              a.transactionCount,
            );
            if (byCount != 0) return byCount;
            return a.categoryName.compareTo(b.categoryName);
          });

    return result;
  }

  static CategorySpendSummary? highestExpenseCategory(
    List<CategorySpendSummary> breakdown,
  ) => breakdown.isEmpty ? null : breakdown.first;

  static CategorySpendSummary? mostFrequentCategory(
    List<CategorySpendSummary> breakdown,
  ) {
    if (breakdown.isEmpty) return null;
    CategorySpendSummary best = breakdown.first;
    for (final CategorySpendSummary candidate in breakdown.skip(1)) {
      if (candidate.transactionCount > best.transactionCount ||
          (candidate.transactionCount == best.transactionCount &&
              candidate.amountMinor > best.amountMinor)) {
        best = candidate;
      }
    }
    return best;
  }

  /// Calculates daily average spend for `(year, month)` vs the previous month (or year vs previous year).
  /// Never divides by zero even for empty data or boundary dates.
  static DailyAverageStats dailyAverage({
    required List<ExpenseTransaction> transactions,
    required AnalyticsPeriodMode mode,
    required int year,
    required int month,
    DateTime? now,
  }) {
    final DateTime reference = now ?? DateTime.now();

    int daysInMonth(int y, int m) => DateTime(y, m + 1, 0).day;
    int daysInYear(int y) =>
        DateTime(y, 12, 31).difference(DateTime(y, 1, 1)).inDays + 1;

    int sumExpenses(int y, int? m) => transactions
        .where((ExpenseTransaction tx) {
          if (tx.type != TransactionType.expense) return false;
          if (tx.occurredAt.year != y) return false;
          if (m != null && tx.occurredAt.month != m) return false;
          return true;
        })
        .fold<int>(0, (int s, ExpenseTransaction tx) => s + tx.amountMinor);

    if (mode == AnalyticsPeriodMode.year) {
      final int currentTotal = sumExpenses(year, null);
      final int previousTotal = sumExpenses(year - 1, null);
      final int currentDays = year == reference.year
          ? (reference.difference(DateTime(year, 1, 1)).inDays + 1).clamp(
              1,
              366,
            )
          : daysInYear(year).clamp(1, 366);
      final int previousDays = daysInYear(year - 1).clamp(1, 366);

      final int currentDaily = currentTotal <= 0
          ? 0
          : currentTotal ~/ currentDays;
      final int previousDaily = previousTotal <= 0
          ? 0
          : previousTotal ~/ previousDays;
      final double? pct = previousDaily <= 0
          ? null
          : ((currentDaily - previousDaily) / previousDaily) * 100.0;
      return DailyAverageStats(
        currentDailyMinor: currentDaily,
        previousDailyMinor: previousDaily,
        currentTotalMinor: currentTotal,
        previousTotalMinor: previousTotal,
        currentDays: currentDays,
        previousDays: previousDays,
        percentChange: pct,
        hasPreviousData: previousDaily > 0,
      );
    }

    final int prevYear = month == 1 ? year - 1 : year;
    final int prevMonth = month == 1 ? 12 : month - 1;
    final int currentTotal = sumExpenses(year, month);
    final int previousTotal = sumExpenses(prevYear, prevMonth);

    final int fullMonthDays = daysInMonth(year, month);
    final int currentDays = (year == reference.year && month == reference.month)
        ? reference.day.clamp(1, fullMonthDays)
        : fullMonthDays.clamp(1, 31);
    final int previousDays = daysInMonth(prevYear, prevMonth).clamp(1, 31);

    final int currentDaily = currentTotal <= 0
        ? 0
        : currentTotal ~/ currentDays;
    final int previousDaily = previousTotal <= 0
        ? 0
        : previousTotal ~/ previousDays;
    final double? pct = previousDaily <= 0
        ? null
        : ((currentDaily - previousDaily) / previousDaily) * 100.0;

    return DailyAverageStats(
      currentDailyMinor: currentDaily,
      previousDailyMinor: previousDaily,
      currentTotalMinor: currentTotal,
      previousTotalMinor: previousTotal,
      currentDays: currentDays,
      previousDays: previousDays,
      percentChange: pct,
      hasPreviousData: previousDaily > 0,
    );
  }

  /// Compares category spending between current period and immediately preceding period.
  static List<CategoryMonthlyComparisonItem> monthlyCategoryComparison({
    required List<ExpenseTransaction> transactions,
    required List<ExpenseCategory> categories,
    required AnalyticsPeriodMode mode,
    required int year,
    required int month,
  }) {
    final Map<String, ExpenseCategory> categoryById = <String, ExpenseCategory>{
      for (final ExpenseCategory cat in categories) cat.id: cat,
    };

    final int prevYear = mode == AnalyticsPeriodMode.month
        ? (month == 1 ? year - 1 : year)
        : year - 1;
    final int? prevMonth = mode == AnalyticsPeriodMode.month
        ? (month == 1 ? 12 : month - 1)
        : null;

    final Map<String, int> currentMap = <String, int>{};
    final Map<String, int> previousMap = <String, int>{};
    final Map<String, String> names = <String, String>{};

    for (final ExpenseTransaction tx in transactions) {
      if (tx.type != TransactionType.expense) continue;
      final String id = tx.categoryId.trim().isEmpty ? 'other' : tx.categoryId;
      final String fallbackName = tx.categoryName.trim().isEmpty
          ? 'Other'
          : tx.categoryName.trim();

      final bool isCurrent =
          tx.occurredAt.year == year &&
          (mode == AnalyticsPeriodMode.year || tx.occurredAt.month == month);
      final bool isPrevious =
          tx.occurredAt.year == prevYear &&
          (prevMonth == null || tx.occurredAt.month == prevMonth);

      if (isCurrent) {
        currentMap.update(
          id,
          (int v) => v + tx.amountMinor,
          ifAbsent: () => tx.amountMinor,
        );
        names.putIfAbsent(id, () => categoryById[id]?.name ?? fallbackName);
      } else if (isPrevious) {
        previousMap.update(
          id,
          (int v) => v + tx.amountMinor,
          ifAbsent: () => tx.amountMinor,
        );
        names.putIfAbsent(id, () => categoryById[id]?.name ?? fallbackName);
      }
    }

    final Set<String> allIds = <String>{
      ...currentMap.keys,
      ...previousMap.keys,
    };
    final List<CategoryMonthlyComparisonItem> items =
        allIds
            .map((String id) {
              final int current = currentMap[id] ?? 0;
              final int previous = previousMap[id] ?? 0;
              final int delta = current - previous;
              final double? pct = previous <= 0
                  ? null
                  : ((current - previous) / previous) * 100.0;
              return CategoryMonthlyComparisonItem(
                categoryId: id,
                categoryName: names[id] ?? 'Other',
                currentMinor: current,
                previousMinor: previous,
                deltaMinor: delta,
                percentChange: pct,
              );
            })
            .toList(growable: false)
          ..sort((
            CategoryMonthlyComparisonItem a,
            CategoryMonthlyComparisonItem b,
          ) {
            final int aMax = a.currentMinor > a.previousMinor
                ? a.currentMinor
                : a.previousMinor;
            final int bMax = b.currentMinor > b.previousMinor
                ? b.currentMinor
                : b.previousMinor;
            final int byPeak = bMax.compareTo(aMax);
            if (byPeak != 0) return byPeak;
            return a.categoryName.compareTo(b.categoryName);
          });

    return items;
  }

  /// Safe positive ceiling for fl_chart axes so all-zero series never yield interval 0.
  static double safeChartMaxY(Iterable<num> values, {double fallback = 100}) {
    num peak = 0;
    for (final num v in values) {
      if (v > peak) peak = v;
    }
    if (peak <= 0) return fallback;
    return peak.toDouble() * 1.18;
  }

  /// Short month labels: single letter (`J`, `F`, `M`, ...) when [shortLetters] is true (e.g. <= 320dp),
  /// or 3-letter (`Jan`, `Feb`, ...) otherwise.
  static String monthAxisLabel(int month, {bool shortLetters = false}) {
    const List<String> full = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final int idx = month.clamp(1, 12) - 1;
    final String label = full[idx];
    return shortLetters ? label.substring(0, 1) : label;
  }

  /// Computes separate, non-settlement Paid By and Paid For totals across
  /// deduplicated expense transactions in the chosen filter window.
  static PaidByForSummary paidByForSummary({
    required List<ExpenseTransaction> transactions,
    required PaidByForFilter filter,
    DateTime? now,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    final DateTime refNow = now ?? DateTime.now();
    final DateTime currentMonth = DateTime(refNow.year, refNow.month);
    final DateTime previousMonth = DateTime(refNow.year, refNow.month - 1);

    final List<ExpenseTransaction> deduped = deduplicateExpenseTransactions(
      transactions,
    );
    final Map<String, int> paidByTotals = <String, int>{};
    final Map<String, int> paidByCounts = <String, int>{};
    final Map<String, String> paidByCanonical = <String, String>{};

    final Map<String, int> paidForTotals = <String, int>{};
    final Map<String, int> paidForCounts = <String, int>{};
    final Map<String, String> paidForCanonical = <String, String>{};

    final List<ExpenseTransaction> matchingTransactions =
        <ExpenseTransaction>[];

    final DateTime? rangeStart = customStart != null
        ? DateTime(customStart.year, customStart.month, customStart.day)
        : null;
    final DateTime? rangeEnd = customEnd != null
        ? DateTime(customEnd.year, customEnd.month, customEnd.day)
        : null;

    for (final ExpenseTransaction tx in deduped) {
      if (tx.type != TransactionType.expense) continue;
      final DateTime local = tx.occurredAt.isUtc
          ? tx.occurredAt.toLocal()
          : tx.occurredAt;
      final DateTime day = DateTime(local.year, local.month, local.day);

      final bool inFilter = switch (filter) {
        PaidByForFilter.allTime => true,
        PaidByForFilter.currentMonth =>
          day.year == currentMonth.year && day.month == currentMonth.month,
        PaidByForFilter.previousMonth =>
          day.year == previousMonth.year && day.month == previousMonth.month,
        PaidByForFilter.customRange =>
          (rangeStart == null || !day.isBefore(rangeStart)) &&
              (rangeEnd == null || !day.isAfter(rangeEnd)),
      };
      if (!inFilter) continue;

      matchingTransactions.add(tx);

      final String rawBy = tx.paidBy.trim().isEmpty ? 'Me' : tx.paidBy.trim();
      final String byKey = rawBy.toLowerCase();
      paidByCanonical.putIfAbsent(byKey, () => rawBy);
      paidByTotals.update(
        byKey,
        (int v) => v + tx.amountMinor,
        ifAbsent: () => tx.amountMinor,
      );
      paidByCounts.update(byKey, (int v) => v + 1, ifAbsent: () => 1);

      final String rawFor = tx.paidFor.trim().isEmpty
          ? 'Me'
          : tx.paidFor.trim();
      final String forKey = rawFor.toLowerCase();
      paidForCanonical.putIfAbsent(forKey, () => rawFor);
      paidForTotals.update(
        forKey,
        (int v) => v + tx.amountMinor,
        ifAbsent: () => tx.amountMinor,
      );
      paidForCounts.update(forKey, (int v) => v + 1, ifAbsent: () => 1);
    }

    List<PersonSpendTotal> buildSorted(
      Map<String, int> totals,
      Map<String, int> counts,
      Map<String, String> names,
    ) {
      final List<PersonSpendTotal> list =
          totals.entries
              .map(
                (MapEntry<String, int> e) => PersonSpendTotal(
                  personName: names[e.key] ?? 'Me',
                  totalMinor: e.value,
                  transactionCount: counts[e.key] ?? 0,
                ),
              )
              .toList(growable: false)
            ..sort((PersonSpendTotal a, PersonSpendTotal b) {
              final int cmp = b.totalMinor.compareTo(a.totalMinor);
              if (cmp != 0) return cmp;
              return a.personName.toLowerCase().compareTo(
                b.personName.toLowerCase(),
              );
            });
      return list;
    }

    matchingTransactions.sort(
      (ExpenseTransaction a, ExpenseTransaction b) =>
          b.occurredAt.compareTo(a.occurredAt),
    );

    return PaidByForSummary(
      paidByTotals: buildSorted(paidByTotals, paidByCounts, paidByCanonical),
      paidForTotals: buildSorted(
        paidForTotals,
        paidForCounts,
        paidForCanonical,
      ),
      transactions: matchingTransactions,
    );
  }
}

enum PaidByForFilter { currentMonth, previousMonth, allTime, customRange }

class PersonSpendTotal {
  const PersonSpendTotal({
    required this.personName,
    required this.totalMinor,
    required this.transactionCount,
  });

  final String personName;
  final int totalMinor;
  final int transactionCount;
}

class PaidByForSummary {
  const PaidByForSummary({
    required this.paidByTotals,
    required this.paidForTotals,
    required this.transactions,
  });

  final List<PersonSpendTotal> paidByTotals;
  final List<PersonSpendTotal> paidForTotals;
  final List<ExpenseTransaction> transactions;
}
