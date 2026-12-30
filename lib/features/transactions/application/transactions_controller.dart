import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error_handler.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/errors/conflict_failure.dart';
import '../../../core/utils/transaction_deduplicator.dart';
import '../../../models/category_model.dart';
import '../../../models/expense_transaction.dart' show sheetRowVersion;
import '../../../models/transaction_model.dart';
import '../../../models/user_settings_model.dart';
import '../../../repositories/category_repository.dart';
import '../../../repositories/expense_repository_v4.dart';
import '../../../repositories/settings_repository.dart';
import '../../../repositories/sheets_repositories.dart';
import '../../../services/connectivity_service.dart';
import '../../data/expense_data_provider.dart';

sealed class TransactionMutationResult {
  const TransactionMutationResult();
}

final class MutationSuccess extends TransactionMutationResult {
  const MutationSuccess(this.item);
  final TransactionModel item;
}

final class MutationQueuedOffline extends TransactionMutationResult {
  const MutationQueuedOffline(this.item);
  final TransactionModel item;
}

final class MutationConflict extends TransactionMutationResult {
  const MutationConflict({required this.attempted, required this.current});
  final TransactionModel attempted;
  final TransactionModel current;
}

final class MutationFailure extends TransactionMutationResult {
  const MutationFailure(this.error, {this.message});
  final Object error;
  final String? message;
}

final Provider<ExpenseRepositoryV4> v4ExpenseRepositoryProvider =
    sheetsExpenseRepositoryProvider;

final AsyncNotifierProvider<TransactionsController, List<TransactionModel>>
transactionsControllerProvider =
    AsyncNotifierProvider<TransactionsController, List<TransactionModel>>(
      TransactionsController.new,
    );

class TransactionsController extends AsyncNotifier<List<TransactionModel>> {
  late ExpenseRepositoryV4 _repository;

  @override
  Future<List<TransactionModel>> build() async {
    _repository = ref.watch(sheetsExpenseRepositoryProvider);
    final bool isConnected = ref.watch(
      expenseDataProvider.select((ExpenseDataState s) => s.isConnected),
    );
    if (!isConnected &&
        ref.read(expenseRepositoryProvider).spreadsheetId == null) {
      try {
        final sheetResult = await _repository.readAll();
        return deduplicateTransactionModels(sheetResult.transactions);
      } catch (_) {
        return const <TransactionModel>[];
      }
    }
    try {
      if (ref.read(expenseRepositoryProvider).spreadsheetId == null) {
        await ref.read(expenseRepositoryProvider).loadConnectionId();
      }
      final sheetResult = await _repository.readAll();
      return deduplicateTransactionModels(sheetResult.transactions);
    } catch (_) {
      return const <TransactionModel>[];
    }
  }

  Future<TransactionMutationResult> add(TransactionModel item) async {
    try {
      await _repository.append(item);
      final TransactionModel versioned = item.copyWith(
        updatedAt: sheetRowVersion(item.toSheetRow()),
      );
      final List<TransactionModel> currentList =
          state.value ?? const <TransactionModel>[];
      state = AsyncData<List<TransactionModel>>(
        upsertTransactionModel(currentList, versioned),
      );
      ref.read(expenseDataProvider.notifier).syncExternalTransaction(versioned);
      ref.read(connectivityServiceProvider.notifier).reportOnline();
      return MutationSuccess(versioned);
    } catch (error) {
      final AppFailure mapped = mapGoogleFailure(error);
      final AppUserError friendly = AppErrorHandler.fromFailure(
        mapped,
        isSyncContext: true,
      );
      if (mapped.kind == AppFailureKind.network ||
          mapped.kind == AppFailureKind.timeout) {
        final List<TransactionModel> currentList =
            state.value ?? const <TransactionModel>[];
        state = AsyncData<List<TransactionModel>>(
          upsertTransactionModel(currentList, item),
        );
        await ref
            .read(expenseDataProvider.notifier)
            .queueOfflineTransaction(item, isEdit: false);
        ref.read(connectivityServiceProvider.notifier).reportOffline();
        return MutationQueuedOffline(item);
      }
      return MutationFailure(error, message: friendly.message);
    }
  }

  Future<TransactionMutationResult> edit(
    TransactionModel item, {
    bool force = false,
  }) async {
    try {
      final TransactionModel payload = force
          ? item.copyWith(updatedAt: '')
          : item;
      final TransactionModel toUpdate;
      if (_repository case final SheetsExpenseRepository sheetsRepo) {
        toUpdate = await sheetsRepo.updateAndReturn(payload);
      } else {
        final TransactionModel candidate = force
            ? item.copyWith(updatedAt: DateTime.now().toUtc().toIso8601String())
            : item;
        await _repository.update(candidate);
        toUpdate = candidate.copyWith(
          updatedAt: sheetRowVersion(candidate.toSheetRow()),
        );
      }
      final List<TransactionModel> currentList =
          state.value ?? const <TransactionModel>[];
      state = AsyncData<List<TransactionModel>>(
        upsertTransactionModel(currentList, toUpdate),
      );
      ref
          .read(expenseDataProvider.notifier)
          .syncExternalTransaction(toUpdate, isEdit: true);
      ref.read(connectivityServiceProvider.notifier).reportOnline();
      return MutationSuccess(toUpdate);
    } on ConflictFailure catch (conflict) {
      return MutationConflict(attempted: item, current: conflict.current);
    } catch (error) {
      final AppFailure mapped = mapGoogleFailure(error);
      final AppUserError friendly = AppErrorHandler.fromFailure(
        mapped,
        isSyncContext: true,
      );
      if (!force &&
          (mapped.kind == AppFailureKind.network ||
              mapped.kind == AppFailureKind.timeout)) {
        final List<TransactionModel> currentList =
            state.value ?? const <TransactionModel>[];
        state = AsyncData<List<TransactionModel>>(
          upsertTransactionModel(currentList, item),
        );
        await ref
            .read(expenseDataProvider.notifier)
            .queueOfflineTransaction(item, isEdit: true);
        ref.read(connectivityServiceProvider.notifier).reportOffline();
        return MutationQueuedOffline(item);
      }
      return MutationFailure(error, message: friendly.message);
    }
  }

