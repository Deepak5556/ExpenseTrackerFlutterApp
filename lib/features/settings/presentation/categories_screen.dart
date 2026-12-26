import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/conflict_failure.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/category_organizer.dart';
import '../../../core/utils/category_visuals.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/widgets/app_pagination_bar.dart';
import '../../../core/widgets/common_ui.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../features/data/expense_data_provider.dart';
import '../../../features/settings/appearance_preferences_controller.dart';
import '../../../models/category_model.dart';
import '../../../models/expense_category.dart';
import '../../../models/expense_transaction.dart';
import '../../../repositories/category_repository.dart';

class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});
  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _type = 'expense';
  String _query = '';
  bool _showInactive = false;
  int _defaultPage = 0;
  int _customPage = 0;
  int _pageSize = 20;

  static final Set<String> _protectedDefaultIds = <String>{
    for (final ExpenseCategory c in defaultExpenseCategories)
      c.id.toLowerCase(),
    for (final CuratedCategorySuggestion s
        in CategoryOrganizer.primarySuggestions)
      s.id.toLowerCase(),
    'cat-salary',
    'cat-freelance',
    'cat-business',
    'cat-other-income',
    'cat-other',
  };

  bool _isDefaultCategory(ExpenseCategory cat) =>
      _protectedDefaultIds.contains(cat.id.trim().toLowerCase());

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final String normalizedQuery = _query.trim().toLowerCase();
    final Set<String> seenCatIds = <String>{};
    final List<ExpenseCategory> categories = <ExpenseCategory>[
      for (final ExpenseCategory item in data.categories)
        if (item.type == _type &&
            (_showInactive || item.isActive) &&
            seenCatIds.add(item.id) &&
            (normalizedQuery.isEmpty ||
                item.name.toLowerCase().contains(normalizedQuery)))
          item,
    ];
    final List<ExpenseCategory> defaultCategories = categories
        .where(_isDefaultCategory)
        .toList(growable: false);
    final List<ExpenseCategory> customCategories = categories
        .where((ExpenseCategory c) => !_isDefaultCategory(c))
        .toList(growable: false);
    final PaginatedSlice<ExpenseCategory> defaultSlice = ListPaginator.paginate(
      defaultCategories,
      pageIndex: _defaultPage,
      pageSize: _pageSize,
    );
    final PaginatedSlice<ExpenseCategory> customSlice = ListPaginator.paginate(
      customCategories,
      pageIndex: _customPage,
      pageSize: _pageSize,
    );
    final Map<String, int> usageByCategoryId = <String, int>{};
    for (final ExpenseTransaction item in data.transactions) {
      usageByCategoryId.update(
        item.categoryId,
        (int count) => count + 1,
        ifAbsent: () => 1,
      );
    }

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(
        title: const Text('Categories'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Add category',
            onPressed: data.isConnected ? () => _openCategorySheet() : null,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: ResponsiveListView(
        children: <Widget>[
          if (!data.isConnected)
            SurfaceCard(
              child: EmptyState(
                icon: Icons.category_outlined,
                title: 'Connect your spreadsheet',
                message: 'Your expense and income categories are stored in the Categories tab of your workbook.',
                actionLabel: 'Connect spreadsheet',
                onAction: () => context.push('/connect-spreadsheet'),
              ),
            )
          else ...<Widget>[
            CommonSearchField(
              key: const Key('categories-search-field'),
              controller: _searchController,
              hintText: 'Search categories',
              onChanged: (String value) => setState(() {
                _query = value;
                _defaultPage = 0;
                _customPage = 0;
              }),
            ),
            const SizedBox(height: AppSpacing.x3),
            SegmentedButton<String>(
              segments: const <ButtonSegment<String>>[
                ButtonSegment<String>(
                  value: 'expense',
                  label: Text('Expenses'),
                ),
                ButtonSegment<String>(value: 'income', label: Text('Income')),
              ],
              selected: <String>{_type},
              onSelectionChanged: (Set<String> value) => setState(() {
                _type = value.single;
                _defaultPage = 0;
                _customPage = 0;
              }),
            ),
            const SizedBox(height: AppSpacing.x4),
            if (categories.isEmpty)
              SurfaceCard(
                child: EmptyState(
                  icon: Icons.category_outlined,
                  title: normalizedQuery.isNotEmpty
                      ? 'No matching categories'
                      : 'No categories here yet',
                  message: normalizedQuery.isNotEmpty
                      ? 'No $_type categories matched "$_query".'
                      : 'Add a category to classify your ${_type}s.',
                  actionLabel: 'Add category',
                  onAction: () => _openCategorySheet(),
                ),
              )
            else ...<Widget>[
              if (defaultCategories.isNotEmpty) ...<Widget>[
                CommonSectionHeader(
                  title: 'Default categories (${defaultCategories.length})',
                  padding: const EdgeInsets.only(bottom: AppSpacing.x2),
                ),
                _buildCategorySectionCard(
                  categories: defaultSlice.items,
                  usageByCategoryId: usageByCategoryId,
                  currency: data.currency,
                  allowDelete: false,
                ),
                if (defaultCategories.length > 10) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  AppPaginationBar(
                    key: const Key('categories-default-pagination-bar'),
                    currentPage: defaultSlice.pageIndex,
                    totalPages: defaultSlice.totalPages,
                    totalItems: defaultSlice.totalItems,
                    pageSize: defaultSlice.pageSize,
                    startOrdinal: defaultSlice.startOrdinal,
                    endOrdinal: defaultSlice.endOrdinal,
                    onPageSelected: (int page) =>
                        setState(() => _defaultPage = page),
                    onPageSizeChanged: (int size) => setState(() {
                      _pageSize = size;
                      _defaultPage = 0;
                      _customPage = 0;
                    }),
                  ),
                ],
                const SizedBox(height: AppSpacing.x4),
              ],
              CommonSectionHeader(
                title: 'Custom categories (${customCategories.length})',
                padding: const EdgeInsets.only(bottom: AppSpacing.x2),
              ),
              if (customCategories.isEmpty)
                SurfaceCard(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.x2,
                    ),
                    child: Text(
                      normalizedQuery.isNotEmpty
                          ? 'No custom $_type categories match your search.'
                          : 'No custom $_type categories yet. Tap Add category below to create one.',
                      style: TextStyle(color: context.appColors.textSecondary),
                    ),
                  ),
                )
              else ...<Widget>[
                _buildCategorySectionCard(
                  categories: customSlice.items,
                  usageByCategoryId: usageByCategoryId,
                  currency: data.currency,
                  allowDelete: true,
                ),
                if (customCategories.length > 10) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  AppPaginationBar(
                    key: const Key('categories-custom-pagination-bar'),
                    currentPage: customSlice.pageIndex,
                    totalPages: customSlice.totalPages,
                    totalItems: customSlice.totalItems,
                    pageSize: customSlice.pageSize,
                    startOrdinal: customSlice.startOrdinal,
                    endOrdinal: customSlice.endOrdinal,
                    onPageSelected: (int page) =>
                        setState(() => _customPage = page),
                    onPageSizeChanged: (int size) => setState(() {
                      _pageSize = size;
                      _defaultPage = 0;
                      _customPage = 0;
                    }),
                  ),
                ],
              ],
            ],
            const SizedBox(height: AppSpacing.x2),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _showInactive,
              title: const Text('Show archived categories'),
              onChanged: (bool? value) => setState(() {
                _showInactive = value ?? false;
                _defaultPage = 0;
                _customPage = 0;
              }),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.x2),
              child: Text(
                'Default categories are protected from deletion; custom categories can be edited, archived, or safely reassigned.',
                style: TextStyle(
                  color: context.appColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: () => _openCategorySheet(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add category'),
              ),
            ),
          ],
          if (data.error != null) ...<Widget>[
            const SizedBox(height: AppSpacing.x2),
            Text(
              data.error!,
              style: TextStyle(color: context.appColors.brandStart),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategorySectionCard({
    required List<ExpenseCategory> categories,
    required Map<String, int> usageByCategoryId,
    required String currency,
    required bool allowDelete,
  }) {
    return SurfaceCard(
      child: Column(
        children: <Widget>[
          for (int index = 0; index < categories.length; index++) ...<Widget>[
            if (index > 0) const Divider(height: 1),
            Builder(
              builder: (BuildContext context) {
                final ExpenseCategory cat = categories[index];
                final int usage = usageByCategoryId[cat.id] ?? 0;
                return Dismissible(
                  key: ValueKey<String>('cat-dismiss-${cat.id}'),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.x4,
                    ),
                    decoration: BoxDecoration(
                      color: context.appColors.orangePillSurface,
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.delete_outline_rounded,
                          color: context.appColors.brandStart,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Delete',
                          style: TextStyle(
                            color: context.appColors.brandStart,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  confirmDismiss: (_) =>
                      _handleDeleteRequest(category: cat, usage: usage),
                  child: _CategoryTile(
                    category: cat,
                    usage: usage,
                    currency: currency,
                    isDefault: !allowDelete,
                    onEdit: () => _openCategorySheet(cat),
                    onArchive: () => _archiveCategory(cat),
                    onDelete: allowDelete
                        ? () =>
                              _handleDeleteRequest(category: cat, usage: usage)
                        : null,
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openCategorySheet([ExpenseCategory? category]) async {
    final List<CategoryModel> existingModels = ref
        .read(expenseDataProvider)
        .categories
        .map(
          (ExpenseCategory c) => CategoryModel(
            id: c.id,
            name: c.name,
            type: c.type,
            isActive: c.isActive,
            monthlyBudgetMinor: c.monthlyBudgetMinor,
          ),
        )
        .toList(growable: false);

    final _CategoryEditorResult? result =
        await showModalBottomSheet<_CategoryEditorResult>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          backgroundColor: context.appColors.card,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppRadius.sheet),
            ),
          ),
          builder: (BuildContext sheetContext) => _CategoryEditorSheet(
            category: category,
            initialType: category?.type ?? _type,
            existingModels: existingModels,
          ),
        );
    if (result == null || !mounted) return;
    try {
      if (category == null) {
        await ref
            .read(expenseDataProvider.notifier)
            .addCategory(result.category);
      } else {
        await ref
            .read(expenseDataProvider.notifier)
            .updateCategory(result.category);
      }
      if (result.iconKey != null || result.colorIndex != null) {
        await ref
            .read(expenseDataProvider.notifier)
            .setCategoryVisual(
              categoryId: result.category.id,
              iconKey: result.iconKey,
              colorIndex: result.colorIndex,
            );
      }
    } catch (error) {
      if (mounted) {
        AppFeedback.showError(
          context,
          error.toString().replaceFirst('Bad state: ', ''),
        );
      }
    }
  }

  Future<bool> _handleDeleteRequest({
    required ExpenseCategory category,
    required int usage,
  }) async {
    if (_isDefaultCategory(category)) {
      final bool archiveInstead = await AppFeedback.showConfirmationDialog(
        context,
        title: 'Default category protected',
        message:
            '“${category.name}” is a default category and cannot be permanently deleted. Would you like to archive it instead so existing transactions stay intact?',
        confirmLabel: category.isActive ? 'Archive' : 'OK',
      );
      if (archiveInstead && category.isActive && mounted) {
        await _archiveCategory(category);
      }
      return false;
    }
    if (usage == 0) {
      final bool confirmed = await AppFeedback.showConfirmationDialog(
        context,
        title: 'Delete “${category.name}”?',
        message: 'Are you sure you want to delete this category?',
        confirmLabel: 'Delete',
        cancelLabel: 'Cancel',
        isDestructive: true,
      );
      if (!confirmed || !mounted) return false;
      try {
        await ref
            .read(expenseDataProvider.notifier)
            .deleteCategory(category.id);
        if (mounted) {
          final AppearancePreferencesState prefs = ref.read(
            appearancePreferencesProvider,
          );
          AppFeedback.showDeleteSuccess(
            context,
            'Category deleted',
            soundEnabled: prefs.deleteSoundEnabled,
            vibrationEnabled: prefs.deleteVibrationEnabled,
          );
        }
        return true;
      } catch (error) {
        if (mounted) {
          AppFeedback.showError(
            context,
            error.toString().replaceFirst('Bad state: ', ''),
          );
        }
        return false;
      }
    }

    // Usage > 0: block unsafe deletion and present explicit migration or archive options.
    final String? choice = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        title: const Text(
          'Category Is In Use',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'This category is linked to existing expenses. What would you like to do?',
            ),
            const SizedBox(height: AppSpacing.x2),
            Text(
              '$usage transaction${usage == 1 ? '' : 's'} currently use “${category.name}”.',
              style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(
          AppSpacing.x4,
          0,
          AppSpacing.x4,
          AppSpacing.x4,
        ),
        actions: <Widget>[
          SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                FilledButton(
                  key: const Key('cat-inuse-move-btn'),
                  onPressed: () => Navigator.of(dialogContext).pop('move'),
                  child: const Text(
                    'Move Existing Transactions to Another Category',
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                OutlinedButton(
                  key: const Key('cat-inuse-archive-btn'),
                  onPressed: () => Navigator.of(dialogContext).pop('archive'),
                  child: const Text(
                    'Keep Existing Transactions and Archive This Category',
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: AppSpacing.x1),
                TextButton(
                  key: const Key('cat-inuse-cancel-btn'),
                  onPressed: () => Navigator.of(dialogContext).pop('cancel'),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == 'cancel') return false;
    if (choice == 'archive') {
      if (category.isActive) {
        await _archiveCategory(category);
      }
      return false;
    }

    return _showReassignSheet(category: category, usage: usage);
  }

  Future<bool> _showReassignSheet({
    required ExpenseCategory category,
    required int usage,
  }) async {
    final List<ExpenseCategory> candidates = ref
        .read(expenseDataProvider)
        .categories
        .where(
          (ExpenseCategory c) =>
              c.id != category.id && c.type == category.type && c.isActive,
        )
        .toList(growable: false);

    if (candidates.isEmpty) {
      await AppFeedback.showConfirmationDialog(
        context,
        title: 'Cannot delete “${category.name}”',
        message:
            'This category still has $usage transactions. Create another active ${category.type} category first so you can reassign them.',
        confirmLabel: 'OK',
      );
      return false;
    }

    String selectedTargetId = candidates.first.id;
    String searchQuery = '';
    bool running = false;
    int processed = 0;
    String? conflictOrError;
    bool completedDelete = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.appColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setSheetState) {
            final ExpenseCategory target = candidates.firstWhere(
              (ExpenseCategory c) => c.id == selectedTargetId,
            );
            final String normalized = searchQuery.trim().toLowerCase();
            final List<ExpenseCategory> filteredCandidates = normalized.isEmpty
                ? candidates
                : candidates
                      .where(
                        (ExpenseCategory c) =>
                            c.name.toLowerCase().contains(normalized),
                      )
                      .toList(growable: false);

            Future<void> runReassign({required bool deleteOld}) async {
              final bool
              confirmedMove = await AppFeedback.showConfirmationDialog(
                context,
                title: 'Confirm transaction move',
                message:
                    'You are about to move $usage transaction${usage == 1 ? '' : 's'} from ${category.name} to ${target.name}.',
                confirmLabel: 'Confirm',
                cancelLabel: 'Cancel',
                isDestructive: deleteOld,
              );
              if (!confirmedMove || !sheetContext.mounted) return;
              setSheetState(() {
                running = true;
                processed = 0;
                conflictOrError = null;
              });
              try {
                await ref
                    .read(expenseDataProvider.notifier)
                    .reassignAndResolveCategory(
                      fromCategoryId: category.id,
                      targetCategory: target,
                      deleteOldCategory: deleteOld,
                      onProgress: (int done, int total) {
                        if (sheetContext.mounted) {
                          setSheetState(() => processed = done);
                        }
                      },
                    );
                completedDelete = deleteOld;
                if (sheetContext.mounted) {
                  Navigator.of(sheetContext).pop();
                  AppFeedback.showSuccess(
                    context,
                    deleteOld
                        ? 'Moved $usage transactions to ${target.name} and deleted ${category.name}'
                        : 'Moved $usage transactions to ${target.name} and archived ${category.name}',
                  );
                }
              } on ConflictFailure {
                setSheetState(() {
                  running = false;
                  conflictOrError = 'A transaction was modified externally in Google Sheets. Refresh data and retry.';
                });
              } catch (error) {
                setSheetState(() {
                  running = false;
                  conflictOrError = error
                      .toString()
                      .replaceFirst('Bad state: ', '')
                      .replaceFirst('Exception: ', '');
                });
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.x4,
                AppSpacing.x1,
                AppSpacing.x4,
                MediaQuery.viewInsetsOf(context).bottom + AppSpacing.x5,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Reassign $usage transaction${usage == 1 ? '' : 's'} to…',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Select a target category for the $usage transaction${usage == 1 ? '' : 's'} in “${category.name}”. Amounts, dates, notes, Paid By, and Paid For are preserved.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  TextField(
                    key: const Key('reassign-search-field'),
                    enabled: !running,
                    decoration: const InputDecoration(
                      labelText: 'Search target category',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                    onChanged: (String value) =>
                        setSheetState(() => searchQuery = value),
                  ),
                  const SizedBox(height: AppSpacing.x2),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: filteredCandidates.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: AppSpacing.x3,
                            ),
                            child: Text(
                              'No matching active categories found.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppColors.textSecondary),
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: filteredCandidates.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (_, int idx) {
                              final ExpenseCategory candidate =
                                  filteredCandidates[idx];
                              final bool selected =
                                  candidate.id == selectedTargetId;
                              final CategoryVisual visual =
                                  CategoryVisuals.forCategory(
                                    name: candidate.name,
                                    type: candidate.type,
                                    id: candidate.id,
                                  );
                              return ListTile(
                                dense: true,
                                selected: selected,
                                selectedTileColor: AppColors.orangePillSurface,
                                leading: Icon(
                                  visual.icon,
                                  color: visual.foreground,
                                ),
                                title: Text(
                                  TextCapitalizer.label(candidate.name),
                                  style: TextStyle(
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                                trailing: selected
                                    ? Icon(
                                        Icons.check_circle_rounded,
                                        color: context.appColors.brandStart,
                                      )
                                    : null,
                                onTap: running
                                    ? null
                                    : () => setSheetState(
                                        () => selectedTargetId = candidate.id,
                                      ),
                              );
                            },
                          ),
                  ),
                  if (running) ...<Widget>[
                    const SizedBox(height: AppSpacing.x3),
                    LinearProgressIndicator(
                      value: usage > 0 && processed > 0
                          ? (processed / usage).clamp(0.0, 1.0)
                          : null,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Updating $usage transactions via Google Sheets batchUpdate…',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: context.appColors.textSecondary),
                    ),
                  ],
                  if (conflictOrError != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.x3),
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.x3),
                      decoration: BoxDecoration(
                        color: context.appColors.orangePillSurface,
                        borderRadius: BorderRadius.circular(AppRadius.tile),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              conflictOrError!,
                              style: TextStyle(
                                color: context.appColors.brandStart,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => ref
                                .read(expenseDataProvider.notifier)
                                .refresh(force: true),
                            child: const Text('Refresh'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.x4),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton(
                          key: const Key('reassign-archive-btn'),
                          onPressed: running
                              ? null
                              : () => runReassign(deleteOld: false),
                          child: const Text(
                            'Move & Archive',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.x2),
                      Expanded(
                        child: FilledButton(
                          key: const Key('reassign-delete-btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: context.appColors.brandStart,
                          ),
                          onPressed: running
                              ? null
                              : () => runReassign(deleteOld: true),
                          child: const Text(
                            'Move & Delete',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    return completedDelete;
  }

  Future<void> _archiveCategory(ExpenseCategory category) async {
    try {
      await ref
          .read(expenseDataProvider.notifier)
          .updateCategory(
            ExpenseCategory(
              id: category.id,
              name: category.name,
              type: category.type,
              isActive: !category.isActive,
              monthlyBudgetMinor: category.monthlyBudgetMinor,
            ),
          );
      if (mounted) {
        AppFeedback.showSuccess(
          context,
          category.isActive
              ? 'Archived “${category.name}” cleanly'
              : 'Restored “${category.name}”',
        );
      }
    } catch (error) {
      if (mounted) {
        AppFeedback.showError(
          context,
          error.toString().replaceFirst('Bad state: ', ''),
        );
      }
    }
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.usage,
    required this.currency,
    required this.isDefault,
    required this.onEdit,
    required this.onArchive,
    this.onDelete,
  });

  final ExpenseCategory category;
  final int usage;
  final String currency;
  final bool isDefault;
  final VoidCallback onEdit;
  final VoidCallback onArchive;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final CategoryVisual visual = CategoryVisuals.forCategory(
      name: category.name,
      type: category.type,
      id: category.id,
    );
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: visual.background,
          borderRadius: BorderRadius.circular(AppRadius.tile - 4),
        ),
        alignment: Alignment.center,
        child: Icon(visual.icon, color: visual.foreground, size: 20),
      ),
      title: Row(
        children: <Widget>[
          Flexible(
            child: Text(
              TextCapitalizer.label(category.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (isDefault) ...<Widget>[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: context.appColors.mutedSurface,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: context.appColors.border),
              ),
              child: Text(
                'Default',
                style: TextStyle(fontSize: 10, color: context.appColors.labels),
              ),
            ),
          ],
          if (!category.isActive) ...<Widget>[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: context.appColors.mutedSurface,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: context.appColors.border),
              ),
              child: Text(
                'Archived',
                style: TextStyle(
                  fontSize: 10,
                  color: context.appColors.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(
        '$usage transaction${usage == 1 ? '' : 's'}${category.monthlyBudgetMinor > 0 ? ' · ${formatMoney(category.monthlyBudgetMinor, currency: currency)} budget' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Wrap(
        spacing: 0,
        children: <Widget>[
          IconButton(
            tooltip: 'Edit category',
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: category.isActive
                ? 'Archive category'
                : 'Restore category',
            onPressed: onArchive,
            icon: Icon(
              category.isActive
                  ? Icons.archive_outlined
                  : Icons.unarchive_outlined,
            ),
          ),
          if (onDelete != null)
            IconButton(
              tooltip: 'Delete category',
              onPressed: onDelete,
              icon: Icon(
                Icons.delete_outline_rounded,
                color: context.appColors.brandStart,
              ),
            ),
        ],
      ),
    );
  }
}

class _CategoryEditorResult {
  const _CategoryEditorResult({
    required this.category,
    this.iconKey,
    this.colorIndex,
  });

  final ExpenseCategory category;
  final String? iconKey;
  final int? colorIndex;
}

class _CategoryEditorSheet extends StatefulWidget {
  const _CategoryEditorSheet({
    required this.category,
    required this.initialType,
    required this.existingModels,
  });

  final ExpenseCategory? category;
  final String initialType;
  final List<CategoryModel> existingModels;

  @override
  State<_CategoryEditorSheet> createState() => _CategoryEditorSheetState();
}

class _CategoryEditorSheetState extends State<_CategoryEditorSheet> {
  late final TextEditingController _nameController;
  late String _type;
  late bool _isActive;
  String? _selectedIconKey;
  int? _selectedColorIndex;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.category?.name ?? '');
    _type = widget.initialType;
    _isActive = widget.category?.isActive ?? true;
    _selectedIconKey = widget.category != null
        ? CategoryVisuals.customIconKeyFor(widget.category!.id)
        : CategoryVisuals.selectableIcons.keys.first;
    _selectedColorIndex = widget.category != null
        ? CategoryVisuals.customColorIndexFor(widget.category!.id)
        : 0;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _save() {
    final String? validation = validateCategoryName(
      name: _nameController.text,
      type: _type,
      existing: widget.existingModels,
      excludeCategoryId: widget.category?.id,
    );
    if (validation != null) {
      setState(() => _errorText = validation);
      return;
    }
    Navigator.pop(
      context,
      _CategoryEditorResult(
        category: ExpenseCategory(
          id: widget.category?.id ?? const Uuid().v4(),
          name: _nameController.text.trim(),
          type: _type,
          isActive: _isActive,
          monthlyBudgetMinor: widget.category?.monthlyBudgetMinor ?? 0,
        ),
        iconKey: _selectedIconKey,
        colorIndex: _selectedColorIndex,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets viewInsets = MediaQuery.viewInsetsOf(context);
    final Color accentColor = _type == 'income'
        ? AppColors.income
        : AppColors.brandStart;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.x4,
        AppSpacing.x1,
        AppSpacing.x4,
        viewInsets.bottom + AppSpacing.x5,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              widget.category == null ? 'New category' : 'Edit category',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.x3),
            TextField(
              key: const Key('category-sheet-name-field'),
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Category name',
                errorText: _errorText,
              ),
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
            ),
            const SizedBox(height: AppSpacing.x3),
            SegmentedButton<String>(
              segments: const <ButtonSegment<String>>[
                ButtonSegment<String>(value: 'expense', label: Text('Expense')),
                ButtonSegment<String>(value: 'income', label: Text('Income')),
              ],
              selected: <String>{_type},
              onSelectionChanged: (Set<String> value) => setState(() {
                _type = value.single;
                _errorText = null;
              }),
            ),
            const SizedBox(height: AppSpacing.x3),
            const CommonSectionHeader(title: 'Color'),
            const SizedBox(height: AppSpacing.x2),
            Wrap(
              spacing: AppSpacing.x2,
              runSpacing: AppSpacing.x2,
              children: <Widget>[
                for (int i = 0; i < CategoryVisuals.paletteOptions.length; i++)
                  InkWell(
                    key: Key('cat-editor-color-$i'),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    onTap: () => setState(() => _selectedColorIndex = i),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: CategoryVisuals.paletteOptions[i].$1,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _selectedColorIndex == i
                              ? CategoryVisuals.paletteOptions[i].$2
                              : context.appColors.border,
                          width: _selectedColorIndex == i ? 2.2 : 1,
                        ),
                      ),
                      child: _selectedColorIndex == i
                          ? Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: CategoryVisuals.paletteOptions[i].$2,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.x3),
            Text(
              'ICON',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: context.appColors.labels,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: AppSpacing.x2),
            SizedBox(
              height: 112,
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: AppSpacing.x2,
                  runSpacing: AppSpacing.x2,
                  children: <Widget>[
                    for (final MapEntry<String, IconData> entry
                        in CategoryVisuals.selectableIcons.entries)
                      InkWell(
                        key: Key('cat-editor-icon-${entry.key}'),
                        borderRadius: BorderRadius.circular(AppRadius.tile),
                        onTap: () => setState(() {
                          _selectedIconKey = entry.key;
                        }),
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: _selectedIconKey == entry.key
                                ? accentColor.withValues(alpha: 0.14)
                                : context.appColors.mutedSurface,
                            borderRadius: BorderRadius.circular(AppRadius.tile),
                            border: Border.all(
                              color: _selectedIconKey == entry.key
                                  ? accentColor
                                  : context.appColors.border,
                              width: _selectedIconKey == entry.key ? 1.8 : 1,
                            ),
                          ),
                          child: Icon(
                            entry.value,
                            size: 22,
                            color: _selectedIconKey == entry.key
                                ? accentColor
                                : context.appColors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (widget.category != null) ...<Widget>[
              const SizedBox(height: AppSpacing.x2),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active category'),
                subtitle: const Text(
                  'Archived categories remain linked to past records.',
                ),
                value: _isActive,
                onChanged: (bool val) => setState(() => _isActive = val),
              ),
            ],
            const SizedBox(height: AppSpacing.x4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: AppSpacing.x2),
                FilledButton(
                  key: const Key('category-sheet-save-btn'),
                  onPressed: _save,
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
