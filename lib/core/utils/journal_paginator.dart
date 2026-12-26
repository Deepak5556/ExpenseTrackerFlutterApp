import 'package:intl/intl.dart';

import '../../models/expense_transaction.dart';

/// Calendar-safe date window representing one paginated Journal page.
class JournalDateWindow {
  const JournalDateWindow({
    required this.start,
    required this.end,
    required this.pageIndex,
    required this.totalPages,
    required this.pageSizeDays,
    required this.hasPrevious,
    required this.hasNext,
  });

  /// Inclusive local calendar start date (`00:00:00`).
  final DateTime start;

  /// Inclusive local calendar end date (`00:00:00`).
  final DateTime end;

  final int pageIndex;
  final int totalPages;
  final int pageSizeDays;
  final bool hasPrevious;
  final bool hasNext;

  bool contains(DateTime occurredAt) {
    final DateTime local = occurredAt.isUtc ? occurredAt.toLocal() : occurredAt;
    final DateTime day = DateTime(local.year, local.month, local.day);
    return !day.isBefore(start) && !day.isAfter(end);
  }

  String formattedRange({String locale = 'en_IN'}) {
    if (start.year == end.year && start.month == end.month) {
      if (start.day == end.day) {
        return DateFormat('d MMM yyyy', locale).format(start);
      }
      final String monthYear = DateFormat('MMM yyyy', locale).format(end);
      return '${start.day}–${end.day} $monthYear';
    }
    if (start.year == end.year) {
      final String left = DateFormat('d MMM', locale).format(start);
      final String right = DateFormat('d MMM yyyy', locale).format(end);
      return '$left – $right';
    }
    final String left = DateFormat('d MMM yyyy', locale).format(start);
    final String right = DateFormat('d MMM yyyy', locale).format(end);
    return '$left – $right';
  }
}

class JournalPageSlice {
  const JournalPageSlice({required this.window, required this.items});

  final JournalDateWindow window;
  final List<ExpenseTransaction> items;
}

/// Paginates journal entries into disjoint 5-to-10-day local calendar windows
/// without mutating, duplicating, or re-fetching underlying spreadsheet data.
abstract final class JournalPaginator {
  static const int minPageDays = 5;
  static const int defaultPageDays = 7;
  static const int maxPageDays = 10;
  static const List<int> allowedPageSizes = <int>[5, 7, 10];

  static DateTime dateOnly(DateTime dateTime) {
    final DateTime local = dateTime.isUtc ? dateTime.toLocal() : dateTime;
    return DateTime(local.year, local.month, local.day);
  }

  /// Uses pure calendar fields so DST transitions, leap years, and month/year
  /// boundaries never drift across days.
  static DateTime addCalendarDays(DateTime day, int deltaDays) =>
      DateTime(day.year, day.month, day.day + deltaDays);

  /// Exact difference in calendar days between [from] and [to], immune to DST.
  static int calendarDaysBetween(DateTime from, DateTime to) {
    final DateTime utcFrom = DateTime.utc(from.year, from.month, from.day);
    final DateTime utcTo = DateTime.utc(to.year, to.month, to.day);
    return utcTo.difference(utcFrom).inDays;
  }

