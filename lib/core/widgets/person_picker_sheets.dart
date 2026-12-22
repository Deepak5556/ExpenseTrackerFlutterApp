import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../models/person_model.dart';
import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';
import '../theme/app_icons.dart';
import 'common_ui.dart';
import 'design_system_widgets.dart';

/// Shared Add/Edit Person dialog (Name + optional Notes) with case-insensitive
/// duplicate protection.
Future<PersonModel?> showAddOrEditPersonDialog({
  required BuildContext context,
  required List<PersonModel> existingPeople,
  required Future<PersonModel> Function(String name, String notes) onSave,
  PersonModel? existing,
}) {
  return showDialog<PersonModel>(
    context: context,
    builder: (BuildContext ctx) => _PersonFormDialog(
      existing: existing,
      existingPeople: existingPeople,
      onSave: onSave,
    ),
  );
}

class _PersonFormDialog extends StatefulWidget {
  const _PersonFormDialog({
    required this.existing,
    required this.existingPeople,
    required this.onSave,
  });

  final PersonModel? existing;
  final List<PersonModel> existingPeople;
  final Future<PersonModel> Function(String name, String notes) onSave;

  @override
  State<_PersonFormDialog> createState() => _PersonFormDialogState();
}

class _PersonFormDialogState extends State<_PersonFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _notesController;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _notesController = TextEditingController(
      text: widget.existing?.notes ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final String? validation = validatePersonName(
      name: _nameController.text,
      existing: widget.existingPeople,
      excludePersonId: widget.existing?.id,
    );
    if (validation != null) {
      setState(() => _errorText = validation);
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      final PersonModel saved = await widget.onSave(
        _nameController.text.trim(),
        _notesController.text.trim(),
      );
      if (mounted) Navigator.pop(context, saved);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errorText = error
              .toString()
              .replaceFirst('FormatException: ', '')
              .replaceFirst('Bad state: ', '')
              .replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isEdit = widget.existing != null;
    return AlertDialog(
      title: Text(isEdit ? 'Edit person' : 'Add person'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              key: const Key('person-dialog-name-field'),
              controller: _nameController,
              autofocus: true,
              maxLength: 50,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
              onSubmitted: (_) {
                if (!_saving) _submit();
              },
              decoration: InputDecoration(
                labelText: 'Person name',
                hintText: 'e.g. Adithyan',
                prefixIcon: const Icon(AppIcons.person),
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: AppSpacing.x2),
            TextField(
              key: const Key('person-dialog-notes-field'),
              controller: _notesController,
              maxLength: 100,
              maxLines: 2,
              minLines: 1,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                hintText: 'e.g. College friend, Roommate',
                prefixIcon: Icon(AppIcons.notes),
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('person-dialog-save-btn'),
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : Text(isEdit ? 'Save changes' : 'Add person'),
        ),
      ],
    );
  }
}

/// Searchable single-person picker popup for Paid By (`Me` + active people).
Future<PersonModel?> showSinglePersonPickerSheet({
  required BuildContext context,
  required List<PersonModel> people,
  required List<String> recentPersonIds,
  required String selectedPersonId,
  required Future<PersonModel> Function(String name, String notes) onAddPerson,
  String title = 'Paid by',
}) {
  return showCommonBottomSheet<PersonModel>(
    context: context,
    builder: (BuildContext ctx) => _SinglePersonPickerSheet(
      title: title,
      people: people,
      recentPersonIds: recentPersonIds,
      selectedPersonId: selectedPersonId,
      onAddPerson: onAddPerson,
    ),
  );
}

class _SinglePersonPickerSheet extends StatefulWidget {
  const _SinglePersonPickerSheet({
    required this.title,
    required this.people,
    required this.recentPersonIds,
    required this.selectedPersonId,
    required this.onAddPerson,
  });

  final String title;
  final List<PersonModel> people;
  final List<String> recentPersonIds;
  final String selectedPersonId;
  final Future<PersonModel> Function(String name, String notes) onAddPerson;

