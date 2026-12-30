import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_error_handler.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/utils/app_feedback.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_error_widgets.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../../features/data/expense_data_provider.dart';

class SalaryScreen extends ConsumerStatefulWidget {
  const SalaryScreen({super.key});
  @override
  ConsumerState<SalaryScreen> createState() => _SalaryScreenState();
}

class _SalaryScreenState extends ConsumerState<SalaryScreen> {
  final TextEditingController _salaryController = TextEditingController();
  final TextEditingController _displayNameController = TextEditingController();
  String _selectedCurrency = 'INR';
  bool _loadedFromSheet = false;
  String _baselineSalaryText = '';
  String _baselineDisplayName = '';
  String _baselineCurrency = 'INR';

  bool get _isDirty =>
      _loadedFromSheet &&
      (_salaryController.text != _baselineSalaryText ||
          _displayNameController.text != _baselineDisplayName ||
          _selectedCurrency != _baselineCurrency);

  @override
  void initState() {
    super.initState();
    _salaryController.addListener(_onTextEdited);
    _displayNameController.addListener(_onTextEdited);
  }

  void _onTextEdited() {
    if (_loadedFromSheet && mounted) {
      setState(() {});
    }
  }

  void _resetBaselineValues() {
    if (!mounted) return;
    setState(() {
      _salaryController.text = _baselineSalaryText;
      _displayNameController.text = _baselineDisplayName;
      _selectedCurrency = _baselineCurrency;
    });
  }

  @override
  void dispose() {
    _salaryController.dispose();
    _displayNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    if (!_loadedFromSheet && data.isConnected && !data.loading) {
      _loadedFromSheet = true;
      if (data.salaryMinor > 0) {
        _salaryController.text = (data.salaryMinor / 100).toStringAsFixed(
          data.salaryMinor % 100 == 0 ? 0 : 2,
        );
      }
      _displayNameController.text = data.displayName;
      _selectedCurrency = supportedCurrencies.containsKey(data.currency)
          ? data.currency
          : 'INR';
      _baselineSalaryText = _salaryController.text;
      _baselineDisplayName = _displayNameController.text;
      _baselineCurrency = _selectedCurrency;
    }

    final DateTime now = DateTime.now();
    final String activeSetupMonth = data.setupMonth.isNotEmpty
        ? data.setupMonth
        : '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';

    return UnsavedChangesScope(
      isDirty: _isDirty,
      onSave: () => _save(activeSetupMonth),
      onDiscard: _resetBaselineValues,
      child: Scaffold(
        backgroundColor: context.appColors.pageBackground,
        appBar: AppBar(title: const Text('Monthly salary')),
        body: ResponsiveListView(
          children: <Widget>[
            if (!data.isConnected)
              SurfaceCard(
                child: EmptyState(
                  icon: Icons.payments_outlined,
                  title: 'Connect your spreadsheet',
                  message: 'Your salary, currency and display name are stored in the Settings worksheet.',
                  actionLabel: 'Connect spreadsheet',
                  onAction: () => context.push('/connect-spreadsheet'),
                ),
              )
            else
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SectionHeader(
                      title: 'Salary, currency & profile',
                      subtitle:
                          'Monthly salary applies from your setup month ($activeSetupMonth) onward.',
                      leading: Icon(
                        Icons.payments_outlined,
                        color: context.appColors.brandStart,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.x4),
                    TextFormField(
                      key: const Key('salary-amount-field'),
                      controller: _salaryController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: FormValidators.amountInputFormatters(),
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'Monthly salary',
                        helperText:
                            'Applies from $activeSetupMonth onward unless a Salary income entry overrides the month.',
                        helperMaxLines: 2,
                        prefixText: '${currencySymbol(_selectedCurrency)} ',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.x3),
                    DropdownButtonFormField<String>(
                      key: const Key('settings-currency-dropdown'),
                      initialValue: _selectedCurrency,
                      decoration: const InputDecoration(
                        labelText: 'Display currency',
                        helperText: 'Display formatting only — existing recorded amounts are not converted.',
                        helperMaxLines: 2,
                        prefixIcon: Icon(Icons.currency_exchange_rounded),
                      ),
                      items: <DropdownMenuItem<String>>[
                        for (final MapEntry<String, String> entry
                            in supportedCurrencies.entries)
                          DropdownMenuItem<String>(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      onChanged: data.saving
                          ? null
                          : (String? value) {
                              if (value != null) {
                                setState(() => _selectedCurrency = value);
                              }
                            },
                    ),
                    const SizedBox(height: AppSpacing.x3),
                    TextFormField(
                      key: const Key('settings-display-name-field'),
                      controller: _displayNameController,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Display name',
                        prefixIcon: Icon(Icons.badge_outlined),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.x2),
                    if (data.salaryMinor > 0)
                      Text(
                        'Current salary · ${formatMoney(data.salaryMinor, currency: data.currency)}',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: context.appColors.textSecondary),
                      ),
                    const SizedBox(height: AppSpacing.x4),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const Key('salary-save-btn'),
                        onPressed: data.saving
                            ? null
                            : () => _save(activeSetupMonth),
                        icon: data.saving
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.save_outlined),
                        label: Text(data.saving ? 'Saving…' : 'Save settings'),
                      ),
                    ),
                    if (data.error != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.x2),
                      ErrorMessageWidget(
                        error: data.failure != null
                            ? AppErrorHandler.fromFailure(
                                data.failure!,
                                isSyncContext: true,
                              )
                            : AppErrorHandler.from(
                                data.error!,
                                isSyncContext: true,
                              ),
                        onRetry: () => _save(activeSetupMonth),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<bool> _save(String activeSetupMonth) async {
    final String? validationError = FormValidators.validateSalary(
      _salaryController.text,
    );
    final int? amount = FormValidators.parseAmountMinor(_salaryController.text);
    if (validationError != null || amount == null || amount < 0) {
      AppFeedback.showError(
        context,
        validationError ?? 'Enter a valid salary amount.',
      );
      return false;
    }
    final String rawDisplayName = _displayNameController.text;
    final String trimmedDisplayName = rawDisplayName.trim();
    if (rawDisplayName.isNotEmpty && trimmedDisplayName.isEmpty) {
      AppFeedback.showError(context, 'Profile name cannot be only spaces.');
      return false;
    }
    try {
      await ref
          .read(expenseDataProvider.notifier)
          .updateUserSettings(
            salaryMinor: amount,
            setupMonth: activeSetupMonth,
            currency: _selectedCurrency,
            displayName: trimmedDisplayName.isEmpty ? null : trimmedDisplayName,
          );
      if (mounted) {
        setState(() {
          _baselineSalaryText = _salaryController.text;
          _baselineDisplayName = _displayNameController.text;
          _baselineCurrency = _selectedCurrency;
        });
        AppFeedback.showSuccess(
          context,
          'Salary, currency, and display name saved to Google Sheets.',
        );
      }
      return true;
    } catch (_) {
      // The form remains editable so the user can retry.
      return false;
    }
  }
}
