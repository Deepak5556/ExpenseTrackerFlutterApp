import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_palettes.dart';
import '../../core/theme/pdf_themes.dart';
import '../../core/storage/cache_manager.dart';
import '../authentication/auth_controller.dart';
import '../authentication/auth_state.dart';
import 'notification_settings_controller.dart';

@immutable
class AppearancePreferencesState {
  const AppearancePreferencesState({
    this.paletteId = AppPalettes.defaultPaletteId,
    this.themeMode = AppThemeModePreference.light,
    this.customPalette,
    this.pdfThemeId = PdfThemes.defaultId,
    this.loaded = false,
  });

  final String paletteId;
  final AppThemeModePreference themeMode;
  final CustomPaletteData? customPalette;
  final String pdfThemeId;
  final bool loaded;

  bool get hasCustomPalette => customPalette != null;
  bool get isUsingCustomPalette =>
      paletteId == AppPalettes.customPaletteId && customPalette != null;

  PdfThemeSpec get resolvedPdfTheme => PdfThemes.byId(pdfThemeId);

  ResolvedAppPalette resolvePalette(Brightness brightness) =>
      AppPalettes.resolve(
        paletteId: paletteId,
        brightness: brightness,
        customData: customPalette,
      );

  AppearancePreferencesState copyWith({
    String? paletteId,
    AppThemeModePreference? themeMode,
    CustomPaletteData? customPalette,
    bool clearCustomPalette = false,
    String? pdfThemeId,
    bool? loaded,
  }) => AppearancePreferencesState(
    paletteId: paletteId ?? this.paletteId,
    themeMode: themeMode ?? this.themeMode,
    customPalette: clearCustomPalette
        ? null
        : (customPalette ?? this.customPalette),
    pdfThemeId: pdfThemeId ?? this.pdfThemeId,
    loaded: loaded ?? this.loaded,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'paletteId': paletteId,
    'themeMode': themeMode.name,
    if (customPalette != null) 'customPalette': customPalette!.toJson(),
    'pdfThemeId': pdfThemeId,
  };

  static AppearancePreferencesState fromJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const AppearancePreferencesState(loaded: true);
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const AppearancePreferencesState(loaded: true);
      }
      final CustomPaletteData? custom = CustomPaletteData.fromJson(
        decoded['customPalette'],
      );
      String paletteId =
          (decoded['paletteId'] as String?) ?? AppPalettes.defaultPaletteId;
      if (paletteId == AppPalettes.customPaletteId && custom == null) {
        paletteId = AppPalettes.defaultPaletteId;
      } else if (paletteId != AppPalettes.customPaletteId &&
          !AppPalettes.predefined.any(
            (AppPaletteDefinition p) => p.id == paletteId,
          )) {
        paletteId = AppPalettes.defaultPaletteId;
      }

      final String modeRaw = (decoded['themeMode'] as String?) ?? '';
      final AppThemeModePreference themeMode =
          AppThemeModePreference.values
              .where((AppThemeModePreference m) => m.name == modeRaw)
              .firstOrNull ??
          AppThemeModePreference.light;

      final String pdfIdRaw =
          (decoded['pdfThemeId'] as String?) ?? PdfThemes.defaultId;
      final String pdfThemeId =
          PdfThemes.all.any((PdfThemeSpec t) => t.id == pdfIdRaw)
          ? pdfIdRaw
          : PdfThemes.defaultId;

      return AppearancePreferencesState(
        paletteId: paletteId,
        themeMode: themeMode,
        customPalette: custom,
        pdfThemeId: pdfThemeId,
        loaded: true,
      );
    } catch (_) {
      return const AppearancePreferencesState(loaded: true);
    }
  }
}

final NotifierProvider<
  AppearancePreferencesController,
  AppearancePreferencesState
>
appearancePreferencesProvider =
    NotifierProvider<
      AppearancePreferencesController,
      AppearancePreferencesState
    >(AppearancePreferencesController.new);