  Future<TransactionMutationResult> delete(TransactionModel item) async {
    try {
      await _repository.delete(item);
      final List<TransactionModel> currentList =
          state.value ?? const <TransactionModel>[];
      final List<TransactionModel> updatedList = currentList
          .where(
            (TransactionModel tx) => tx.transactionId != item.transactionId,
          )
          .toList();
      state = AsyncData<List<TransactionModel>>(updatedList);
      ref
          .read(expenseDataProvider.notifier)
          .syncExternalTransactionDeleted(item.transactionId);
      ref.read(connectivityServiceProvider.notifier).reportOnline();
      return MutationSuccess(item);
    } on ConflictFailure catch (conflict) {
      return MutationConflict(attempted: item, current: conflict.current);
    } catch (error) {
      final AppFailure mapped = mapGoogleFailure(error);
      final AppUserError friendly = AppErrorHandler.fromFailure(
        mapped,
        isSyncContext: true,
      );
      if (mapped.kind == AppFailureKind.network ||
          mapped.kind == AppFailureKind.timeout) {
        ref.read(connectivityServiceProvider.notifier).reportOffline();
      }
      return MutationFailure(error, message: friendly.message);
    }
  }

  Future<void> refresh() async {
    state = const AsyncLoading<List<TransactionModel>>();
    state = await AsyncValue.guard(() async {
      final sheetResult = await _repository.readAll();
      return deduplicateTransactionModels(sheetResult.transactions);
    });
  }
}

final FutureProvider<UserSettingsModel> userSettingsProvider =
    FutureProvider<UserSettingsModel>((Ref ref) async {
      final SettingsRepository repo = ref.watch(settingsRepositoryProvider);
      try {
        return await repo.readSettings();
      } catch (_) {
        return const UserSettingsModel();
      }
    });

final NotifierProvider<SelectedMonthNotifier, String> selectedMonthProvider =
    NotifierProvider<SelectedMonthNotifier, String>(SelectedMonthNotifier.new);

class SelectedMonthNotifier extends Notifier<String> {
  @override
  String build() {
    final UserSettingsModel? settings = ref.watch(userSettingsProvider).value;
    if (settings != null && settings.defaultMonth.trim().isNotEmpty) {
      return settings.defaultMonth.trim();
    }
    final DateTime now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  void setMonth(String month) => state = month;
}

final AsyncNotifierProvider<CategoriesController, List<CategoryModel>>
categoriesListProvider =
    AsyncNotifierProvider<CategoriesController, List<CategoryModel>>(
      CategoriesController.new,
    );

class CategoriesController extends AsyncNotifier<List<CategoryModel>> {
  late CategoryRepository _repo;

  @override
  Future<List<CategoryModel>> build() async {
    _repo = ref.watch(categoryRepositoryProvider);
    final bool isConnected = ref.watch(
      expenseDataProvider.select((ExpenseDataState s) => s.isConnected),
    );
    if (isConnected &&
        ref.read(expenseRepositoryProvider).spreadsheetId == null) {
      await ref.read(expenseRepositoryProvider).loadConnectionId();
    }
    try {
      final List<CategoryModel> list = await _repo.readCategories();
      return list;
    } catch (error) {
      if (!isConnected) {
        return defaultCategories;
      }
      rethrow;
    }
  }

  Future<void> addCategory(CategoryModel category) async {
    final List<CategoryModel> current = state.value ?? const <CategoryModel>[];
    final bool duplicate = current.any(
      (CategoryModel c) =>
          c.type == category.type &&
          c.name.trim().toLowerCase() == category.name.trim().toLowerCase(),
    );
    if (duplicate) {
      throw StateError(
        'A ${category.type} category named "${category.name}" already exists.',
      );
    }
    final List<CategoryModel> updated = <CategoryModel>[...current, category];
    await _repo.saveCategories(updated);
    state = AsyncData<List<CategoryModel>>(updated);
    ref.read(expenseDataProvider.notifier).syncExternalCategoryAdded(category);
  }

  static const List<CategoryModel> defaultCategories = <CategoryModel>[
    CategoryModel(id: 'cat-food', name: 'Food & Dining', type: 'expense'),
    CategoryModel(id: 'cat-groceries', name: 'Groceries', type: 'expense'),
    CategoryModel(id: 'cat-transport', name: 'Transport', type: 'expense'),
    CategoryModel(id: 'cat-shopping', name: 'Shopping', type: 'expense'),
    CategoryModel(id: 'cat-bills', name: 'Bills & Utilities', type: 'expense'),
    CategoryModel(
      id: 'cat-entertainment',
      name: 'Entertainment',
      type: 'expense',
    ),
    CategoryModel(id: 'cat-health', name: 'Health & Medical', type: 'expense'),
    CategoryModel(id: 'cat-salary', name: 'Salary', type: 'income'),
    CategoryModel(id: 'cat-freelance', name: 'Freelancing', type: 'income'),
    CategoryModel(id: 'cat-business', name: 'Business', type: 'income'),
    CategoryModel(id: 'cat-other-income', name: 'Other income', type: 'income'),
    CategoryModel(id: 'cat-other', name: 'Other', type: 'expense'),
  ];
}
