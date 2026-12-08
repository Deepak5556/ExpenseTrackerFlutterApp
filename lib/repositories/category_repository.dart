import '../models/category_model.dart';

/// Validates category uniqueness within a transaction type using trimmed,
/// case-insensitive name matching.
String? validateCategoryName({
  required String name,
  required String type,
  required Iterable<CategoryModel> existing,
  String? excludeCategoryId,
}) {
  final String normalized = name.trim().toLowerCase();
  if (normalized.isEmpty) {
    return 'Category name is required.';
  }
  final String normalizedType = type.trim().toLowerCase();
  final bool duplicate = existing.any(
    (CategoryModel item) =>
        item.id != excludeCategoryId &&
        item.type.trim().toLowerCase() == normalizedType &&
        item.name.trim().toLowerCase() == normalized,
  );
  if (duplicate) {
    return 'A ${type.toLowerCase()} category named "${name.trim()}" already exists.';
  }
  return null;
}

abstract interface class CategoryRepository {
  Future<List<CategoryModel>> readCategories();
  Future<void> saveCategories(List<CategoryModel> categories);
  Future<CategoryModel> createCategory({
    required String name,
    required String type,
    int monthlyBudgetMinor = 0,
  });
  Future<CategoryModel> updateCategory(CategoryModel category);
  Future<CategoryModel> archiveCategory(
    String categoryId, {
    bool archived = true,
  });
  Future<void> deleteCategory(String categoryId);
  Future<int> reassignTransactionsCategory({
    required String fromCategoryId,
    required CategoryModel targetCategory,
    Map<String, String> expectedUpdatedAtByTxId = const <String, String>{},
    void Function(int processed, int total)? onProgress,
  });
}
