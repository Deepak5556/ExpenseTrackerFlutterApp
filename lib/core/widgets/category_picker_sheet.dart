import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../models/category_model.dart';
import '../../models/expense_transaction.dart';
import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';
import '../theme/app_icons.dart';
import '../utils/category_organizer.dart';
import '../utils/category_visuals.dart';
import '../utils/text_capitalizer.dart';
import 'common_ui.dart';
import 'design_system_widgets.dart';

class CategoryPickerResult {
  const CategoryPickerResult({
    required this.category,
    this.newlyCreated = false,
    this.iconKey,
    this.colorIndex,
  });

  final CategoryModel category;
  final bool newlyCreated;
  final String? iconKey;
  final int? colorIndex;
}

/// Opens a searchable category selection modal sheet displaying Recently Used,
/// Frequently Used, Main, and Other categories with one-tap selection and
/// inline creation.
Future<CategoryPickerResult?> showCategoryPickerSheet({
  required BuildContext context,
  required String transactionType,
  required List<CategoryModel> activeCategories,
  required List<ExpenseTransaction> transactions,
  required List<String> recentCategoryIds,
  required Set<String> allExistingIds,
  String? selectedCategoryId,
  Future<void> Function(
    CategoryModel newCategory,
    String iconKey,
    int? colorIndex,
  )?
  onCreateCategory,
}) {
  return showCommonBottomSheet<CategoryPickerResult>(
    context: context,
    builder: (BuildContext sheetContext) => _CategoryPickerSheet(
      transactionType: transactionType,
      activeCategories: activeCategories,
      transactions: transactions,
      recentCategoryIds: recentCategoryIds,
      allExistingIds: allExistingIds,
      selectedCategoryId: selectedCategoryId,
      onCreateCategory: onCreateCategory,
    ),
  );
}

class _CategoryPickerSheet extends StatefulWidget {
  const _CategoryPickerSheet({
    required this.transactionType,
    required this.activeCategories,
    required this.transactions,
    required this.recentCategoryIds,
    required this.allExistingIds,
    required this.selectedCategoryId,
    required this.onCreateCategory,
  });

  final String transactionType;
  final List<CategoryModel> activeCategories;
  final List<ExpenseTransaction> transactions;
  final List<String> recentCategoryIds;
  final Set<String> allExistingIds;
  final String? selectedCategoryId;
  final Future<void> Function(
    CategoryModel newCategory,
    String iconKey,
    int? colorIndex,
  )?
  onCreateCategory;

  @override
  State<_CategoryPickerSheet> createState() => _CategoryPickerSheetState();
}

