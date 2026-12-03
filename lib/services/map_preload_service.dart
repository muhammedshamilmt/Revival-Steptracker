import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'map_cache_manager.dart';
import 'mapbox_config.dart';

/// Service responsible for preloading and caching Mapbox raster tiles in the background.
///
/// Runs silently while the user interacts with onboarding screens,
/// so when they eventually open the running map, all tiles load instantly (< 50ms) from disk.
class MapPreloadService extends ChangeNotifier {
  MapPreloadService._();
  static final MapPreloadService instance = MapPreloadService._();

  bool _isPreloading = false;
  bool get isPreloading => _isPreloading;

  int _cachedCount = 0;
  int get cachedCount => _cachedCount;

  int _totalCount = 0;
  int get totalCount => _totalCount;

  double? lastPreloadedLat;
  double? lastPreloadedLng;

  /// Converts longitude to Slippy tile X coordinate at zoom [z].
  static int lon2tileX(double lon, int z) {
    return ((lon + 180.0) / 360.0 * (1 << z)).floor();
  }

  /// Converts latitude to Slippy tile Y coordinate at zoom [z].
  static int lat2tileY(double lat, int z) {
    final rad = lat * math.pi / 180.0;
    final n = math.tan(rad) + (1.0 / math.cos(rad));
    return ((1.0 - (math.log(n) / math.pi)) / 2.0 * (1 << z)).floor();
  }

  /// Generates the list of tile URLs surrounding [latitude] and [longitude].
  ///
  /// For 512px tiles with `zoomOffset: -1`:
  /// - Map Zoom 13 uses z=12 (1 center tile)
  /// - Map Zoom 14 uses z=13 (3x3 grid = 9 tiles)
  /// - Map Zoom 15 uses z=14 (3x3 grid = 9 tiles)
  List<String> getTileUrlsForLocation({
    required double latitude,
    required double longitude,
    String? styleId,
  }) {
    final urls = <String>[];

    // Zoom levels: 12 (overview), 13 (neighborhood), 14 (street level)
    final zoomConfigs = [
      {'z': 12, 'radius': 0}, // 1 tile
      {'z': 13, 'radius': 1}, // 3x3 = 9 tiles
      {'z': 14, 'radius': 1}, // 3x3 = 9 tiles
    ];

    for (final config in zoomConfigs) {
      final z = config['z']!;
      final radius = config['radius']!;
      final centerX = lon2tileX(longitude, z);
      final centerY = lat2tileY(latitude, z);

      for (int dx = -radius; dx <= radius; dx++) {
        for (int dy = -radius; dy <= radius; dy++) {
          final x = centerX + dx;
          final y = centerY + dy;
          if (x >= 0 && y >= 0 && x < (1 << z) && y < (1 << z)) {
            final url = MapboxConfig.buildTileUrl(
              z: z,
              x: x,
              y: y,
              styleId: styleId,
            );
            urls.add(url);
          }
        }
      }
    }

    return urls;
  }

  /// Starts preloading tiles in the background for [latitude] and [longitude].
  ///
  /// Does not block the UI thread and runs silently with gentle network concurrency.
  Future<void> preloadLocation({
    required double latitude,
    required double longitude,
    String? styleId,
  }) async {
    if (_isPreloading) return;
    lastPreloadedLat = latitude;
    lastPreloadedLng = longitude;
    _isPreloading = true;
    _cachedCount = 0;
    notifyListeners();

    try {
      await MapCacheManager.instance.initialize();

      final tileUrls = getTileUrlsForLocation(
        latitude: latitude,
        longitude: longitude,
        styleId: styleId,
      );

      _totalCount = tileUrls.length;
      notifyListeners();

      // Download in batches of 4 concurrent requests to preserve bandwidth & memory
      const batchSize = 4;
      final client = http.Client();

      try {
        for (int i = 0; i < tileUrls.length; i += batchSize) {
          final batch = tileUrls.sublist(
            i,
            math.min(i + batchSize, tileUrls.length),
          );

          await Future.wait(batch.map((url) async {
            try {
              // 1. Skip if already cached on disk
              final alreadyCached =
                  await MapCacheManager.instance.isTileCached(url);
              if (alreadyCached) {
                _cachedCount++;
                return;
              }

              // 2. Fetch tile from network
              final response = await client.get(
                Uri.parse(url),
                headers: const {
                  'User-Agent': 'com.revivalstep.tracker/1.0',
                  'Accept': 'image/webp,image/png,image/*;q=0.8',
                },
              ).timeout(const Duration(seconds: 8));

              if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
                // 3. Save to disk cache
                await MapCacheManager.instance.storeTile(
                  url: url,
                  bytes: response.bodyBytes,
                );
              }
              _cachedCount++;
            } catch (e) {
              // Gracefully continue on individual tile errors
              debugPrint('[MapPreloadService] Tile preload skipped ($url): $e');
            }
          }));

          notifyListeners();
        }
      } finally {
        client.close();
      }

      debugPrint(
        '[MapPreloadService] Finished preloading $_cachedCount/$_totalCount tiles for ($latitude, $longitude)',
      );
    } catch (e) {
      debugPrint('[MapPreloadService] Error during preload: $e');
    } finally {
      _isPreloading = false;
      notifyListeners();
    }
  }
}
