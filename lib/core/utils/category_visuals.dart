import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

class CategoryVisual {
  const CategoryVisual({
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
}

/// Deterministic category icon and warm palette mapping. Icons and colours are
/// never persisted in Google Sheets.
abstract final class CategoryVisuals {
  static const List<(Color bg, Color fg)> _warmExpensePalette =
      <(Color, Color)>[
        (AppColors.orangePillSurface, AppColors.orangePillText),
        (AppColors.amberPillSurface, AppColors.amberPillText),
        (Color(0xFFFFEAE5), Color(0xFFB3260F)),
        (Color(0xFFFFF0DB), Color(0xFFB45309)),
        (Color(0xFFFCE7F3), Color(0xFF9D174D)),
        (Color(0xFFFEF3C7), Color(0xFF92400E)),
        (Color(0xFFF3E8FF), Color(0xFF7E22CE)),
      ];

  static const List<(Color bg, Color fg)> _incomePalette = <(Color, Color)>[
    (AppColors.incomeSurface, AppColors.income),
    (Color(0xFFDCFCE7), Color(0xFF15803D)),
    (Color(0xFFCCFBF1), Color(0xFF0F766E)),
    (Color(0xFFE0F2FE), Color(0xFF0369A1)),
  ];

  static const Map<String, IconData> selectableIcons = <String, IconData>{
    'restaurant': Icons.restaurant_rounded,
    'groceries': Icons.local_grocery_store_rounded,
    'transport': Icons.directions_car_rounded,
    'shopping': Icons.shopping_bag_rounded,
    'bills': Icons.receipt_long_rounded,
    'rent': Icons.home_rounded,
    'health': Icons.local_hospital_outlined,
    'education': Icons.school_outlined,
    'entertainment': Icons.movie_outlined,
    'travel': Icons.flight_takeoff_rounded,
    'personal': Icons.spa_outlined,
    'fuel': Icons.local_gas_station_rounded,
    'gifts': Icons.card_giftcard_rounded,
    'fitness': Icons.fitness_center_rounded,
    'electronics': Icons.devices_outlined,
    'insurance': Icons.verified_user_outlined,
    'pets': Icons.pets_rounded,
    'donations': Icons.volunteer_activism_outlined,
    'maintenance': Icons.build_outlined,
    'subscriptions': Icons.autorenew_rounded,
    'taxes': Icons.account_balance_outlined,
    'family': Icons.family_restroom_rounded,
    'income': Icons.south_west_rounded,
    'other': Icons.category_outlined,
  };

  static const List<(Color bg, Color fg)> paletteOptions = <(Color, Color)>[
    ..._warmExpensePalette,
    ..._incomePalette,
  ];

  static final Map<String, String> _customIconKeysByCategoryId =
      <String, String>{};
  static final Map<String, int> _customColorIndexByCategoryId = <String, int>{};

  static void setCustomIconKey(String categoryId, String iconKey) {
    final String cleanId = categoryId.trim();
    if (cleanId.isNotEmpty && selectableIcons.containsKey(iconKey)) {
      _customIconKeysByCategoryId[cleanId] = iconKey;
    }
  }

  static void setCustomColorIndex(String categoryId, int index) {
    final String cleanId = categoryId.trim();
    if (cleanId.isNotEmpty && index >= 0 && index < paletteOptions.length) {
      _customColorIndexByCategoryId[cleanId] = index;
    }
  }

  static void hydrateCustomIconKeys(Map<String, String> map) {
    _customIconKeysByCategoryId
      ..clear()
      ..addAll(map);
  }

  static void hydrateCustomColorIndices(Map<String, int> map) {
    _customColorIndexByCategoryId
      ..clear()
      ..addAll(map);
  }

  static String? customIconKeyFor(String categoryId) =>
      _customIconKeysByCategoryId[categoryId.trim()];

  static int? customColorIndexFor(String categoryId) =>
      _customColorIndexByCategoryId[categoryId.trim()];

  static const Map<String, IconData> _defaultIcons = <String, IconData>{
    'food': Icons.restaurant_rounded,
    'food & dining': Icons.restaurant_rounded,
    'tea / coffee': Icons.local_cafe_rounded,
    'tea-coffee': Icons.local_cafe_rounded,
    'fruits': Icons.eco_rounded,
    'groceries': Icons.local_grocery_store_rounded,
    'transport': Icons.directions_car_rounded,
    'transportation': Icons.directions_car_rounded,
    'shopping': Icons.shopping_bag_rounded,
    'home': Icons.home_rounded,
    'rent': Icons.home_rounded,
    'bills & utilities': Icons.receipt_long_rounded,
    'healthcare': Icons.local_hospital_outlined,
    'health & medical': Icons.local_hospital_outlined,
    'education': Icons.school_outlined,
    'entertainment': Icons.movie_outlined,
    'travel': Icons.flight_takeoff_rounded,
    'personal care': Icons.spa_outlined,
    'fuel': Icons.local_gas_station_rounded,
    'gifts': Icons.card_giftcard_rounded,
    'fitness': Icons.fitness_center_rounded,
    'electronics': Icons.devices_outlined,
    'insurance': Icons.verified_user_outlined,
    'pets': Icons.pets_rounded,
    'donations': Icons.volunteer_activism_outlined,
    'maintenance': Icons.build_outlined,
    'subscriptions': Icons.autorenew_rounded,
    'taxes': Icons.account_balance_outlined,
    'family expenses': Icons.family_restroom_rounded,
    'other miscellaneous expenses': Icons.category_rounded,
    'salary': Icons.account_balance_wallet_rounded,
    'freelancing': Icons.laptop_mac_rounded,
    'freelance': Icons.laptop_mac_rounded,
    'business': Icons.storefront_rounded,
    'investments': Icons.trending_up_rounded,
    'other income': Icons.add_card_rounded,
    'other-income': Icons.add_card_rounded,
    'other': Icons.category_rounded,
  };

  static const Map<String, (Color bg, Color fg)> _defaultColors =
      <String, (Color, Color)>{
        'food': (AppColors.orangePillSurface, AppColors.orangePillText),
        'food & dining': (
          AppColors.orangePillSurface,
          AppColors.orangePillText,
        ),
        'tea / coffee': (AppColors.amberPillSurface, AppColors.amberPillText),
        'tea-coffee': (AppColors.amberPillSurface, AppColors.amberPillText),
        'fruits': (Color(0xFFE7F6EE), Color(0xFF15803D)),
        'transport': (AppColors.timeChipSurface, AppColors.timeChipText),
        'shopping': (Color(0xFFF3E8FF), Color(0xFF7E22CE)),
        'home': (Color(0xFFFFEAE5), Color(0xFFB3260F)),
        'salary': (AppColors.incomeSurface, AppColors.income),
        'freelancing': (Color(0xFFDCFCE7), Color(0xFF15803D)),
        'freelance': (Color(0xFFDCFCE7), Color(0xFF15803D)),
        'business': (Color(0xFFCCFBF1), Color(0xFF0F766E)),
        'other income': (Color(0xFFE0F2FE), Color(0xFF0369A1)),
        'other-income': (Color(0xFFE0F2FE), Color(0xFF0369A1)),
      };

  static CategoryVisual forCategory({
    required String name,
    required String type,
    String id = '',
  }) {
    final String normalizedName = name.trim().toLowerCase();
    final String normalizedId = id.trim().toLowerCase();
    final bool isIncome = type.trim().toLowerCase() == 'income';

    final IconData? overriddenIcon =
        selectableIcons[_customIconKeysByCategoryId[id.trim()]];
    final IconData icon =
        overriddenIcon ??
        _defaultIcons[normalizedName] ??
        _defaultIcons[normalizedId] ??
        (isIncome ? Icons.south_west_rounded : Icons.label_outline_rounded);

    final int? customColorIdx = _customColorIndexByCategoryId[id.trim()];
    if (customColorIdx != null &&
        customColorIdx >= 0 &&
        customColorIdx < paletteOptions.length) {
      final (Color bg, Color fg) chosen = paletteOptions[customColorIdx];
      return CategoryVisual(
        icon: icon,
        background: chosen.$1,
        foreground: chosen.$2,
      );
    }

    final (Color bg, Color fg)? explicitColor =
        _defaultColors[normalizedName] ?? _defaultColors[normalizedId];
    if (explicitColor != null) {
      return CategoryVisual(
        icon: icon,
        background: explicitColor.$1,
        foreground: explicitColor.$2,
      );
    }

    final int hash = stableHash(
      normalizedName.isNotEmpty ? normalizedName : normalizedId,
    );
    final List<(Color, Color)> pool = isIncome
        ? _incomePalette
        : _warmExpensePalette;
    final (Color bg, Color fg) chosen = pool[hash % pool.length];
    return CategoryVisual(
      icon: icon,
      background: chosen.$1,
      foreground: chosen.$2,
    );
  }

  /// Stable FNV-1a 32-bit hash so custom category colors stay deterministic
  /// across app restarts and platforms.
  static int stableHash(String input) {
    int hash = 0x811c9dc5;
    for (final int codeUnit in input.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}
