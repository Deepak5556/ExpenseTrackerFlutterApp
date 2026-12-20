import '../../models/category_model.dart';

class CuratedCategorySuggestion {
  const CuratedCategorySuggestion({
    required this.id,
    required this.name,
    required this.isPrimary,
    this.aliases = const <String>[],
  });

  final String id;
  final String name;
  final bool isPrimary;
  final List<String> aliases;

  bool matches(CategoryModel cat) {
    final String lowerName = cat.name.trim().toLowerCase();
    final String lowerId = cat.id.trim().toLowerCase();
    if (lowerName == name.toLowerCase() || lowerId == id.toLowerCase()) {
      return true;
    }
    return aliases.any((String a) => lowerName == a || lowerId == a);
  }
}

class OrganizedExpenseCategories {
  const OrganizedExpenseCategories({
    required this.primary,
    required this.otherExisting,
    required this.otherSuggestions,
  });

  /// Primary active categories shown immediately in the main selector.
  final List<CategoryModel> primary;

  /// Existing active categories that belong in the expandable "Other" section.
  final List<CategoryModel> otherExisting;

  /// Curated additional categories not yet present in the user's sheet.
  final List<CuratedCategorySuggestion> otherSuggestions;

  bool get hasOtherOptions =>
      otherExisting.isNotEmpty || otherSuggestions.isNotEmpty;
}

/// Organizes expense categories into 12 frequently used primary items and an
/// expandable "Other" group without duplicating existing user categories.
abstract final class CategoryOrganizer {
  static const List<CuratedCategorySuggestion> primarySuggestions =
      <CuratedCategorySuggestion>[
        CuratedCategorySuggestion(
          id: 'cat-food',
          name: 'Food & Dining',
          isPrimary: true,
          aliases: <String>['food', 'food & dining', 'dining'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-groceries',
          name: 'Groceries',
          isPrimary: true,
          aliases: <String>['groceries', 'grocery'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-transport',
          name: 'Transportation',
          isPrimary: true,
          aliases: <String>['transport', 'transportation', 'commute'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-shopping',
          name: 'Shopping',
          isPrimary: true,
          aliases: <String>['shopping'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-bills',
          name: 'Bills & Utilities',
          isPrimary: true,
          aliases: <String>['bills', 'bills & utilities', 'utilities'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-rent',
          name: 'Rent',
          isPrimary: true,
          aliases: <String>['rent', 'home', 'housing'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-health',
          name: 'Healthcare',
          isPrimary: true,
          aliases: <String>['healthcare', 'health & medical', 'medical'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-education',
          name: 'Education',
          isPrimary: true,
          aliases: <String>['education', 'learning'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-entertainment',
          name: 'Entertainment',
          isPrimary: true,
          aliases: <String>['entertainment'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-travel',
          name: 'Travel',
          isPrimary: true,
          aliases: <String>['travel'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-personal-care',
          name: 'Personal Care',
          isPrimary: true,
          aliases: <String>['personal care'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-fuel',
          name: 'Fuel',
          isPrimary: true,
          aliases: <String>['fuel', 'petrol', 'diesel'],
        ),
      ];

  static const List<CuratedCategorySuggestion> otherCuratedSuggestions =
      <CuratedCategorySuggestion>[
        CuratedCategorySuggestion(id: 'cat-gifts', name: 'Gifts', isPrimary: false),
        CuratedCategorySuggestion(id: 'cat-fitness', name: 'Fitness', isPrimary: false),
        CuratedCategorySuggestion(
          id: 'cat-electronics',
          name: 'Electronics',
          isPrimary: false,
        ),
        CuratedCategorySuggestion(
          id: 'cat-insurance',
          name: 'Insurance',
          isPrimary: false,
        ),
        CuratedCategorySuggestion(
          id: 'cat-investments',
          name: 'Investments',
          isPrimary: false,
        ),
        CuratedCategorySuggestion(id: 'cat-pets', name: 'Pets', isPrimary: false),
        CuratedCategorySuggestion(
          id: 'cat-donations',
          name: 'Donations',
          isPrimary: false,
        ),
        CuratedCategorySuggestion(
          id: 'cat-maintenance',
          name: 'Maintenance',
          isPrimary: false,
        ),
        CuratedCategorySuggestion(
          id: 'cat-subscriptions',
          name: 'Subscriptions',
          isPrimary: false,
        ),
        CuratedCategorySuggestion(id: 'cat-taxes', name: 'Taxes', isPrimary: false),
        CuratedCategorySuggestion(
          id: 'cat-family',
          name: 'Family Expenses',
          isPrimary: false,
          aliases: <String>['family', 'family expenses'],
        ),
        CuratedCategorySuggestion(
          id: 'cat-other',
          name: 'Other Miscellaneous Expenses',
          isPrimary: false,
          aliases: <String>[
            'other',
            'other miscellaneous expenses',
            'miscellaneous',
          ],
        ),
      ];

  static OrganizedExpenseCategories partitionExpenseCategories(
    List<CategoryModel> activeExpenseCategories,
  ) {
    final Set<String> seenIds = <String>{};
    final List<CategoryModel> deduplicated = <CategoryModel>[
      for (final CategoryModel cat in activeExpenseCategories)
        if (cat.type.toLowerCase() == 'expense' &&
            cat.isActive &&
            seenIds.add(cat.id))
          cat,
    ];

    final List<CategoryModel> primary = <CategoryModel>[];
    final Set<String> matchedIds = <String>{};

    // Order primary categories consistently in curated primary priority order.
    for (final CuratedCategorySuggestion spec in primarySuggestions) {
      for (final CategoryModel cat in deduplicated) {
        if (!matchedIds.contains(cat.id) && spec.matches(cat)) {
          primary.add(cat);
          matchedIds.add(cat.id);
        }
      }
    }

    final List<CategoryModel> otherExisting = <CategoryModel>[
      for (final CategoryModel cat in deduplicated)
        if (!matchedIds.contains(cat.id)) cat,
    ];

    // If a workbook has zero primary matches (e.g. minimal custom test list),
    // promote existing items directly into primary so main dropdown isn't empty.
    if (primary.isEmpty && otherExisting.isNotEmpty) {
      primary.addAll(otherExisting);
      otherExisting.clear();
    }

    final Set<String> existingNamesLower = deduplicated
        .map((CategoryModel c) => c.name.trim().toLowerCase())
        .toSet();
    final Set<String> existingIdsLower = deduplicated
        .map((CategoryModel c) => c.id.trim().toLowerCase())
        .toSet();

    final List<CuratedCategorySuggestion> unaddedOther =
        <CuratedCategorySuggestion>[
          for (final CuratedCategorySuggestion suggestion
              in otherCuratedSuggestions)
            if (!existingNamesLower.contains(suggestion.name.toLowerCase()) &&
                !existingIdsLower.contains(suggestion.id.toLowerCase()) &&
                !suggestion.aliases.any(
                  (String a) =>
                      existingNamesLower.contains(a) ||
                      existingIdsLower.contains(a),
                ))
              suggestion,
        ];

    return OrganizedExpenseCategories(
      primary: primary,
      otherExisting: otherExisting,
      otherSuggestions: unaddedOther,
    );
  }
}