class AppearancePreferencesController
    extends Notifier<AppearancePreferencesState> {
  static const String _keyPrefix = 'kanakupillai_appearance_prefs_v1';

  String _storageKeyForAccount(String? accountScope) {
    final String cleaned = (accountScope ?? '').trim().toLowerCase();
    if (cleaned.isEmpty) return _keyPrefix;
    return '${_keyPrefix}_$cleaned';
  }

  String _currentAccountScope() {
    final AuthState auth = ref.read(authControllerProvider);
    final String? authId = auth.account?.id;
    if (authId != null && authId.trim().isNotEmpty) return authId.trim();
    final CacheManager cache = ref.read(cacheManagerProvider);
    final String? email = cache.connectedAccountEmail;
    if (email != null && email.trim().isNotEmpty) return email.trim();
    return '';
  }

  Future<SharedPreferences?> _getPrefs() async {
    try {
      if (ref.mounted) {
        final SharedPreferences? injected = ref.read(
          notificationSharedPreferencesProvider,
        );
        if (injected != null) return injected;
      }
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  @override
  AppearancePreferencesState build() {
    final AuthState auth = ref.watch(authControllerProvider);
    final SharedPreferences? injected = ref.watch(
      notificationSharedPreferencesProvider,
    );
    final String scope = (auth.account?.id ?? '').trim().isNotEmpty
        ? auth.account!.id
        : (ref.read(cacheManagerProvider).connectedAccountEmail ?? '');
    final String key = _storageKeyForAccount(scope);

    if (injected != null) {
      final String? raw =
          injected.getString(key) ?? injected.getString(_keyPrefix);
      return AppearancePreferencesState.fromJson(raw);
    }
    Future<void>.microtask(() => _loadAsync(key));
    return const AppearancePreferencesState();
  }

  Future<void> _loadAsync(String key) async {
    final SharedPreferences? prefs = await _getPrefs();
    if (!ref.mounted || prefs == null) return;
    final String? raw = prefs.getString(key) ?? prefs.getString(_keyPrefix);
    final AppearancePreferencesState loaded =
        AppearancePreferencesState.fromJson(raw);
    if (!ref.mounted) return;
    state = loaded;
  }

  Future<void> _persist(AppearancePreferencesState nextState) async {
    final SharedPreferences? prefs = await _getPrefs();
    if (prefs == null) return;
    final String scope = _currentAccountScope();
    final String key = _storageKeyForAccount(scope);
    final String encoded = jsonEncode(nextState.toJson());
    await prefs.setString(key, encoded);
    await prefs.setString(_keyPrefix, encoded);
  }

  Future<void> selectPalette(String paletteId) async {
    if (paletteId == AppPalettes.customPaletteId &&
        state.customPalette == null) {
      return;
    }
    final AppPaletteDefinition? def = AppPalettes.predefined
        .where((AppPaletteDefinition p) => p.id == paletteId)
        .firstOrNull;
    AppThemeModePreference nextMode = state.themeMode;
    if (def != null &&
        def.preferDarkMode &&
        state.themeMode == AppThemeModePreference.light) {
      nextMode = AppThemeModePreference.dark;
    }
    final AppearancePreferencesState next = state.copyWith(
      paletteId: paletteId,
      themeMode: nextMode,
      loaded: true,
    );
    state = next;
    await _persist(next);
  }

  Future<void> setThemeMode(AppThemeModePreference mode) async {
    final AppearancePreferencesState next = state.copyWith(
      themeMode: mode,
      loaded: true,
    );
    state = next;
    await _persist(next);
  }

  Future<void> saveCustomPalette(
    CustomPaletteData data, {
    bool activate = true,
  }) async {
    final AppearancePreferencesState next = state.copyWith(
      customPalette: data,
      paletteId: activate ? AppPalettes.customPaletteId : state.paletteId,
      loaded: true,
    );
    state = next;
    await _persist(next);
  }

  /// Removes the custom palette cleanly. Prevents deletion while active unless
  /// another palette is selected first (returns `false` in that case).
  Future<bool> deleteCustomPalette() async {
    if (state.isUsingCustomPalette) {
      return false;
    }
    final AppearancePreferencesState next = state.copyWith(
      clearCustomPalette: true,
      loaded: true,
    );
    state = next;
    await _persist(next);
    return true;
  }

  Future<void> setPdfTheme(String pdfThemeId) async {
    final String safeId =
        PdfThemes.all.any((PdfThemeSpec t) => t.id == pdfThemeId)
        ? pdfThemeId
        : PdfThemes.defaultId;
    final AppearancePreferencesState next = state.copyWith(
      pdfThemeId: safeId,
      loaded: true,
    );
    state = next;
    await _persist(next);
  }

  Future<void> restoreDefaultPdfTheme() async {
    final AppearancePreferencesState next = state.copyWith(
      pdfThemeId: PdfThemes.defaultId,
      loaded: true,
    );
    state = next;
    await _persist(next);
  }

  Future<void> resetAllToDefaults() async {
    const AppearancePreferencesState next = AppearancePreferencesState(
      loaded: true,
    );
    state = next;
    await _persist(next);
  }
}