  static JournalPageSlice paginate({
    required List<ExpenseTransaction> filteredTransactions,
    required DateTime? selectedMonth,
    required int pageIndex,
    int pageSizeDays = defaultPageDays,
    bool newestFirst = true,
    DateTime? customStartDate,
    DateTime? customEndDate,
    DateTime? today,
  }) {
    final int clampedSize = pageSizeDays.clamp(minPageDays, maxPageDays);
    final DateTime todayDay = dateOnly(today ?? DateTime.now());

    late final DateTime minBound;
    late final DateTime maxBound;

    if (customStartDate != null && customEndDate != null) {
      final DateTime s = dateOnly(customStartDate);
      final DateTime e = dateOnly(customEndDate);
      minBound = s.isAfter(e) ? e : s;
      maxBound = s.isAfter(e) ? s : e;
    } else if (customStartDate != null) {
      minBound = dateOnly(customStartDate);
      DateTime? latest;
      for (final ExpenseTransaction tx in filteredTransactions) {
        final DateTime d = dateOnly(tx.occurredAt);
        if (latest == null || d.isAfter(latest)) latest = d;
      }
      final DateTime fallbackMax = latest != null && latest.isAfter(todayDay)
          ? latest
          : todayDay;
      maxBound = fallbackMax.isBefore(minBound) ? minBound : fallbackMax;
    } else if (customEndDate != null) {
      maxBound = dateOnly(customEndDate);
      DateTime? earliest;
      for (final ExpenseTransaction tx in filteredTransactions) {
        final DateTime d = dateOnly(tx.occurredAt);
        if (earliest == null || d.isBefore(earliest)) earliest = d;
      }
      minBound = (earliest != null && !earliest.isAfter(maxBound))
          ? earliest
          : maxBound;
    } else if (selectedMonth != null) {
      final DateTime monthStart = DateTime(
        selectedMonth.year,
        selectedMonth.month,
        1,
      );
      final DateTime monthEnd = DateTime(
        selectedMonth.year,
        selectedMonth.month + 1,
        0,
      );
      minBound = monthStart;

      DateTime? latestTxInMonth;
      for (final ExpenseTransaction tx in filteredTransactions) {
        final DateTime d = dateOnly(tx.occurredAt);
        if (d.year == selectedMonth.year && d.month == selectedMonth.month) {
          if (latestTxInMonth == null || d.isAfter(latestTxInMonth)) {
            latestTxInMonth = d;
          }
        }
      }

      if (selectedMonth.year == todayDay.year &&
          selectedMonth.month == todayDay.month) {
        DateTime anchor = todayDay;
        if (latestTxInMonth != null && latestTxInMonth.isAfter(anchor)) {
          anchor = latestTxInMonth;
        }
        maxBound = anchor.isAfter(monthEnd) ? monthEnd : anchor;
      } else {
        maxBound = monthEnd;
      }
    } else {
      DateTime? earliest;
      DateTime? latest;
      for (final ExpenseTransaction tx in filteredTransactions) {
        final DateTime d = dateOnly(tx.occurredAt);
        if (earliest == null || d.isBefore(earliest)) earliest = d;
        if (latest == null || d.isAfter(latest)) latest = d;
      }
      maxBound = (latest != null && latest.isAfter(todayDay))
          ? latest
          : todayDay;
      minBound = (earliest != null && earliest.isBefore(maxBound))
          ? earliest
          : maxBound;
    }

    final int spanDays = calendarDaysBetween(minBound, maxBound) + 1;
    final int totalPages = spanDays <= 0
        ? 1
        : ((spanDays + clampedSize - 1) ~/ clampedSize);
    final int safePage = pageIndex.clamp(0, totalPages - 1);

    late final DateTime windowStart;
    late final DateTime windowEnd;

    if (newestFirst) {
      windowEnd = addCalendarDays(maxBound, -safePage * clampedSize);
      final DateTime rawStart = addCalendarDays(windowEnd, -(clampedSize - 1));
      windowStart = rawStart.isBefore(minBound) ? minBound : rawStart;
    } else {
      windowStart = addCalendarDays(minBound, safePage * clampedSize);
      final DateTime rawEnd = addCalendarDays(windowStart, clampedSize - 1);
      windowEnd = rawEnd.isAfter(maxBound) ? maxBound : rawEnd;
    }

    final JournalDateWindow window = JournalDateWindow(
      start: windowStart,
      end: windowEnd,
      pageIndex: safePage,
      totalPages: totalPages,
      pageSizeDays: clampedSize,
      hasPrevious: safePage > 0,
      hasNext: safePage + 1 < totalPages,
    );

    final List<ExpenseTransaction> pageItems = <ExpenseTransaction>[
      for (final ExpenseTransaction tx in filteredTransactions)
        if (window.contains(tx.occurredAt)) tx,
    ];

    return JournalPageSlice(window: window, items: pageItems);
  }
}
