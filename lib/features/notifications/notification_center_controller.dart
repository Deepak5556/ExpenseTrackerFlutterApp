import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../settings/notification_settings_controller.dart';

/// Categories displayed in Kanakupillai's in-app Notification Center.
enum AppNotificationCategory {
  expenseReminders,
  incomeReminders,
  accountSyncUpdates,
  appUpdates;

  String get label => switch (this) {
    AppNotificationCategory.expenseReminders => 'Expense Reminders',
    AppNotificationCategory.incomeReminders => 'Income Reminders',
    AppNotificationCategory.accountSyncUpdates => 'Account / Sync Updates',
    AppNotificationCategory.appUpdates => 'App Updates',
  };

  IconData get icon => switch (this) {
    AppNotificationCategory.expenseReminders => Icons.receipt_long_rounded,
    AppNotificationCategory.incomeReminders => Icons.payments_outlined,
    AppNotificationCategory.accountSyncUpdates => Icons.cloud_sync_outlined,
    AppNotificationCategory.appUpdates => Icons.auto_awesome_outlined,
  };
}

@immutable
class AppNotificationItem {
  const AppNotificationItem({
    required this.id,
    required this.category,
    required this.title,
    required this.body,
    required this.createdAt,
    this.isRead = false,
  });

  final String id;
  final AppNotificationCategory category;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool isRead;

  AppNotificationItem copyWith({bool? isRead}) => AppNotificationItem(
    id: id,
    category: category,
    title: title,
    body: body,
    createdAt: createdAt,
    isRead: isRead ?? this.isRead,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'category': category.name,
    'title': title,
    'body': body,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'isRead': isRead,
  };

  static AppNotificationItem? fromJson(Map<String, dynamic> map) {
    final String id = (map['id'] as String?) ?? '';
    final String title = (map['title'] as String?) ?? '';
    final String body = (map['body'] as String?) ?? '';
    final String categoryName = (map['category'] as String?) ?? '';
    final String createdRaw = (map['createdAt'] as String?) ?? '';
    if (id.isEmpty || title.isEmpty) return null;

    final AppNotificationCategory category =
        AppNotificationCategory.values
            .where((AppNotificationCategory c) => c.name == categoryName)
            .firstOrNull ??
        AppNotificationCategory.appUpdates;

    final DateTime createdAt =
        DateTime.tryParse(createdRaw)?.toLocal() ?? DateTime.now();

    return AppNotificationItem(
      id: id,
      category: category,
      title: title,
      body: body,
      createdAt: createdAt,
      isRead: (map['isRead'] as bool?) ?? false,
    );
  }
}

@immutable
class NotificationCenterState {
  const NotificationCenterState({
    this.items = const <AppNotificationItem>[],
    this.loaded = false,
  });

  final List<AppNotificationItem> items;
  final bool loaded;

  int get unreadCount =>
      items.where((AppNotificationItem item) => !item.isRead).length;

  NotificationCenterState copyWith({
    List<AppNotificationItem>? items,
    bool? loaded,
  }) => NotificationCenterState(
    items: items ?? this.items,
    loaded: loaded ?? this.loaded,
  );
}

final NotifierProvider<NotificationCenterController, NotificationCenterState>
notificationCenterProvider =
    NotifierProvider<NotificationCenterController, NotificationCenterState>(
      NotificationCenterController.new,
    );

class NotificationCenterController extends Notifier<NotificationCenterState> {
  static const String _storageKey = 'kanakupillai_notification_center_v1';
  static const int _maxStoredItems = 60;
  static const Uuid _uuid = Uuid();

  @override
  NotificationCenterState build() {
    final SharedPreferences? injected = ref.watch(
      notificationSharedPreferencesProvider,
    );
    if (injected != null) {
      return NotificationCenterState(
        items: _decodeList(injected.getString(_storageKey)),
        loaded: true,
      );
    }
    Future<void>.microtask(_loadAsync);
    return const NotificationCenterState();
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

  Future<void> _loadAsync() async {
    if (!ref.mounted) return;
    final SharedPreferences? prefs = await _getPrefs();
    if (!ref.mounted || prefs == null) return;
    final List<AppNotificationItem> items = _decodeList(
      prefs.getString(_storageKey),
    );
    if (!ref.mounted) return;
    state = NotificationCenterState(items: items, loaded: true);
  }

  static List<AppNotificationItem> _decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const <AppNotificationItem>[];
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const <AppNotificationItem>[];
      final List<AppNotificationItem> list = <AppNotificationItem>[];
      for (final Object? entry in decoded) {
        if (entry is Map<String, dynamic>) {
          final AppNotificationItem? item = AppNotificationItem.fromJson(entry);
          if (item != null) list.add(item);
        }
      }
      list.sort(
        (AppNotificationItem a, AppNotificationItem b) =>
            b.createdAt.compareTo(a.createdAt),
      );
      return list;
    } catch (_) {
      return const <AppNotificationItem>[];
    }
  }

  Future<void> _persist(List<AppNotificationItem> items) async {
    final SharedPreferences? prefs = await _getPrefs();
    if (prefs == null) return;
    final List<Map<String, Object?>> serialized = items
        .take(_maxStoredItems)
        .map((AppNotificationItem e) => e.toJson())
        .toList(growable: false);
    await prefs.setString(_storageKey, jsonEncode(serialized));
  }

  Future<void> addNotification({
    required AppNotificationCategory category,
    required String title,
    required String body,
    DateTime? createdAt,
  }) async {
    final AppNotificationItem entry = AppNotificationItem(
      id: _uuid.v4(),
      category: category,
      title: title.trim(),
      body: body.trim(),
      createdAt: createdAt ?? DateTime.now(),
      isRead: false,
    );
    final List<AppNotificationItem> updated = <AppNotificationItem>[
      entry,
      ...state.items,
    ].take(_maxStoredItems).toList(growable: false);
    state = state.copyWith(items: updated, loaded: true);
    await _persist(updated);
  }

  Future<void> markRead(String id) async {
    final List<AppNotificationItem> updated = <AppNotificationItem>[
      for (final AppNotificationItem item in state.items)
        item.id == id ? item.copyWith(isRead: true) : item,
    ];
    state = state.copyWith(items: updated);
    await _persist(updated);
  }

  Future<void> toggleRead(String id) async {
    final List<AppNotificationItem> updated = <AppNotificationItem>[
      for (final AppNotificationItem item in state.items)
        item.id == id ? item.copyWith(isRead: !item.isRead) : item,
    ];
    state = state.copyWith(items: updated);
    await _persist(updated);
  }

  Future<void> markAllAsRead() async {
    if (state.unreadCount == 0) return;
    final List<AppNotificationItem> updated = <AppNotificationItem>[
      for (final AppNotificationItem item in state.items)
        item.copyWith(isRead: true),
    ];
    state = state.copyWith(items: updated);
    await _persist(updated);
  }

  Future<void> clearHistory() async {
    state = state.copyWith(items: const <AppNotificationItem>[]);
    final SharedPreferences? prefs = await _getPrefs();
    await prefs?.remove(_storageKey);
  }
}