  @override
  State<_SinglePersonPickerSheet> createState() =>
      _SinglePersonPickerSheetState();
}

class _SinglePersonPickerSheetState extends State<_SinglePersonPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  String _query = '';
  late List<PersonModel> _people;

  @override
  void initState() {
    super.initState();
    _people = List<PersonModel>.of(widget.people);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    _debounce?.cancel();
    if (val.isEmpty || _people.length < 40) {
      setState(() => _query = val);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 120), () {
      if (mounted) setState(() => _query = val);
    });
  }

  Future<void> _addPerson() async {
    final PersonModel? added = await showAddOrEditPersonDialog(
      context: context,
      existingPeople: _people,
      onSave: widget.onAddPerson,
    );
    if (added != null && mounted) {
      Navigator.pop(context, added);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String q = _query.trim().toLowerCase();
    final List<PersonModel> active =
        _people
            .where((PersonModel p) => p.isActive && !p.isSelf)
            .toList(growable: false)
          ..sort(
            (PersonModel a, PersonModel b) =>
                a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );

    final Map<String, PersonModel> byId = <String, PersonModel>{
      for (final PersonModel p in active) p.id: p,
    };
    final List<PersonModel> recent = q.isNotEmpty
        ? const <PersonModel>[]
        : <PersonModel>[
            for (final String id in widget.recentPersonIds)
              if (byId.containsKey(id)) byId[id]!,
          ].take(4).toList(growable: false);

    final bool includeMe = q.isEmpty || 'me'.contains(q);
    final List<PersonModel> filtered = q.isEmpty
        ? active
        : active
              .where((PersonModel p) => p.name.toLowerCase().contains(q))
              .toList(growable: false);

    final List<PersonModel> rows = <PersonModel>[
      if (includeMe) kSelfPerson,
      ...filtered,
    ];

    final double sheetHeight = (MediaQuery.sizeOf(context).height * 0.78).clamp(
      400.0,
      640.0,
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
                        widget.title,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('single-person-add-btn'),
                      onPressed: _addPerson,
                      icon: const Icon(AppIcons.personAdd, size: 18),
                      label: const Text('Add person'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x2),
                CommonSearchField(
                  key: const Key('single-person-search-field'),
                  controller: _searchController,
                  hintText: 'Search people by name',
                  onChanged: _onSearchChanged,
                ),
                if (recent.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.x3),
                  const CommonSectionHeader(title: 'Recently selected'),
                  const SizedBox(height: AppSpacing.x1),
                  Wrap(
                    spacing: AppSpacing.x2,
                    runSpacing: AppSpacing.x1,
                    children: <Widget>[
                      for (final PersonModel p in recent)
                        ChoiceChip(
                          label: Text(p.name),
                          selected: widget.selectedPersonId == p.id,
                          onSelected: (_) => Navigator.pop(context, p),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: EmptyState(
                      icon: AppIcons.search,
                      title: 'No matching person',
                      message: 'No saved person matched "$_query".',
                      actionLabel: 'Add person',
                      onAction: _addPerson,
                    ),
                  )
                : ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (BuildContext context, int index) =>
                        const Divider(height: 1),
                    itemBuilder: (BuildContext context, int index) {
                      final PersonModel p = rows[index];
                      final bool selected = widget.selectedPersonId == p.id;
                      return ListTile(
                        key: Key('single-person-row-${p.id}'),
                        onTap: () => Navigator.pop(context, p),
                        leading: _PersonAvatar(
                          name: p.name,
                          selected: selected,
                        ),
                        title: Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                        subtitle: p.isSelf
                            ? const Text('You')
                            : (p.notes.isNotEmpty
                                  ? Text(
                                      p.notes,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    )
                                  : null),
                        trailing: selected
                            ? Icon(
                                AppIcons.checkedBox,
                                color: context.appColors.brandStart,
                              )
                            : null,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Searchable multi-person picker popup for Paid For supporting 200+ people.
Future<List<PersonModel>?> showMultiPersonPickerSheet({
  required BuildContext context,
  required List<PersonModel> people,
  required List<String> recentPersonIds,
  required List<String> selectedPersonIds,
  required Future<PersonModel> Function(String name, String notes) onAddPerson,
  String title = 'Paid for',
}) {
  return showCommonBottomSheet<List<PersonModel>>(
    context: context,
    builder: (BuildContext ctx) => _MultiPersonPickerSheet(
      title: title,
      people: people,
      recentPersonIds: recentPersonIds,
      selectedPersonIds: selectedPersonIds,
      onAddPerson: onAddPerson,
    ),
  );
}

class _MultiPersonPickerSheet extends StatefulWidget {
  const _MultiPersonPickerSheet({
    required this.title,
    required this.people,
    required this.recentPersonIds,
    required this.selectedPersonIds,
    required this.onAddPerson,
  });

  final String title;
  final List<PersonModel> people;
  final List<String> recentPersonIds;
  final List<String> selectedPersonIds;
  final Future<PersonModel> Function(String name, String notes) onAddPerson;

  @override
  State<_MultiPersonPickerSheet> createState() =>
      _MultiPersonPickerSheetState();
}

class _MultiPersonPickerSheetState extends State<_MultiPersonPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  String _query = '';
  late List<PersonModel> _people;
  late final Set<String> _selectedIds;

  @override
  void initState() {
    super.initState();
    _people = List<PersonModel>.of(widget.people);
    _selectedIds = Set<String>.from(
      widget.selectedPersonIds.isEmpty
          ? const <String>[PersonModel.selfId]
          : widget.selectedPersonIds,
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    _debounce?.cancel();
    if (val.isEmpty || _people.length < 40) {
      setState(() => _query = val);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 120), () {
      if (mounted) setState(() => _query = val);
    });
  }

  Future<void> _addPerson() async {
    final PersonModel? added = await showAddOrEditPersonDialog(
      context: context,
      existingPeople: _people,
      onSave: widget.onAddPerson,
    );
    if (added != null && mounted) {
      setState(() {
        if (!_people.any((PersonModel p) => p.id == added.id)) {
          _people = <PersonModel>[..._people, added];
        }
        _selectedIds.add(added.id);
      });
    }
  }

  void _toggle(String personId) {
    setState(() {
      if (_selectedIds.contains(personId)) {
        _selectedIds.remove(personId);
      } else {
        _selectedIds.add(personId);
      }
    });
  }

  void _confirm() {
    if (_selectedIds.isEmpty) return;
    final Map<String, PersonModel> byId = <String, PersonModel>{
      PersonModel.selfId: kSelfPerson,
      for (final PersonModel p in _people) p.id: p,
    };
    final List<PersonModel> result = <PersonModel>[
      if (_selectedIds.contains(PersonModel.selfId)) kSelfPerson,
      for (final String id in _selectedIds)
        if (id != PersonModel.selfId && byId.containsKey(id)) byId[id]!,
    ];
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final String q = _query.trim().toLowerCase();
    final List<PersonModel> active =
        _people
            .where((PersonModel p) => p.isActive && !p.isSelf)
            .toList(growable: false)
          ..sort(
            (PersonModel a, PersonModel b) =>
                a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    final Map<String, PersonModel> byId = <String, PersonModel>{
      PersonModel.selfId: kSelfPerson,
      for (final PersonModel p in active) p.id: p,
    };

    final List<PersonModel> recent = q.isNotEmpty
        ? const <PersonModel>[]
        : <PersonModel>[
            for (final String id in widget.recentPersonIds)
              if (byId.containsKey(id)) byId[id]!,
          ].take(4).toList(growable: false);

    final bool includeMe = q.isEmpty || 'me'.contains(q);
    final List<PersonModel> filtered = q.isEmpty
        ? active
        : active
              .where((PersonModel p) => p.name.toLowerCase().contains(q))
              .toList(growable: false);
    final List<PersonModel> rows = <PersonModel>[
      if (includeMe) kSelfPerson,
      ...filtered,
    ];

    final List<PersonModel> selectedPeople = <PersonModel>[
      if (_selectedIds.contains(PersonModel.selfId)) kSelfPerson,
      for (final String id in _selectedIds)
        if (id != PersonModel.selfId && byId.containsKey(id)) byId[id]!,
    ];

    final double sheetHeight = (MediaQuery.sizeOf(context).height * 0.84).clamp(
      440.0,
      700.0,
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
              AppSpacing.x2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        widget.title,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('multi-person-add-btn'),
                      onPressed: _addPerson,
                      icon: const Icon(AppIcons.personAdd, size: 18),
                      label: const Text('Add person'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x2),
                CommonSearchField(
                  key: const Key('multi-person-search-field'),
                  controller: _searchController,
                  hintText: 'Search people to include in split',
                  onChanged: _onSearchChanged,
                ),
                if (selectedPeople.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '${selectedPeople.length} selected',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: context.appColors.textSecondary,
                              ),
                        ),
                      ),
                      if (rows.length <= 25 && rows.isNotEmpty)
                        TextButton(
                          onPressed: () {
                            setState(() {
                              for (final PersonModel p in rows) {
                                _selectedIds.add(p.id);
                              }
                            });
                          },
                          child: const Text('Select all'),
                        ),
                      TextButton(
                        onPressed: () => setState(() => _selectedIds.clear()),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        for (final PersonModel p in selectedPeople)
                          Padding(
                            padding: const EdgeInsets.only(
                              right: AppSpacing.x1,
                            ),
                            child: InputChip(
                              label: Text(p.name),
                              onDeleted: () => _toggle(p.id),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (recent.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.x2),
                  const CommonSectionHeader(title: 'Recently selected'),
                  const SizedBox(height: AppSpacing.x1),
                  Wrap(
                    spacing: AppSpacing.x2,
                    runSpacing: AppSpacing.x1,
                    children: <Widget>[
                      for (final PersonModel p in recent)
                        FilterChip(
                          label: Text(p.name),
                          selected: _selectedIds.contains(p.id),
                          onSelected: (_) => _toggle(p.id),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: EmptyState(
                      icon: AppIcons.search,
                      title: 'No matching people',
                      message: 'No saved people matched "$_query".',
                      actionLabel: 'Add person',
                      onAction: _addPerson,
                    ),
                  )
                : ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (BuildContext context, int index) =>
                        const Divider(height: 1),
                    itemBuilder: (BuildContext context, int index) {
                      final PersonModel p = rows[index];
                      final bool checked = _selectedIds.contains(p.id);
                      return ListTile(
                        key: Key('multi-person-row-${p.id}'),
                        onTap: () => _toggle(p.id),
                        leading: _PersonAvatar(name: p.name, selected: checked),
                        title: Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: checked
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                        subtitle: p.isSelf
                            ? const Text('You')
                            : (p.notes.isNotEmpty
                                  ? Text(
                                      p.notes,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    )
                                  : null),
                        trailing: Icon(
                          checked
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          color: checked
                              ? context.appColors.brandStart
                              : context.appColors.labels,
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.x4,
              AppSpacing.x3,
              AppSpacing.x4,
              AppSpacing.x4,
            ),
            decoration: BoxDecoration(
              color: context.appColors.card,
              border: Border(top: BorderSide(color: context.appColors.border)),
            ),
            child: CommonPrimaryButton(
              key: const Key('multi-person-confirm-btn'),
              label: _selectedIds.isEmpty
                  ? 'Select at least 1 person'
                  : 'Confirm (${_selectedIds.length})',
              onPressed: _selectedIds.isEmpty ? null : _confirm,
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonAvatar extends StatelessWidget {
  const _PersonAvatar({required this.name, required this.selected});

  final String name;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final String initial = name.trim().isEmpty
        ? '?'
        : name.trim().characters.first.toUpperCase();
    return CircleAvatar(
      radius: 18,
      backgroundColor: selected
          ? context.appColors.brandStart
          : context.appColors.orangePillSurface,
      child: Text(
        initial,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : context.appColors.orangePillText,
        ),
      ),
    );
  }
}
