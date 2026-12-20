import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/conflict_failure.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/category_visuals.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../features/data/expense_data_provider.dart';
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
  String _type = 'expense';
  bool _showInactive = false;

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final Set<String> seenCatIds = <String>{};
    final List<ExpenseCategory> categories = <ExpenseCategory>[
      for (final ExpenseCategory item in data.categories)
        if (item.type == _type &&
            (_showInactive || item.isActive) &&
            seenCatIds.add(item.id))
          item,
    ];
    final Map<String, int> usageByCategoryId = <String, int>{};
    for (final ExpenseTransaction item in data.transactions) {
      usageByCategoryId.update(
        item.categoryId,
        (int count) => count + 1,
        ifAbsent: () => 1,
      );
    }

    return Scaffold(
      backgroundColor: AppColors.pageBackground,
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
                message:
                    'Your expense and income categories are stored in the Categories tab of your workbook.',
                actionLabel: 'Connect spreadsheet',
                onAction: () => context.push('/connect-spreadsheet'),
              ),
            )
          else ...<Widget>[
            SegmentedButton<String>(
              segments: const <ButtonSegment<String>>[
                ButtonSegment<String>(
                  value: 'expense',
                  label: Text('Expenses'),
                ),
                ButtonSegment<String>(value: 'income', label: Text('Income')),
              ],
              selected: <String>{_type},
              onSelectionChanged: (Set<String> value) =>
                  setState(() => _type = value.single),
            ),
            const SizedBox(height: AppSpacing.x3),
            SurfaceCard(
              child: Column(
                children: <Widget>[
                  for (
                    int index = 0;
                    index < categories.length;
                    index++
                  ) ...<Widget>[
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
                              color: AppColors.orangePillSurface,
                              borderRadius: BorderRadius.circular(
                                AppRadius.tile,
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.delete_outline_rounded,
                                  color: AppColors.brandStart,
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'Delete',
                                  style: TextStyle(
                                    color: AppColors.brandStart,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          confirmDismiss: (_) => _handleDeleteRequest(
                            category: cat,
                            usage: usage,
                          ),
                          child: _CategoryTile(
                            category: cat,
                            usage: usage,
                            currency: data.currency,
                            onEdit: () => _openCategorySheet(cat),
                            onArchive: () => _archiveCategory(cat),
                          ),
                        );
                      },
                    ),
                  ],
                  if (categories.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.x4),
                      child: EmptyState(
                        icon: Icons.category_outlined,
                        title: 'No categories here yet',
                        message: 'Add a category to classify your ${_type}s.',
                        actionLabel: 'Add category',
                        onAction: () => _openCategorySheet(),
                      ),
                    ),
                ],
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _showInactive,
              title: const Text('Show archived categories'),
              onChanged: (bool? value) =>
                  setState(() => _showInactive = value ?? false),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.x2),
              child: Text(
                'Swipe left on any category to delete or reassign its transactions.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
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
              style: const TextStyle(color: AppColors.brandStart),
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
      backgroundColor: AppColors.card,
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
      if (result.iconKey != null) {
        await ref
            .read(expenseDataProvider.notifier)
            .setCategoryIconKey(result.category.id, result.iconKey!);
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
    if (usage == 0) {
      final bool confirmed = await AppFeedback.showConfirmationDialog(
        context,
        title: 'Delete “${category.name}”?',
        message: 'This category has no transactions and will be removed.',
        confirmLabel: 'Delete',
        isDestructive: true,
      );
      if (!confirmed || !mounted) return false;
      try {
        await ref.read(expenseDataProvider.notifier).deleteCategory(category.id);
        if (mounted) {
          AppFeedback.showSuccess(context, 'Category deleted');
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

    // Usage > 0: block delete and prompt reassignment first.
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
    bool running = false;
    int processed = 0;
    String? conflictOrError;
    bool completedDelete = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setSheetState) {
            final ExpenseCategory target = candidates.firstWhere(
              (ExpenseCategory c) => c.id == selectedTargetId,
            );
            Future<void> runReassign({required bool deleteOld}) async {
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
                        ? 'Reassigned $usage transactions and deleted ${category.name}'
                        : 'Reassigned $usage transactions and archived ${category.name}',
                  );
                }
              } on ConflictFailure {
                setSheetState(() {
                  running = false;
                  conflictOrError =
                      'A transaction was modified externally in Google Sheets. Refresh data and retry.';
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
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.x4,
                AppSpacing.x1,
                AppSpacing.x4,
                AppSpacing.x5,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Reassign $usage transaction${usage == 1 ? '' : 's'} to…',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '“${category.name}” cannot be deleted while transactions reference it. Move all $usage transaction${usage == 1 ? '' : 's'} in one batch update first.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  DropdownButtonFormField<String>(
                    key: const Key('reassign-target-dropdown'),
                    initialValue: selectedTargetId,
                    decoration: const InputDecoration(
                      labelText: 'Target category',
                    ),
                    items: <DropdownMenuItem<String>>[
                      for (final ExpenseCategory candidate in candidates)
                        DropdownMenuItem<String>(
                          value: candidate.id,
                          child: Text(TextCapitalizer.label(candidate.name)),
                        ),
                    ],
                    onChanged: running
                        ? null
                        : (String? value) {
                            if (value != null) {
                              setSheetState(() => selectedTargetId = value);
                            }
                          },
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
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  if (conflictOrError != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.x3),
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.x3),
                      decoration: BoxDecoration(
                        color: AppColors.orangePillSurface,
                        borderRadius: BorderRadius.circular(AppRadius.tile),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              conflictOrError!,
                              style: const TextStyle(
                                color: AppColors.brandStart,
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
                          child: const Text('Reassign & Archive'),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.x2),
                      Expanded(
                        child: FilledButton(
                          key: const Key('reassign-delete-btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.brandStart,
                          ),
                          onPressed: running
                              ? null
                              : () => runReassign(deleteOld: true),
                          child: const Text('Reassign & Delete'),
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
    required this.onEdit,
    required this.onArchive,
  });

  final ExpenseCategory category;
  final int usage;
  final String currency;
  final VoidCallback onEdit;
  final VoidCallback onArchive;

  @override
  Widget build(BuildContext context) {
    final CategoryVisual visual = CategoryVisuals.forCategory(
      name: category.name,
      type: category.type,
      id: category.id,
    );
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: visual.background,
        child: Icon(visual.icon, color: visual.foreground),
      ),
      title: Row(
        children: <Widget>[
          Flexible(
            child: Text(
              TextCapitalizer.label(category.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (!category.isActive) ...<Widget>[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.mutedSurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: const Text(
                'Archived',
                style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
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
            tooltip: category.isActive ? 'Archive category' : 'Restore category',
            onPressed: onArchive,
            icon: Icon(
              category.isActive
                  ? Icons.archive_outlined
                  : Icons.unarchive_outlined,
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
  });

  final ExpenseCategory category;
  final String? iconKey;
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
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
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
            Text(
              'ICON',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.labels,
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
                                : AppColors.mutedSurface,
                            borderRadius: BorderRadius.circular(AppRadius.tile),
                            border: Border.all(
                              color: _selectedIconKey == entry.key
                                  ? accentColor
                                  : AppColors.border,
                              width: _selectedIconKey == entry.key ? 1.8 : 1,
                            ),
                          ),
                          child: Icon(
                            entry.value,
                            size: 22,
                            color: _selectedIconKey == entry.key
                                ? accentColor
                                : AppColors.textSecondary,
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
