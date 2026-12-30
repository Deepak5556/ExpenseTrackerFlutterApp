import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/sharing_calculator.dart';
import '../../../core/widgets/app_pagination_bar.dart';
import '../../../core/widgets/common_ui.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/person_picker_sheets.dart';
import '../../../models/person_model.dart';
import '../../data/expense_data_provider.dart';
import '../../settings/appearance_preferences_controller.dart';

/// Dedicated screen for creating, searching, editing, archiving, and safely
/// deleting contacts (optimized for 100-200+ people).
class PeopleManagementScreen extends ConsumerStatefulWidget {
  const PeopleManagementScreen({super.key});

  @override
  ConsumerState<PeopleManagementScreen> createState() =>
      _PeopleManagementScreenState();
}

class _PeopleManagementScreenState
    extends ConsumerState<PeopleManagementScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _showArchived = false;
  int _pageIndex = 0;
  int _pageSize = 20;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final int count = ref.read(expenseDataProvider).people.length;
    if (value.isEmpty || count < 40) {
      setState(() {
        _query = value;
        _pageIndex = 0;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 120), () {
      if (mounted) {
        setState(() {
          _query = value;
          _pageIndex = 0;
        });
      }
    });
  }

  Future<void> _openPersonForm([PersonModel? existing]) async {
    final ExpenseDataController controller = ref.read(
      expenseDataProvider.notifier,
    );
    final List<PersonModel> current = ref.read(expenseDataProvider).people;
    final PersonModel? saved = await showAddOrEditPersonDialog(
      context: context,
      existingPeople: current,
      existing: existing,
      onSave: (String name, String notes) async {
        if (existing == null) {
          return controller.createPerson(name: name, notes: notes);
        }
        return controller.updatePerson(
          existing.copyWith(name: name, notes: notes),
        );
      },
    );
    if (saved != null && mounted) {
      AppFeedback.showSuccess(
        context,
        existing == null ? '${saved.name} added' : '${saved.name} updated',
      );
    }
  }

  Future<void> _handleDeleteOrArchive(PersonModel person) async {
    final ExpenseDataController controller = ref.read(
      expenseDataProvider.notifier,
    );
    final bool referenced = controller.isPersonReferenced(person.id);

    if (referenced) {
      final bool archive = await showCommonConfirmDialog(
        context: context,
        title: 'Archive ${person.name}?',
        message:
            'Permanent deletion is unavailable because existing expenses or settlements reference ${person.name}. Archiving hides them from new pickers while keeping all past records and balances accurate.',
        confirmLabel: 'Archive',
      );
      if (!archive || !mounted) return;
      try {
        await controller.deleteOrArchivePerson(person.id);
        if (mounted) {
          AppFeedback.showSuccess(context, '${person.name} archived');
        }
      } catch (error) {
        if (mounted) {
          AppFeedback.showUserError(context, error, isSyncContext: true);
        }
      }
      return;
    }

    final bool confirmDelete = await showCommonConfirmDialog(
      context: context,
      title: 'Delete ${person.name}?',
      message:
          '${person.name} has no linked expenses or settlements and will be permanently removed.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmDelete || !mounted) return;
    try {
      await controller.deleteOrArchivePerson(person.id);
      if (mounted) {
        final AppearancePreferencesState prefs = ref.read(
          appearancePreferencesProvider,
        );
        AppFeedback.showDeleteSuccess(
          context,
          '${person.name} deleted',
          soundEnabled: prefs.deleteSoundEnabled,
          vibrationEnabled: prefs.deleteVibrationEnabled,
        );
      }
    } catch (error) {
      if (mounted) {
        AppFeedback.showUserError(context, error, isSyncContext: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final SharingDashboardSummary summary = ref.watch(sharingSummaryProvider);
    final String normalizedQuery = _query.trim().toLowerCase();

    final List<PersonModel> filtered =
        data.people
            .where((PersonModel p) {
              if (p.isSelf) return false;
              if (!_showArchived && !p.isActive) return false;
              if (normalizedQuery.isEmpty) return true;
              return p.name.toLowerCase().contains(normalizedQuery) ||
                  p.notes.toLowerCase().contains(normalizedQuery);
            })
            .toList(growable: false)
          ..sort(
            (PersonModel a, PersonModel b) =>
                a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    final PaginatedSlice<PersonModel> pageSlice = ListPaginator.paginate(
      filtered,
      pageIndex: _pageIndex,
      pageSize: _pageSize,
    );

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(
        title: const Text('People'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Add person',
            key: const Key('people-appbar-add-btn'),
            onPressed: () => _openPersonForm(),
            icon: const Icon(AppIcons.personAdd),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('add-person-fab'),
        onPressed: () => _openPersonForm(),
        backgroundColor: AppColors.brandStart,
        foregroundColor: Colors.white,
        icon: const Icon(AppIcons.personAdd),
        label: const Text('Add person'),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.x4,
              AppSpacing.x3,
              AppSpacing.x4,
              AppSpacing.x2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                CommonSearchField(
                  key: const Key('people-search-field'),
                  controller: _searchController,
                  hintText: 'Search people by name or note',
                  onChanged: _onSearchChanged,
                ),
                const SizedBox(height: AppSpacing.x2),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${filtered.length} ${filtered.length == 1 ? 'person' : 'people'}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    FilterChip(
                      label: const Text('Show archived'),
                      selected: _showArchived,
                      onSelected: (bool v) => setState(() {
                        _showArchived = v;
                        _pageIndex = 0;
                      }),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(AppSpacing.x4),
                    child: EmptyState(
                      icon: AppIcons.people,
                      title: normalizedQuery.isNotEmpty
                          ? 'No matching people'
                          : 'No people saved yet',
                      message: normalizedQuery.isNotEmpty
                          ? 'Try a different search or add a new person.'
                          : 'Add friends, family, or roommates to split expenses and track settlements.',
                      actionLabel: 'Add person',
                      onAction: () => _openPersonForm(),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.x4,
                      AppSpacing.x1,
                      AppSpacing.x4,
                      96,
                    ),
                    itemCount: pageSlice.items.length + 1,
                    separatorBuilder: (BuildContext context, int index) =>
                        const SizedBox(height: AppSpacing.x2),
                    itemBuilder: (BuildContext context, int index) {
                      if (index == pageSlice.items.length) {
                        return AppPaginationBar(
                          key: const Key('people-pagination-bar'),
                          previousKey: const Key('people-prev-page-btn'),
                          nextKey: const Key('people-next-page-btn'),
                          currentPage: pageSlice.pageIndex,
                          totalPages: pageSlice.totalPages,
                          totalItems: pageSlice.totalItems,
                          pageSize: pageSlice.pageSize,
                          startOrdinal: pageSlice.startOrdinal,
                          endOrdinal: pageSlice.endOrdinal,
                          onPageSelected: (int page) =>
                              setState(() => _pageIndex = page),
                          onPageSizeChanged: (int size) => setState(() {
                            _pageSize = size;
                            _pageIndex = 0;
                          }),
                        );
                      }
                      final PersonModel person = pageSlice.items[index];
                      final PersonBalanceSummary? balance = summary
                          .summaryForPerson(person.id);
                      return _PersonManagementCard(
                        person: person,
                        balance: balance,
                        currency: data.currency,
                        onOpenDetails: () =>
                            context.push('/splits/person/${person.id}'),
                        onEdit: () => _openPersonForm(person),
                        onDeleteOrArchive: person.isActive
                            ? () => _handleDeleteOrArchive(person)
                            : () async {
                                await ref
                                    .read(expenseDataProvider.notifier)
                                    .restorePerson(person.id);
                                if (context.mounted) {
                                  AppFeedback.showSuccess(
                                    context,
                                    '${person.name} restored',
                                  );
                                }
                              },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _PersonManagementCard extends StatelessWidget {
  const _PersonManagementCard({
    required this.person,
    required this.balance,
    required this.currency,
    required this.onOpenDetails,
    required this.onEdit,
    required this.onDeleteOrArchive,
  });

  final PersonModel person;
  final PersonBalanceSummary? balance;
  final String currency;
  final VoidCallback onOpenDetails;
  final VoidCallback onEdit;
  final VoidCallback onDeleteOrArchive;

  @override
  Widget build(BuildContext context) {
    final int theyOwe = balance?.theyOweYouMinor ?? 0;
    final int youOwe = balance?.youOweThemMinor ?? 0;
    final int net = theyOwe - youOwe;
    final String initial = person.name.trim().isEmpty
        ? '?'
        : person.name.trim().characters.first.toUpperCase();

    final String netLabel = net > 0
        ? 'Net: Owes you ${formatMoney(net, currency: currency)}'
        : net < 0
        ? 'Net: You owe ${formatMoney(-net, currency: currency)}'
        : 'Net: Settled';
    final AppThemeColors colors = context.appColors;
    final Color netColor = net > 0
        ? colors.income
        : net < 0
        ? colors.brandStart
        : colors.textSecondary;

    return SurfaceCard(
      onTap: onOpenDetails,
      padding: const EdgeInsets.all(AppSpacing.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 20,
                backgroundColor: colors.orangePillSurface,
                child: Text(
                  initial,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colors.orangePillText,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            person.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (!person.isActive) ...<Widget>[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.mutedSurface,
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                              border: Border.all(color: colors.border),
                            ),
                            child: Text(
                              'Archived',
                              style: TextStyle(
                                fontSize: 10,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (person.notes.isNotEmpty)
                      Text(
                        person.notes,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colors.textSecondary),
                      ),
                  ],
                ),
              ),
              IconButton(
                key: Key('edit-person-${person.id}'),
                tooltip: 'Edit person',
                onPressed: onEdit,
                icon: const Icon(AppIcons.edit, size: 20),
              ),
              IconButton(
                key: Key('delete-person-${person.id}'),
                tooltip: person.isActive ? 'Delete or archive' : 'Restore',
                onPressed: onDeleteOrArchive,
                icon: Icon(
                  person.isActive ? AppIcons.delete : AppIcons.restore,
                  size: 20,
                  color: person.isActive ? colors.brandStart : colors.income,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.x2),
          Wrap(
            spacing: AppSpacing.x3,
            runSpacing: AppSpacing.x1,
            children: <Widget>[
              Text(
                'Owes you: ${formatMoney(theyOwe, currency: currency)}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.textSecondary),
              ),
              Text(
                'You owe: ${formatMoney(youOwe, currency: currency)}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.textSecondary),
              ),
              Text(
                netLabel,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: netColor, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