class _CategoryPickerSheetState extends State<_CategoryPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  bool _creatingSuggestion = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Map<String, int> _frequencyMap() {
    final Map<String, int> counts = <String, int>{};
    for (final ExpenseTransaction tx in widget.transactions) {
      if (tx.type.name == widget.transactionType) {
        counts.update(tx.categoryId, (int v) => v + 1, ifAbsent: () => 1);
      }
    }
    return counts;
  }

  Future<void> _selectSuggestion(CuratedCategorySuggestion suggestion) async {
    if (_creatingSuggestion) return;
    final String lower = suggestion.name.trim().toLowerCase();
    final CategoryModel? match = widget.activeCategories
        .where(
          (CategoryModel c) =>
              suggestion.matches(c) || c.name.trim().toLowerCase() == lower,
        )
        .firstOrNull;
    if (match != null) {
      Navigator.pop(context, CategoryPickerResult(category: match));
      return;
    }

    setState(() => _creatingSuggestion = true);
    try {
      final String newId = widget.allExistingIds.contains(suggestion.id)
          ? '${suggestion.id}-${const Uuid().v4().substring(0, 6)}'
          : suggestion.id;
      final CategoryModel created = CategoryModel(
        id: newId,
        name: suggestion.name,
        type: widget.transactionType,
      );
      final String iconKey = _defaultIconKeyForSuggestion(suggestion.name);
      if (widget.onCreateCategory != null) {
        await widget.onCreateCategory!(created, iconKey, null);
      }
      if (mounted) {
        Navigator.pop(
          context,
          CategoryPickerResult(
            category: created,
            newlyCreated: true,
            iconKey: iconKey,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _creatingSuggestion = false);
    }
  }

  Future<void> _openCreateDialog({String initialName = ''}) async {
    final Set<String> activeNames = <String>{
      for (final CategoryModel c in widget.activeCategories)
        c.name.trim().toLowerCase(),
    };
    final _InlineCategoryDraft? draft = await showDialog<_InlineCategoryDraft>(
      context: context,
      builder: (BuildContext ctx) => _CreateCategoryDialog(
        typeName: widget.transactionType,
        initialName: initialName,
        existingNames: activeNames,
      ),
    );
    if (draft == null || !mounted) return;

    setState(() => _creatingSuggestion = true);
    try {
      final String slug = draft.name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-|-$'), '');
      final String baseId =
          'cat-${slug.isEmpty ? DateTime.now().millisecondsSinceEpoch : slug}';
      final String newId = widget.allExistingIds.contains(baseId)
          ? '$baseId-${const Uuid().v4().substring(0, 6)}'
          : baseId;
      final CategoryModel created = CategoryModel(
        id: newId,
        name: draft.name,
        type: widget.transactionType,
      );
      if (widget.onCreateCategory != null) {
        await widget.onCreateCategory!(
          created,
          draft.iconKey,
          draft.colorIndex,
        );
      }
      if (mounted) {
        Navigator.pop(
          context,
          CategoryPickerResult(
            category: created,
            newlyCreated: true,
            iconKey: draft.iconKey,
            colorIndex: draft.colorIndex,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _creatingSuggestion = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String normalizedQuery = _query.trim().toLowerCase();
    final Map<String, CategoryModel> activeById = <String, CategoryModel>{
      for (final CategoryModel c in widget.activeCategories) c.id: c,
    };

    final OrganizedExpenseCategories? organized =
        widget.transactionType == 'expense'
        ? CategoryOrganizer.partitionExpenseCategories(widget.activeCategories)
        : null;

    final List<CategoryModel> recent = <CategoryModel>[
      for (final String id in widget.recentCategoryIds)
        if (activeById.containsKey(id)) activeById[id]!,
    ].take(4).toList(growable: false);

    final Map<String, int> freq = _frequencyMap();
    final List<CategoryModel> frequent =
        widget.activeCategories
            .where((CategoryModel c) => (freq[c.id] ?? 0) > 0)
            .toList(growable: false)
          ..sort(
            (CategoryModel a, CategoryModel b) =>
                (freq[b.id] ?? 0).compareTo(freq[a.id] ?? 0),
          );
    final List<CategoryModel> topFrequent = frequent
        .take(4)
        .toList(growable: false);

    final List<CategoryModel> filteredCategories = normalizedQuery.isEmpty
        ? const <CategoryModel>[]
        : widget.activeCategories
              .where(
                (CategoryModel c) =>
                    c.name.toLowerCase().contains(normalizedQuery),
              )
              .toList(growable: false);
    final List<CuratedCategorySuggestion> filteredSuggestions =
        normalizedQuery.isEmpty || organized == null
        ? const <CuratedCategorySuggestion>[]
        : organized.otherSuggestions
              .where(
                (CuratedCategorySuggestion s) =>
                    s.name.toLowerCase().contains(normalizedQuery),
              )
              .toList(growable: false);

    final double sheetHeight = (MediaQuery.sizeOf(context).height * 0.82).clamp(
      420.0,
      680.0,
    );

    return SizedBox(
      height: sheetHeight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.x4,
              0,
              AppSpacing.x4,
              AppSpacing.x3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Select ${widget.transactionType} category',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (widget.onCreateCategory != null)
                      TextButton.icon(
                        key: const Key('category-picker-add-new-btn'),
                        onPressed: _creatingSuggestion
                            ? null
                            : () => _openCreateDialog(),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add new'),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x2),
                CommonSearchField(
                  key: const Key('category-picker-search-field'),
                  controller: _searchController,
                  hintText: 'Search categories (e.g. Food, Travel, Medical)',
                  onChanged: (String val) => setState(() => _query = val),
                ),
              ],
            ),
          ),
          if (_creatingSuggestion) const LinearProgressIndicator(minHeight: 2),
          const Divider(height: 1),
          Expanded(
            child: normalizedQuery.isNotEmpty
                ? _buildSearchResults(filteredCategories, filteredSuggestions)
                : _buildSections(
                    recent: recent,
                    frequent: topFrequent,
                    organized: organized,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResults(
    List<CategoryModel> filteredCategories,
    List<CuratedCategorySuggestion> filteredSuggestions,
  ) {
    if (filteredCategories.isEmpty && filteredSuggestions.isEmpty) {
      return Center(
        child: EmptyState(
          icon: AppIcons.search,
          title: 'No matching categories',
          message: 'No ${widget.transactionType} categories matched "$_query".',
          actionLabel: widget.onCreateCategory != null
              ? 'Create "${_query.trim()}"'
              : null,
          onAction: widget.onCreateCategory != null
              ? () => _openCreateDialog(initialName: _query.trim())
              : null,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.x4),
      children: <Widget>[
        if (filteredCategories.isNotEmpty) ...<Widget>[
          const CommonSectionHeader(title: 'Matching categories'),
          const SizedBox(height: AppSpacing.x2),
          _CategoryGrid(
            categories: filteredCategories,
            selectedId: widget.selectedCategoryId,
            onTapCategory: (CategoryModel cat) =>
                Navigator.pop(context, CategoryPickerResult(category: cat)),
          ),
        ],
        if (filteredSuggestions.isNotEmpty) ...<Widget>[
          if (filteredCategories.isNotEmpty)
            const SizedBox(height: AppSpacing.x4),
          const CommonSectionHeader(title: 'More suggested categories'),
          const SizedBox(height: AppSpacing.x2),
          _SuggestionGrid(
            suggestions: filteredSuggestions,
            typeName: widget.transactionType,
            onTapSuggestion: _selectSuggestion,
          ),
        ],
      ],
    );
  }

  Widget _buildSections({
    required List<CategoryModel> recent,
    required List<CategoryModel> frequent,
    required OrganizedExpenseCategories? organized,
  }) {
    final List<CategoryModel> mainCategories = organized == null
        ? widget.activeCategories
        : organized.primary;
    final List<CategoryModel> otherExisting =
        organized?.otherExisting ?? const <CategoryModel>[];
    final List<CuratedCategorySuggestion> otherSuggestions =
        organized?.otherSuggestions ?? const <CuratedCategorySuggestion>[];

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.x4),
      children: <Widget>[
        if (recent.isNotEmpty) ...<Widget>[
          const CommonSectionHeader(title: 'Recently used'),
          const SizedBox(height: AppSpacing.x2),
          _CategoryGrid(
            categories: recent,
            selectedId: widget.selectedCategoryId,
            onTapCategory: (CategoryModel cat) =>
                Navigator.pop(context, CategoryPickerResult(category: cat)),
          ),
          const SizedBox(height: AppSpacing.x4),
        ],
        if (frequent.isNotEmpty) ...<Widget>[
          const CommonSectionHeader(title: 'Frequently used'),
          const SizedBox(height: AppSpacing.x2),
          _CategoryGrid(
            categories: frequent,
            selectedId: widget.selectedCategoryId,
            onTapCategory: (CategoryModel cat) =>
                Navigator.pop(context, CategoryPickerResult(category: cat)),
          ),
          const SizedBox(height: AppSpacing.x4),
        ],
        CommonSectionHeader(
          title: organized == null ? 'All categories' : 'Main categories',
        ),
        const SizedBox(height: AppSpacing.x2),
        if (mainCategories.isEmpty && otherExisting.isEmpty)
          const Text(
            'No categories available yet.',
            style: TextStyle(color: AppColors.textSecondary),
          )
        else
          _CategoryGrid(
            categories: mainCategories,
            selectedId: widget.selectedCategoryId,
            onTapCategory: (CategoryModel cat) =>
                Navigator.pop(context, CategoryPickerResult(category: cat)),
          ),
        if (otherExisting.isNotEmpty ||
            otherSuggestions.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.x4),
          const CommonSectionHeader(title: 'Other categories'),
          const SizedBox(height: AppSpacing.x2),
          if (otherExisting.isNotEmpty) ...<Widget>[
            _CategoryGrid(
              categories: otherExisting,
              selectedId: widget.selectedCategoryId,
              onTapCategory: (CategoryModel cat) =>
                  Navigator.pop(context, CategoryPickerResult(category: cat)),
            ),
            if (otherSuggestions.isNotEmpty)
              const SizedBox(height: AppSpacing.x2),
          ],
          if (otherSuggestions.isNotEmpty)
            _SuggestionGrid(
              suggestions: otherSuggestions,
              typeName: widget.transactionType,
              onTapSuggestion: _selectSuggestion,
            ),
        ],
      ],
    );
  }

  static String _defaultIconKeyForSuggestion(String name) {
    final String lower = name.trim().toLowerCase();
    for (final String key in CategoryVisuals.selectableIcons.keys) {
      if (lower.contains(key)) return key;
    }
    return CategoryVisuals.selectableIcons.keys.first;
  }
}

class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({
    required this.categories,
    required this.selectedId,
    required this.onTapCategory,
  });

  final List<CategoryModel> categories;
  final String? selectedId;
  final ValueChanged<CategoryModel> onTapCategory;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int crossCount = constraints.maxWidth >= 460 ? 3 : 2;
        final double itemWidth =
            (constraints.maxWidth - (AppSpacing.x2 * (crossCount - 1))) /
            crossCount;
        return Wrap(
          spacing: AppSpacing.x2,
          runSpacing: AppSpacing.x2,
          children: <Widget>[
            for (final CategoryModel cat in categories)
              SizedBox(
                width: itemWidth,
                child: _UniformCategoryTile(
                  label: TextCapitalizer.label(cat.name),
                  visual: CategoryVisuals.forCategory(
                    name: cat.name,
                    type: cat.type,
                    id: cat.id,
                  ),
                  selected: cat.id == selectedId,
                  onTap: () => onTapCategory(cat),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SuggestionGrid extends StatelessWidget {
  const _SuggestionGrid({
    required this.suggestions,
    required this.typeName,
    required this.onTapSuggestion,
  });

  final List<CuratedCategorySuggestion> suggestions;
  final String typeName;
  final ValueChanged<CuratedCategorySuggestion> onTapSuggestion;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int crossCount = constraints.maxWidth >= 460 ? 3 : 2;
        final double itemWidth =
            (constraints.maxWidth - (AppSpacing.x2 * (crossCount - 1))) /
            crossCount;
        return Wrap(
          spacing: AppSpacing.x2,
          runSpacing: AppSpacing.x2,
          children: <Widget>[
            for (final CuratedCategorySuggestion suggestion in suggestions)
              SizedBox(
                width: itemWidth,
                child: _UniformCategoryTile(
                  key: Key('picker-suggestion-${suggestion.id}'),
                  label: TextCapitalizer.label(suggestion.name),
                  visual: CategoryVisuals.forCategory(
                    name: suggestion.name,
                    type: typeName,
                    id: suggestion.id,
                  ),
                  selected: false,
                  isSuggestion: true,
                  onTap: () => onTapSuggestion(suggestion),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _UniformCategoryTile extends StatelessWidget {
  const _UniformCategoryTile({
    required this.label,
    required this.visual,
    required this.selected,
    required this.onTap,
    this.isSuggestion = false,
    super.key,
  });

  final String label;
  final CategoryVisual visual;
  final bool selected;
  final bool isSuggestion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    return Material(
      color: selected ? colors.orangePillSurface : colors.mutedSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.tile),
        side: BorderSide(
          color: selected ? colors.brandStart : colors.border,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.x2,
              vertical: AppSpacing.x2,
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: visual.background,
                    borderRadius: BorderRadius.circular(AppRadius.tile - 4),
                  ),
                  alignment: Alignment.center,
                  child: Icon(visual.icon, size: 18, color: visual.foreground),
                ),
                const SizedBox(width: AppSpacing.x2),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: selected
                          ? colors.orangePillText
                          : colors.textPrimary,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
                if (selected)
                  Icon(AppIcons.checkedBox, size: 16, color: colors.brandStart)
                else if (isSuggestion)
                  Icon(Icons.add_rounded, size: 16, color: colors.labels),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineCategoryDraft {
  const _InlineCategoryDraft({
    required this.name,
    required this.iconKey,
    this.colorIndex,
  });

  final String name;
  final String iconKey;
  final int? colorIndex;
}

class _CreateCategoryDialog extends StatefulWidget {
  const _CreateCategoryDialog({
    required this.typeName,
    required this.initialName,
    required this.existingNames,
  });

  final String typeName;
  final String initialName;
  final Set<String> existingNames;

  @override
  State<_CreateCategoryDialog> createState() => _CreateCategoryDialogState();
}

class _CreateCategoryDialogState extends State<_CreateCategoryDialog> {
  late final TextEditingController _nameController;
  String _selectedIconKey = CategoryVisuals.selectableIcons.keys.first;
  int _selectedColorIndex = 0;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'Category name is required');
      return;
    }
    if (widget.existingNames.contains(name.toLowerCase())) {
      setState(() => _errorText = 'Category "$name" already exists');
      return;
    }
    Navigator.pop(
      context,
      _InlineCategoryDraft(
        name: name,
        iconKey: _selectedIconKey,
        colorIndex: _selectedColorIndex,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg) =
        CategoryVisuals.paletteOptions[_selectedColorIndex];
    return AlertDialog(
      title: Text('Add ${widget.typeName} category'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              key: const Key('inline-add-category-field'),
              controller: _nameController,
              autofocus: true,
              maxLength: 40,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
              decoration: InputDecoration(
                labelText: 'Category name',
                hintText: 'e.g. Subscriptions, Gifts',
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: AppSpacing.x2),
            const CommonSectionHeader(title: 'Color'),
            const SizedBox(height: AppSpacing.x2),
            Wrap(
              spacing: AppSpacing.x2,
              runSpacing: AppSpacing.x2,
              children: <Widget>[
                for (int i = 0; i < CategoryVisuals.paletteOptions.length; i++)
                  InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    onTap: () => setState(() => _selectedColorIndex = i),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: CategoryVisuals.paletteOptions[i].$1,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _selectedColorIndex == i
                              ? CategoryVisuals.paletteOptions[i].$2
                              : AppColors.border,
                          width: _selectedColorIndex == i ? 2.2 : 1,
                        ),
                      ),
                      child: _selectedColorIndex == i
                          ? Icon(
                              AppIcons.check,
                              size: 16,
                              color: CategoryVisuals.paletteOptions[i].$2,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.x3),
            const CommonSectionHeader(title: 'Icon'),
            const SizedBox(height: AppSpacing.x2),
            SizedBox(
              width: 320,
              height: 112,
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: AppSpacing.x2,
                  runSpacing: AppSpacing.x2,
                  children: <Widget>[
                    for (final MapEntry<String, IconData> entry
                        in CategoryVisuals.selectableIcons.entries)
                      InkWell(
                        key: Key('inline-cat-icon-${entry.key}'),
                        borderRadius: BorderRadius.circular(AppRadius.tile),
                        onTap: () =>
                            setState(() => _selectedIconKey = entry.key),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: _selectedIconKey == entry.key
                                ? bg
                                : AppColors.mutedSurface,
                            borderRadius: BorderRadius.circular(AppRadius.tile),
                            border: Border.all(
                              color: _selectedIconKey == entry.key
                                  ? fg
                                  : AppColors.border,
                              width: _selectedIconKey == entry.key ? 1.8 : 1,
                            ),
                          ),
                          child: Icon(
                            entry.value,
                            size: 20,
                            color: _selectedIconKey == entry.key
                                ? fg
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('inline-add-category-save-btn'),
          onPressed: _submit,
          child: const Text('Add category'),
        ),
      ],
    );
  }
}
