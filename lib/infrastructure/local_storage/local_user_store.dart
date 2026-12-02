import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class WatchProgressItem {
  final String movieId;
  final String title;
  final String posterUrl;
  final String episodeSlug;
  final String episodeName;
  final String streamUrl;
  final double currentSec;
  final double durationSec;
  final int updatedAt;

  const WatchProgressItem({
    required this.movieId,
    required this.title,
    required this.posterUrl,
    required this.episodeSlug,
    required this.episodeName,
    required this.streamUrl,
    required this.currentSec,
    required this.durationSec,
    required this.updatedAt,
  });

  double get progressRatio {
    if (durationSec <= 0) return 0.0;
    return (currentSec / durationSec).clamp(0.0, 1.0);
  }

  String get formattedPosition => formatDurationSec(currentSec);

  String get formattedDuration =>
      durationSec > 0 ? formatDurationSec(durationSec) : '';

  static String formatDurationSec(double sec) {
    final total = sec.isFinite && sec > 0 ? sec.floor() : 0;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    if (h > 0) return '$h:$mm:$ss';
    return '$mm:$ss';
  }

  Map<String, dynamic> toJson() => {
        'movieId': movieId,
        'title': title,
        'posterUrl': posterUrl,
        'episodeSlug': episodeSlug,
        'episodeName': episodeName,
        'streamUrl': streamUrl,
        'currentSec': currentSec,
        'durationSec': durationSec,
        'updatedAt': updatedAt,
      };

  factory WatchProgressItem.fromJson(Map<String, dynamic> json) {
    return WatchProgressItem(
      movieId: (json['movieId'] ?? json['slug'] ?? '').toString(),
      title: (json['title'] ?? 'Phim').toString(),
      posterUrl: (json['posterUrl'] ?? '').toString(),
      episodeSlug: (json['episodeSlug'] ?? '').toString(),
      episodeName: (json['episodeName'] ?? '').toString(),
      streamUrl: (json['streamUrl'] ?? '').toString(),
      currentSec: (json['currentSec'] as num?)?.toDouble() ?? 0.0,
      durationSec: (json['durationSec'] as num?)?.toDouble() ?? 0.0,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class FavoriteMovieItem {
  final String movieId;
  final String title;
  final String posterUrl;
  final String? year;
  final String? status;
  final int addedAt;

  const FavoriteMovieItem({
    required this.movieId,
    required this.title,
    this.posterUrl = '',
    this.year,
    this.status,
    required this.addedAt,
  });

  Map<String, dynamic> toJson() => {
        'movieId': movieId,
        'title': title,
        'posterUrl': posterUrl,
        if (year != null && year!.isNotEmpty) 'year': year,
        if (status != null && status!.isNotEmpty) 'status': status,
        'addedAt': addedAt,
      };

  factory FavoriteMovieItem.fromJson(Map<String, dynamic> json) {
    return FavoriteMovieItem(
      movieId: (json['movieId'] ?? json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Phim').toString(),
      posterUrl: (json['posterUrl'] ?? '').toString(),
      year: json['year']?.toString(),
      status: json['status']?.toString(),
      addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Device-local persistence for display name, search history, watch progress, and favorites.
class LocalUserStore {
  LocalUserStore._internal();
  static final LocalUserStore instance = LocalUserStore._internal();

  static const String _kDeviceUserId = 'local_device_user_id';
  static const String _kDisplayName = 'local_display_name';
  static const String _kSearchHistory = 'local_search_history';
  static const String _kWatchProgress = 'local_watch_progress';
  static const String _kFavorites = 'local_favorites';

  static const int maxSearchHistory = 15;
  static const int maxWatchProgress = 30;

  SharedPreferences? _prefs;
  bool _initialized = false;
  String? _cachedUserId;

  final ValueNotifier<String?> displayNameNotifier =
      ValueNotifier<String?>(null);
  final ValueNotifier<List<String>> searchHistoryNotifier =
      ValueNotifier<List<String>>(const []);
  final ValueNotifier<List<WatchProgressItem>> watchProgressNotifier =
      ValueNotifier<List<WatchProgressItem>>(const []);
  final ValueNotifier<List<FavoriteMovieItem>> favoritesNotifier =
      ValueNotifier<List<FavoriteMovieItem>>(const []);

  /// Optional callback invoked when favorites change so legacy stores stay synced.
  VoidCallback? onFavoritesSynced;

  bool get isInitialized => _initialized;
  String? get displayName => displayNameNotifier.value;
  bool get hasDisplayName => (displayNameNotifier.value?.trim().isNotEmpty ?? false);

  Future<void> init({SharedPreferences? prefs}) async {
    _prefs = prefs ?? await SharedPreferences.getInstance();
    _initialized = true;

    _cachedUserId = _prefs!.getString(_kDeviceUserId);

    final rawName = _prefs!.getString(_kDisplayName)?.trim();
    displayNameNotifier.value =
        (rawName != null && rawName.isNotEmpty) ? rawName : null;

    searchHistoryNotifier.value = _readSearchHistory();
    watchProgressNotifier.value = _readWatchProgress();
    favoritesNotifier.value = _readFavorites();
    onFavoritesSynced?.call();
  }

  /// Resets in-memory state (for unit tests).
  @visibleForTesting
  Future<void> resetForTest({SharedPreferences? prefs}) async {
    _initialized = false;
    _cachedUserId = null;
    displayNameNotifier.value = null;
    searchHistoryNotifier.value = const [];
    watchProgressNotifier.value = const [];
    favoritesNotifier.value = const [];
    await init(prefs: prefs);
  }

  Future<SharedPreferences> _ensurePrefs() async {
    if (_prefs == null) {
      await init();
    }
    return _prefs!;
  }

  // ─── Stable Device User ID & Display Name ──────────────────────────────────

  String getOrCreateDeviceUserId() {
    if (_cachedUserId != null && _cachedUserId!.isNotEmpty) {
      return _cachedUserId!;
    }
    final stored = _prefs?.getString(_kDeviceUserId)?.trim();
    if (stored != null && stored.isNotEmpty) {
      _cachedUserId = stored;
      return stored;
    }
    final rand = Random.secure();
    final suffix = List.generate(
      8,
      (_) => rand.nextInt(36).toRadixString(36),
    ).join();
    final id = 'mob_$suffix';
    _cachedUserId = id;
    _prefs?.setString(_kDeviceUserId, id);
    return id;
  }

  Future<void> setDisplayName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final prefs = await _ensurePrefs();
    displayNameNotifier.value = trimmed;
    await prefs.setString(_kDisplayName, trimmed);
  }

  // ─── Local Search History ──────────────────────────────────────────────────

  List<String> _readSearchHistory() {
    final raw = _prefs?.getString(_kSearchHistory);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .take(maxSearchHistory)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> addSearchQuery(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final prefs = await _ensurePrefs();
    final lower = trimmed.toLowerCase();
    final next = List<String>.from(searchHistoryNotifier.value)
      ..removeWhere((item) => item.toLowerCase() == lower)
      ..insert(0, trimmed);
    if (next.length > maxSearchHistory) {
      next.removeRange(maxSearchHistory, next.length);
    }
    searchHistoryNotifier.value = List<String>.unmodifiable(next);
    await prefs.setString(_kSearchHistory, jsonEncode(next));
  }

  Future<void> removeSearchQuery(String query) async {
    final prefs = await _ensurePrefs();
    final lower = query.trim().toLowerCase();
    final next = List<String>.from(searchHistoryNotifier.value)
      ..removeWhere((item) => item.toLowerCase() == lower);
    searchHistoryNotifier.value = List<String>.unmodifiable(next);
    await prefs.setString(_kSearchHistory, jsonEncode(next));
  }

  Future<void> clearSearchHistory() async {
    final prefs = await _ensurePrefs();
    searchHistoryNotifier.value = const [];
    await prefs.remove(_kSearchHistory);
  }

  // ─── Local Watch Progress (Regular Watch ONLY — never Watch Party) ─────────

  List<WatchProgressItem> _readWatchProgress() {
    final raw = _prefs?.getString(_kWatchProgress);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final items = <WatchProgressItem>[];
        for (final entry in decoded) {
          if (entry is Map) {
            final item =
                WatchProgressItem.fromJson(Map<String, dynamic>.from(entry));
            if (item.movieId.isNotEmpty) items.add(item);
          }
        }
        items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        return items.take(maxWatchProgress).toList();
      }
    } catch (_) {}
    return const [];
  }

  WatchProgressItem? getProgressForMovie(
    String movieId, {
    String? episodeSlug,
  }) {
    final targetId = movieId.trim();
    if (targetId.isEmpty) return null;
    for (final item in watchProgressNotifier.value) {
      if (item.movieId != targetId) continue;
      if (episodeSlug != null &&
          episodeSlug.isNotEmpty &&
          item.episodeSlug.isNotEmpty &&
          item.episodeSlug != episodeSlug) {
        continue;
      }
      return item;
    }
    return null;
  }

  Future<void> saveWatchProgress(WatchProgressItem item) async {
    final id = item.movieId.trim();
    if (id.isEmpty || !item.currentSec.isFinite || item.currentSec < 1.0) {
      return;
    }
    final prefs = await _ensurePrefs();

    // If user effectively finished watching the video (>=97% & within last 15s of a >60s video), remove it.
    if (item.durationSec > 60 &&
        item.currentSec >= item.durationSec - 15 &&
        item.currentSec / item.durationSec >= 0.97) {
      await removeWatchProgress(id);
      return;
    }

    final next = List<WatchProgressItem>.from(watchProgressNotifier.value)
      ..removeWhere((e) => e.movieId == id)
      ..insert(0, item);
    if (next.length > maxWatchProgress) {
      next.removeRange(maxWatchProgress, next.length);
    }
    watchProgressNotifier.value = List<WatchProgressItem>.unmodifiable(next);
    await prefs.setString(
      _kWatchProgress,
      jsonEncode(next.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> removeWatchProgress(String movieId) async {
    final prefs = await _ensurePrefs();
    final next = List<WatchProgressItem>.from(watchProgressNotifier.value)
      ..removeWhere((e) => e.movieId == movieId);
    watchProgressNotifier.value = List<WatchProgressItem>.unmodifiable(next);
    await prefs.setString(
      _kWatchProgress,
      jsonEncode(next.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> clearWatchProgress() async {
    final prefs = await _ensurePrefs();
    watchProgressNotifier.value = const [];
    await prefs.remove(_kWatchProgress);
  }

  // ─── Local Favorites (Danh sách yêu thích) ─────────────────────────────────

  List<FavoriteMovieItem> _readFavorites() {
    final raw = _prefs?.getString(_kFavorites);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final items = <FavoriteMovieItem>[];
        for (final entry in decoded) {
          if (entry is Map) {
            final item =
                FavoriteMovieItem.fromJson(Map<String, dynamic>.from(entry));
            if (item.movieId.isNotEmpty) items.add(item);
          }
        }
        items.sort((a, b) => b.addedAt.compareTo(a.addedAt));
        return items;
      }
    } catch (_) {}
    return const [];
  }

  bool isFavorite(String? movieId) {
    final id = movieId?.trim() ?? '';
    if (id.isEmpty) return false;
    return favoritesNotifier.value.any((e) => e.movieId == id);
  }

  Set<String> get favoriteIds =>
      favoritesNotifier.value.map((e) => e.movieId).toSet();

  Future<bool> toggleFavorite({
    required String movieId,
    required String title,
    String posterUrl = '',
    String? year,
    String? status,
  }) async {
    final id = movieId.trim();
    if (id.isEmpty) return false;
    final prefs = await _ensurePrefs();
    final next = List<FavoriteMovieItem>.from(favoritesNotifier.value);
    final existingIdx = next.indexWhere((e) => e.movieId == id);
    final bool added;
    if (existingIdx >= 0) {
      next.removeAt(existingIdx);
      added = false;
    } else {
      next.insert(
        0,
        FavoriteMovieItem(
          movieId: id,
          title: title.trim().isNotEmpty ? title.trim() : 'Phim',
          posterUrl: posterUrl.trim(),
          year: year,
          status: status,
          addedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      added = true;
    }
    favoritesNotifier.value = List<FavoriteMovieItem>.unmodifiable(next);
    onFavoritesSynced?.call();
    await prefs.setString(
      _kFavorites,
      jsonEncode(next.map((e) => e.toJson()).toList()),
    );
    return added;
  }

  Future<void> removeFavorite(String movieId) async {
    final prefs = await _ensurePrefs();
    final next = List<FavoriteMovieItem>.from(favoritesNotifier.value)
      ..removeWhere((e) => e.movieId == movieId);
    favoritesNotifier.value = List<FavoriteMovieItem>.unmodifiable(next);
    onFavoritesSynced?.call();
    await prefs.setString(
      _kFavorites,
      jsonEncode(next.map((e) => e.toJson()).toList()),
    );
  }
}
