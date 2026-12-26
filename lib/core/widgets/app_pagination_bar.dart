import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';

/// Immutable slice computed from a sorted/filtered dataset without modifying
/// or deleting underlying records.
class PaginatedSlice<T> {
  const PaginatedSlice({
    required this.items,
    required this.pageIndex,
    required this.pageSize,
    required this.totalItems,
    required this.totalPages,
    required this.startOrdinal,
    required this.endOrdinal,
  });

  final List<T> items;
  final int pageIndex;
  final int pageSize;
  final int totalItems;
  final int totalPages;
  final int startOrdinal;
  final int endOrdinal;

  bool get hasPrevious => pageIndex > 0;
  bool get hasNext => pageIndex + 1 < totalPages;
  bool get isEmpty => totalItems == 0;
}

/// Centralized deterministic pagination logic used across all list screens.
abstract final class ListPaginator {
  static const List<int> defaultPageSizeOptions = <int>[10, 20, 50];

  static PaginatedSlice<T> paginate<T>(
    List<T> source, {
    required int pageIndex,
    int pageSize = 20,
  }) {
    final int safePageSize = pageSize < 1 ? 10 : pageSize;
    final int totalItems = source.length;
    if (totalItems == 0) {
      return PaginatedSlice<T>(
        items: const <Never>[],
        pageIndex: 0,
        pageSize: safePageSize,
        totalItems: 0,
        totalPages: 1,
        startOrdinal: 0,
        endOrdinal: 0,
      );
    }

    final int totalPages = math.max(1, (totalItems / safePageSize).ceil());
    final int clampedPage = pageIndex.clamp(0, totalPages - 1);
    final int start = clampedPage * safePageSize;
    final int end = math.min(totalItems, start + safePageSize);
    return PaginatedSlice<T>(
      items: source.sublist(start, end),
      pageIndex: clampedPage,
      pageSize: safePageSize,
      totalItems: totalItems,
      totalPages: totalPages,
      startOrdinal: start + 1,
      endOrdinal: end,
    );
  }

  /// Builds visible page indexes (0-based) with `-1` sentinels for ellipsis
  /// when [totalPages] exceeds 5 so large histories stay compact on phones.
  static List<int> visiblePageTokens({
    required int currentPage,
    required int totalPages,
  }) {
    if (totalPages <= 1) return const <int>[0];
    if (totalPages <= 5) {
      return List<int>.generate(totalPages, (int i) => i);
    }

    final Set<int> picked = <int>{
      0,
      totalPages - 1,
      currentPage,
      if (currentPage - 1 > 0) currentPage - 1,
      if (currentPage + 1 < totalPages - 1) currentPage + 1,
    };
    final List<int> sorted = picked.toList()..sort();
    final List<int> tokens = <int>[];
    for (int i = 0; i < sorted.length; i++) {
      if (i > 0 && sorted[i] - sorted[i - 1] > 1) {
        tokens.add(-1);
      }
      tokens.add(sorted[i]);
    }
    return tokens;
  }
}

/// Standardized pagination bar shared across Kanakupillai list screens:
/// `< Previous   1 2 3 4   Next >` plus optional `10 / 20 / 50` page size.
class AppPaginationBar extends StatelessWidget {
  const AppPaginationBar({
    required this.currentPage,
    required this.totalPages,
    required this.totalItems,
    required this.pageSize,
    required this.onPageSelected,
    this.startOrdinal,
    this.endOrdinal,
    this.onPageSizeChanged,
    this.pageSizeOptions = ListPaginator.defaultPageSizeOptions,
    this.compactSummary = false,
    this.previousKey,
    this.nextKey,
    super.key,
  });

  final int currentPage;
  final int totalPages;
  final int totalItems;
  final int pageSize;
  final ValueChanged<int> onPageSelected;
  final int? startOrdinal;
  final int? endOrdinal;
  final ValueChanged<int>? onPageSizeChanged;
  final List<int> pageSizeOptions;
  final bool compactSummary;
  final Key? previousKey;
  final Key? nextKey;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final int safeTotalPages = math.max(1, totalPages);
    final int safePage = currentPage.clamp(0, safeTotalPages - 1);
    final bool canGoPrevious = safePage > 0;
    final bool canGoNext = safePage + 1 < safeTotalPages;
    final List<int> tokens = ListPaginator.visiblePageTokens(
      currentPage: safePage,
      totalPages: safeTotalPages,
    );

    final String summaryText =
        startOrdinal != null && endOrdinal != null && totalItems > 0
        ? 'Showing $startOrdinal–$endOrdinal of $totalItems · Page ${safePage + 1} of $safeTotalPages'
        : 'Page ${safePage + 1} of $safeTotalPages ($totalItems items)';

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.x3,
        vertical: AppSpacing.x2,
      ),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (!compactSummary || onPageSizeChanged != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.x2),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      summaryText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (onPageSizeChanged != null) ...<Widget>[
                    const SizedBox(width: AppSpacing.x2),
                    DropdownButton<int>(
                      value: pageSizeOptions.contains(pageSize)
                          ? pageSize
                          : pageSizeOptions.first,
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      borderRadius: BorderRadius.circular(10),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                      items: <DropdownMenuItem<int>>[
                        for (final int size in pageSizeOptions)
                          DropdownMenuItem<int>(
                            value: size,
                            child: Text('$size / page'),
                          ),
                      ],
                      onChanged: (int? value) {
                        if (value != null && value != pageSize) {
                          onPageSizeChanged!(value);
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
          Row(
            children: <Widget>[
              OutlinedButton.icon(
                key: previousKey,
                onPressed: canGoPrevious
                    ? () => onPageSelected(safePage - 1)
                    : null,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.x2,
                    vertical: AppSpacing.x1,
                  ),
                ),
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('Previous'),
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      for (final int token in tokens)
                        if (token == -1)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              '…',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: _PageNumberChip(
                              pageNumber: token + 1,
                              selected: token == safePage,
                              onTap: token == safePage
                                  ? null
                                  : () => onPageSelected(token),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
              OutlinedButton(
                key: nextKey,
                onPressed: canGoNext
                    ? () => onPageSelected(safePage + 1)
                    : null,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.x2,
                    vertical: AppSpacing.x1,
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text('Next'),
                    SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 18),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PageNumberChip extends StatelessWidget {
  const _PageNumberChip({
    required this.pageNumber,
    required this.selected,
    required this.onTap,
  });

  final int pageNumber;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    return Material(
      color: selected ? colors.brandStart : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: selected
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.border),
                ),
          child: Text(
            '$pageNumber',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
