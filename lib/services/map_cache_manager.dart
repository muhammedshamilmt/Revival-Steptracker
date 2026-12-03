import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:path_provider/path_provider.dart';

/// Centralized manager for persistent Mapbox raster tile caching.
///
/// Configures a persistent on-disk cache with 90-day retention and
/// query-agnostic key generation so tiles are downloaded once and reused instantly.
class MapCacheManager {
  MapCacheManager._();
  static final MapCacheManager instance = MapCacheManager._();

  BuiltInMapCachingProvider? _provider;
  bool _isInitialized = false;

  /// Returns the configured caching provider.
  BuiltInMapCachingProvider get provider {
    if (_provider == null) {
      _initDefaultSync();
    }
    return _provider!;
  }

  /// Initialize persistent disk caching asynchronously.
  Future<void> initialize() async {
    if (_isInitialized && _provider != null) return;

    try {
      String? cachePath;
      if (!kIsWeb) {
        final dir = await getApplicationSupportDirectory();
        final mapDir = Directory('${dir.path}/map_tile_cache');
        if (!await mapDir.exists()) {
          await mapDir.create(recursive: true);
        }
        cachePath = mapDir.path;
      }

      _provider = BuiltInMapCachingProvider.getOrCreateInstance(
        cacheDirectory: cachePath,
        maxCacheSize: 500 * 1024 * 1024, // 500 MB max disk cache
        overrideFreshAge: const Duration(days: 90), // 90 days retention
        tileKeyGenerator: normalizeTileUrlKey,
      );
      _isInitialized = true;
    } catch (e) {
      debugPrint('[MapCacheManager] Error initializing custom directory: $e');
      _initDefaultSync();
    }
  }

  void _initDefaultSync() {
    _provider = BuiltInMapCachingProvider.getOrCreateInstance(
      maxCacheSize: 500 * 1024 * 1024,
      overrideFreshAge: const Duration(days: 90),
      tileKeyGenerator: normalizeTileUrlKey,
    );
    _isInitialized = true;
  }

  /// Generates a cache key based on the tile path, ignoring ephemeral query params (e.g. access_token).
  static String normalizeTileUrlKey(String url) {
    try {
      final uri = Uri.parse(url);
      final query = Map<String, String>.from(uri.queryParameters);
      query.remove('access_token');
      final normalizedUri = uri.replace(queryParameters: query.isEmpty ? null : query);
      return BuiltInMapCachingProvider.uuidTileKeyGenerator(normalizedUri.toString());
    } catch (_) {
      return BuiltInMapCachingProvider.uuidTileKeyGenerator(url);
    }
  }

  /// Checks if a tile is already cached on disk.
  Future<bool> isTileCached(String url) async {
    try {
      final tile = await provider.getTile(url);
      return tile != null && tile.bytes.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Stores a tile directly in the persistent disk cache.
  Future<void> storeTile({
    required String url,
    required Uint8List bytes,
  }) async {
    try {
      await provider.putTile(
        url: url,
        metadata: CachedMapTileMetadata(
          staleAt: DateTime.now().add(const Duration(days: 90)),
          lastModified: null,
          etag: null,
        ),
        bytes: bytes,
      );
    } catch (e) {
      debugPrint('[MapCacheManager] Failed to cache tile: $e');
    }
  }
}
