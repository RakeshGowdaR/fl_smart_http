import 'dart:async';

import 'package:hive_flutter/hive_flutter.dart';
import '../models/cache_entry.dart';
import '../config/fl_http_config.dart';

/// Hive-backed persistent cache with LRU eviction.
class FlCacheStore {
  final FlHttpConfig _config;
  late Box<String> _box;
  bool _isOpen = false;
  static bool _hiveInitialized = false;

  FlCacheStore(this._config);

  /// Initialize with Flutter's path_provider (for production use).
  Future<void> init() async {
    if (_isOpen) return;
    if (!_hiveInitialized) {
      await Hive.initFlutter();
      _hiveInitialized = true;
    }
    _box = await Hive.openBox<String>(_config.hiveBoxName);
    _isOpen = true;
  }

  /// Initialize with a custom path (for testing without Flutter bindings).
  /// Call this instead of [init] when running unit tests.
  Future<void> initWithPath(String path) async {
    if (_isOpen) return;
    if (!_hiveInitialized) {
      Hive.init(path);
      _hiveInitialized = true;
    }
    _box = await Hive.openBox<String>(_config.hiveBoxName);
    _isOpen = true;
  }

  /// Reset the Hive initialization state (for testing only).
  static void resetHiveState() {
    _hiveInitialized = false;
  }

  Future<void> close() async {
    if (_isOpen) {
      await _box.close();
      _isOpen = false;
    }
  }

  // ── CRUD ──────────────────────────────────────────────────────────────────

  Future<void> put(CacheEntry entry) async {
    await _box.put(entry.key, entry.toJson());
    unawaited(_enforceCapacity());
  }

  CacheEntry? get(String key) {
    final raw = _box.get(key);
    if (raw == null) return null;
    try {
      return CacheEntry.fromJson(raw);
    } catch (_) {
      _box.delete(key);
      return null;
    }
  }

  Future<void> touch(String key) async {
    final entry = get(key);
    if (entry == null) return;
    await _box.put(
      key,
      entry
          .copyWith(
            hitCount: entry.hitCount + 1,
            lastAccessedAt: DateTime.now().toUtc(),
          )
          .toJson(),
    );
  }

  Future<void> delete(String key) => _box.delete(key);

  Future<int> deleteByPrefix(String prefix) async {
    final keys =
        _box.keys.where((k) => k.toString().startsWith(prefix)).toList();
    for (final k in keys) {
      await _box.delete(k);
    }
    return keys.length;
  }

  Future<int> purgeExpired() async {
    final now = DateTime.now().toUtc();
    final expired =
        _allEntries().where((e) => e.expiresAt.isBefore(now)).toList();
    for (final e in expired) {
      await _box.delete(e.key);
    }
    return expired.length;
  }

  Future<void> clearAll() => _box.clear();

  // ── Queries ───────────────────────────────────────────────────────────────

  List<CacheEntry> _allEntries() => _box.keys.map((k) {
        final raw = _box.get(k as String);
        if (raw == null) return null;
        try {
          return CacheEntry.fromJson(raw);
        } catch (_) {
          return null;
        }
      }).whereType<CacheEntry>().toList();

  /// All cache keys currently in the box.
  List<String> allKeys() => _box.keys.cast<String>().toList();

  int get count => _box.length;
  int get approximateSizeBytes =>
      _box.values.fold(0, (sum, v) => sum + v.length);

  Map<String, dynamic> diagnostics() {
    final entries = _allEntries();
    final now = DateTime.now().toUtc();
    return {
      'totalEntries': entries.length,
      'expiredEntries': entries.where((e) => e.expiresAt.isBefore(now)).length,
      'validEntries': entries.where((e) => !e.expiresAt.isBefore(now)).length,
      'approximateSizeBytes': approximateSizeBytes,
      'maxEntries': _config.maxCacheEntries,
    };
  }

  // ── LRU Eviction ──────────────────────────────────────────────────────────

  Future<void> _enforceCapacity() async {
    if (count <= _config.maxCacheEntries) return;

    // Warn if approaching limit
    if (_config.onCacheLimitWarning != null &&
        count > (_config.maxCacheEntries * 0.9).round()) {
      _config.onCacheLimitWarning!(count, _config.maxCacheEntries);
    }

    final entries = _allEntries()
      ..sort((a, b) => a.lastAccessedAt.compareTo(b.lastAccessedAt));
    final overBy = count - _config.maxCacheEntries;
    for (final e in entries.take(overBy + 5)) {
      await _box.delete(e.key);
    }
  }

  /// Migrate all entries from [oldBoxName] into this box.
  static Future<int> migrateFrom(String oldBoxName, FlHttpConfig config) async {
    int migrated = 0;
    try {
      final oldBox = await Hive.openBox<String>(oldBoxName);
      final newBox = await Hive.openBox<String>(config.hiveBoxName);
      for (final key in oldBox.keys) {
        final val = oldBox.get(key as String);
        if (val != null && !newBox.containsKey(key)) {
          await newBox.put(key, val);
          migrated++;
        }
      }
      await oldBox.close();
    } catch (_) {
      // Migration is best-effort
    }
    return migrated;
  }
}
