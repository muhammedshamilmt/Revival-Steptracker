import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'google_maps_config.dart';

/// Represents a geographic location result from search or selection.
class RouteLocation {
  final String name;
  final String? address;
  final double latitude;
  final double longitude;
  final String? placeId;
  final List<String> types;

  const RouteLocation({
    required this.name,
    this.address,
    required this.latitude,
    required this.longitude,
    this.placeId,
    this.types = const [],
  });

  @override
  String toString() => '$name ($latitude, $longitude)';
}

/// A planned walking/running route from start to destination.
class PlannedRoute {
  final List<List<double>> coordinates; // [[lng, lat], ...]
  final double distanceMeters;
  final double durationSeconds;
  final RouteLocation start;
  final RouteLocation destination;

  const PlannedRoute({
    required this.coordinates,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.start,
    required this.destination,
  });

  double get distanceKm => distanceMeters / 1000.0;
  int get estimatedWalkingMinutes => (durationSeconds / 60.0).round();
  int get estimatedRunningMinutes =>
      (distanceKm * 6.0).round(); // ~6 min/km running pace
}

/// Service providing walking/running directions, place search, reverse geocoding,
/// and optional road snapping via Google Maps Platform APIs:
/// - Routes API (v2) `computeRoutes`
/// - Places API (New) `searchText` & `searchNearby`
/// - Geocoding API
/// - Roads API `snapToRoads`
class RouteNavigationService {
  final http.Client _client;
  final String? _apiKeyOverride;

  RouteNavigationService({http.Client? client, String? apiKey})
    : _client = client ?? http.Client(),
      _apiKeyOverride = apiKey;

  String get _routesKey => _apiKeyOverride ?? GoogleMapsConfig.routesApiKey;
  String get _placesKey => _apiKeyOverride ?? GoogleMapsConfig.placesApiKey;
  String get _geocodingKey =>
      _apiKeyOverride ?? GoogleMapsConfig.geocodingApiKey;
  String get _roadsKey => _apiKeyOverride ?? GoogleMapsConfig.roadsApiKey;

  /// Reverse geocodes a latitude/longitude coordinate using Google Geocoding API
  /// to retrieve real place and street names.
  Future<RouteLocation> reverseGeocode(double lat, double lng) async {
    final key = _geocodingKey;
    if (key.isNotEmpty) {
      final url = Uri.parse(
        'https://maps.googleapis.com/maps/api/geocode/json'
        '?latlng=$lat,$lng&key=${Uri.encodeQueryComponent(key)}',
      );

      try {
        final res = await _client.get(url).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final results = data['results'] as List<dynamic>?;
          if (results != null && results.isNotEmpty) {
            final first = results.first as Map<String, dynamic>;
            final formattedAddress =
                first['formatted_address'] as String? ?? 'Selected Location';
            final name =
                _extractReadablePlaceName(first) ??
                formattedAddress.split(',').first.trim();

            return RouteLocation(
              name: name.isNotEmpty ? name : 'Selected Location',
              address: formattedAddress,
              latitude: lat,
              longitude: lng,
            );
          }
        }
      } catch (e) {
        debugPrint('RouteNavigationService reverseGeocode error: $e');
      }
    }

    // Free OpenStreetMap Nominatim fallback (works in dev even before Google Billing is enabled)
    final nominatim = await _reverseGeocodeNominatim(lat, lng);
    if (nominatim != null) return nominatim;

    return RouteLocation(
      name: 'Selected Pin',
      address: 'Lat: ${lat.toStringAsFixed(4)}, Lng: ${lng.toStringAsFixed(4)}',
      latitude: lat,
      longitude: lng,
    );
  }

  /// Fetches high-precision walking/running route geometry and distance between
  /// [start] and [destination] via Google Routes API v2 (`computeRoutes`).
  Future<PlannedRoute?> fetchWalkingRoute({
    required RouteLocation start,
    required RouteLocation destination,
  }) async {
    final key = _routesKey;
    if (key.isEmpty) {
      return _generateDirectRoute(start, destination);
    }

    final url = Uri.parse(
      'https://routes.googleapis.com/directions/v2:computeRoutes',
    );

    final body = jsonEncode({
      'origin': {
        'location': {
          'latLng': {'latitude': start.latitude, 'longitude': start.longitude},
        },
      },
      'destination': {
        'location': {
          'latLng': {
            'latitude': destination.latitude,
            'longitude': destination.longitude,
          },
        },
      },
      'travelMode': 'WALK',
      'polylineQuality': 'HIGH_QUALITY',
      'polylineEncoding': 'ENCODED_POLYLINE',
      'computeAlternativeRoutes': false,
      'languageCode': 'en-US',
      'units': 'METRIC',
    });

    try {
      final res = await _client
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': key,
              'X-Goog-FieldMask':
                  'routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final routes = data['routes'] as List<dynamic>?;
        if (routes != null && routes.isNotEmpty) {
          final first = routes.first as Map<String, dynamic>;
          final polyline = first['polyline'] as Map<String, dynamic>?;
          final encoded = polyline?['encodedPolyline'] as String?;

          if (encoded != null && encoded.isNotEmpty) {
            final coords = decodeEncodedPolyline(encoded);
            if (coords.length >= 2) {
              final distance =
                  (first['distanceMeters'] as num?)?.toDouble() ??
                  Geolocator.distanceBetween(
                    start.latitude,
                    start.longitude,
                    destination.latitude,
                    destination.longitude,
                  );
              final duration =
                  parseGoogleDurationSeconds(first['duration'] as String?) ??
                  (distance / 1.4);

              return PlannedRoute(
                coordinates: coords,
                distanceMeters: distance,
                durationSeconds: duration,
                start: start,
                destination: destination,
              );
            }
          }
        }
      } else {
        debugPrint(
          'RouteNavigationService Routes API HTTP ${res.statusCode}: ${res.body}',
        );
      }
    } catch (e) {
      debugPrint('RouteNavigationService fetchWalkingRoute error: $e');
    }

    // Graceful high-precision fallback when offline or API key not configured
    return _generateDirectRoute(start, destination);
  }

  /// Snaps a recorded free-run GPS trail (`[[lng, lat], ...]`) to the road
  /// network using Google Roads API (`snapToRoads`) with automatic 100-point
  /// chunking. Returns the original coordinates if the API key is missing or
  /// the request fails.
  Future<List<List<double>>> snapTrackToRoads(
    List<List<double>> rawCoords, {
    bool interpolate = true,
  }) async {
    if (rawCoords.length < 2) return rawCoords;
    final key = _roadsKey;
    if (key.isEmpty) return rawCoords;

    // Google Roads API accepts at most 100 points per call; overlap by 1 point
    // between chunks for seamless continuity.
    const maxChunkSize = 95;
    final snapped = <List<double>>[];

    try {
      for (
        int offset = 0;
        offset < rawCoords.length;
        offset += maxChunkSize - 1
      ) {
        final end = (offset + maxChunkSize).clamp(0, rawCoords.length);
        final chunk = rawCoords.sublist(offset, end);
        if (chunk.length < 2) break;

        final pathParam = chunk.map((c) => '${c[1]},${c[0]}').join('|');
        final url = Uri.parse(
          'https://roads.googleapis.com/v1/snapToRoads'
          '?interpolate=$interpolate'
          '&path=${Uri.encodeQueryComponent(pathParam)}'
          '&key=${Uri.encodeQueryComponent(key)}',
        );

        final res = await _client.get(url).timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) {
          return rawCoords;
        }

        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final points = data['snappedPoints'] as List<dynamic>?;
        if (points == null || points.isEmpty) {
          return rawCoords;
        }

        for (int i = 0; i < points.length; i++) {
          if (offset > 0 && i == 0 && snapped.isNotEmpty) continue;
          final loc =
              (points[i] as Map<String, dynamic>)['location']
                  as Map<String, dynamic>?;
          if (loc == null) continue;
          final lat = (loc['latitude'] as num?)?.toDouble();
          final lng = (loc['longitude'] as num?)?.toDouble();
          if (lat != null && lng != null) {
            snapped.add([lng, lat]);
          }
        }

        if (end >= rawCoords.length) break;
      }

      if (snapped.length >= 2) {
        return snapped;
      }
    } catch (e) {
      debugPrint('RouteNavigationService snapTrackToRoads error: $e');
    }

    return rawCoords;
  }

  /// Searches addresses and places near the user using Google Places API (New)
  /// (`places:searchText`) with proximity location bias.
  Future<List<RouteLocation>> searchPlaces(
    String query, {
    double? proximityLat,
    double? proximityLng,
  }) async {
    final q = query.trim();
    if (q.isEmpty) {
      if (proximityLat != null && proximityLng != null) {
        return getNearbyPlaces(proximityLat, proximityLng);
      }
      return [];
    }

    final key = _placesKey;
    if (key.isNotEmpty) {
      final url = Uri.parse(
        'https://places.googleapis.com/v1/places:searchText',
      );
      final payload = <String, dynamic>{
        'textQuery': q,
        'maxResultCount': 8,
        'languageCode': 'en',
      };

      if (proximityLat != null && proximityLng != null) {
        payload['locationBias'] = {
          'circle': {
            'center': {'latitude': proximityLat, 'longitude': proximityLng},
            'radius': 15000.0,
          },
        };
      }

      try {
        final res = await _client
            .post(
              url,
              headers: {
                'Content-Type': 'application/json',
                'X-Goog-Api-Key': key,
                'X-Goog-FieldMask':
                    'places.id,places.displayName,places.formattedAddress,places.location,places.types',
              },
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 6));

        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final places = _parsePlacesResponse(data);
          if (places.isNotEmpty) return places;
        } else {
          debugPrint(
            'RouteNavigationService Places searchText HTTP ${res.statusCode}: ${res.body}',
          );
        }
      } catch (e) {
        debugPrint('RouteNavigationService searchPlaces (Places) error: $e');
      }

      // Fallback to Google Geocoding API forward search when Places API (New) returns nothing or is disabled
      final geocoded = await _searchViaGeocoding(
        q,
        proximityLat: proximityLat,
        proximityLng: proximityLng,
      );
      if (geocoded.isNotEmpty) return geocoded;
    }

    // Free OpenStreetMap Nominatim fallback for dev testing without Google Billing
    final nominatimResults = await _searchViaNominatim(
      q,
      proximityLat: proximityLat,
      proximityLng: proximityLng,
    );
    if (nominatimResults.isNotEmpty) return nominatimResults;

    return [];
  }

  /// Computes accurate walking route distances from a single origin to up to
  /// 25 destinations via Google Routes API `computeRouteMatrix`.
  /// Returns a map of destination list index -> walking distance in meters.
  Future<Map<int, double>> computeWalkingDistances({
    required double originLat,
    required double originLng,
    required List<RouteLocation> destinations,
  }) async {
    final key = _routesKey;
    if (key.isEmpty || destinations.isEmpty) return {};

    final capped = destinations.take(25).toList();
    final url = Uri.parse(
      'https://routes.googleapis.com/distanceMatrix/v2:computeRouteMatrix',
    );
    final body = jsonEncode({
      'origins': [
        {
          'waypoint': {
            'location': {
              'latLng': {'latitude': originLat, 'longitude': originLng},
            },
          },
        },
      ],
      'destinations': capped
          .map(
            (d) => {
              'waypoint': {
                'location': {
                  'latLng': {'latitude': d.latitude, 'longitude': d.longitude},
                },
              },
            },
          )
          .toList(),
      'travelMode': 'WALK',
      'units': 'METRIC',
    });

    try {
      final res = await _client
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': key,
              'X-Goog-FieldMask':
                  'originIndex,destinationIndex,distanceMeters,status',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 6));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          final distances = <int, double>{};
          for (final raw in decoded) {
            if (raw is! Map<String, dynamic>) continue;
            final destIdx = (raw['destinationIndex'] as num?)?.toInt();
            final distMeters = (raw['distanceMeters'] as num?)?.toDouble();
            if (destIdx != null && distMeters != null && distMeters > 0) {
              distances[destIdx] = distMeters;
            }
          }
          return distances;
        }
      } else {
        debugPrint(
          'RouteNavigationService computeRouteMatrix HTTP ${res.statusCode}: ${res.body}',
        );
      }
    } catch (e) {
      debugPrint('RouteNavigationService computeWalkingDistances error: $e');
    }

    return {};
  }

  /// Formats a distance in meters accurately for display (`850 m`, `1.34 km`, `12.4 km`).
  static String formatDistance(double meters) {
    if (meters < 1000) {
      return '${meters.round()} m';
    }
    if (meters < 10000) {
      return '${(meters / 1000.0).toStringAsFixed(2)} km';
    }
    return '${(meters / 1000.0).toStringAsFixed(1)} km';
  }

  Future<RouteLocation?> _reverseGeocodeNominatim(
    double lat,
    double lng,
  ) async {
    try {
      final url = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?format=jsonv2&lat=$lat&lon=$lng&zoom=18&addressdetails=1',
      );
      final res = await _client
          .get(url, headers: const {'User-Agent': 'RevivalStepTracker/1.0'})
          .timeout(const Duration(seconds: 5));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final displayName = (data['display_name'] as String?)?.trim();
        final rawName = (data['name'] as String?)?.trim();
        final addr = data['address'] as Map<String, dynamic>?;
        final road = (addr?['road'] as String?)?.trim();
        final suburb =
            (addr?['suburb'] as String?)?.trim() ??
            (addr?['neighbourhood'] as String?)?.trim();

        final title = (rawName != null && rawName.isNotEmpty)
            ? rawName
            : (road != null && road.isNotEmpty)
            ? road
            : (suburb != null && suburb.isNotEmpty)
            ? suburb
            : (displayName?.split(',').first.trim() ?? 'Selected Pin');

        return RouteLocation(
          name: title,
          address: displayName ?? title,
          latitude: lat,
          longitude: lng,
        );
      }
    } catch (e) {
      debugPrint('RouteNavigationService _reverseGeocodeNominatim error: $e');
    }
    return null;
  }

  Future<List<RouteLocation>> _searchViaNominatim(
    String query, {
    double? proximityLat,
    double? proximityLng,
  }) async {
    try {
      String viewboxParam = '';
      if (proximityLat != null && proximityLng != null) {
        const delta = 0.35;
        final left = proximityLng - delta;
        final right = proximityLng + delta;
        final top = proximityLat + delta;
        final bottom = proximityLat - delta;
        viewboxParam = '&viewbox=$left,$top,$right,$bottom';
      }

      final url = Uri.parse(
        'https://nominatim.openstreetmap.org/search'
        '?format=jsonv2&addressdetails=1&q=${Uri.encodeQueryComponent(query)}&limit=8$viewboxParam',
      );
      final res = await _client
          .get(url, headers: const {'User-Agent': 'RevivalStepTracker/1.0'})
          .timeout(const Duration(seconds: 6));

      if (res.statusCode == 200) {
        final items = jsonDecode(res.body) as List<dynamic>;
        final results = <RouteLocation>[];
        final seen = <String>{};
        for (final raw in items) {
          final item = raw as Map<String, dynamic>;
          final pLat = double.tryParse('${item['lat']}');
          final pLng = double.tryParse('${item['lon']}');
          if (pLat == null || pLng == null) continue;
          final displayName =
              (item['display_name'] as String?)?.trim() ?? query;
          final rawName = (item['name'] as String?)?.trim();
          final title = (rawName != null && rawName.isNotEmpty)
              ? rawName
              : displayName.split(',').first.trim();
          final resolvedTitle = title.isNotEmpty ? title : query;
          final dedupeKey =
              '${resolvedTitle.toLowerCase()}:${pLat.toStringAsFixed(4)},${pLng.toStringAsFixed(4)}';
          if (!seen.add(dedupeKey)) continue;

          final type = (item['type'] as String?)?.trim();
          final category = (item['category'] as String?)?.trim();
          final types = <String>[
            if (type != null && type.isNotEmpty) type,
            if (category != null && category.isNotEmpty && category != type)
              category,
          ];

          results.add(
            RouteLocation(
              name: resolvedTitle,
              address: displayName,
              latitude: pLat,
              longitude: pLng,
              placeId: item['place_id']?.toString(),
              types: types,
            ),
          );
        }
        return results;
      }
    } catch (e) {
      debugPrint('RouteNavigationService _searchViaNominatim error: $e');
    }
    return [];
  }

  Future<List<RouteLocation>> _searchViaGeocoding(
    String query, {
    double? proximityLat,
    double? proximityLng,
  }) async {
    final key = _geocodingKey;
    if (key.isEmpty) return [];

    String boundsParam = '';
    if (proximityLat != null && proximityLng != null) {
      const delta = 0.25; // ~27km viewport bias
      final swLat = proximityLat - delta;
      final swLng = proximityLng - delta;
      final neLat = proximityLat + delta;
      final neLng = proximityLng + delta;
      boundsParam = '&bounds=$swLat,$swLng|$neLat,$neLng';
    }

    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/geocode/json'
      '?address=${Uri.encodeQueryComponent(query)}'
      '$boundsParam&key=${Uri.encodeQueryComponent(key)}',
    );

    try {
      final res = await _client.get(url).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final results = data['results'] as List<dynamic>?;
        if (results != null && results.isNotEmpty) {
          final list = <RouteLocation>[];
          for (final raw in results.take(8)) {
            final item = raw as Map<String, dynamic>;
            final geometry = item['geometry'] as Map<String, dynamic>?;
            final loc = geometry?['location'] as Map<String, dynamic>?;
            final pLat = (loc?['lat'] as num?)?.toDouble();
            final pLng = (loc?['lng'] as num?)?.toDouble();
            if (pLat == null || pLng == null) continue;

            final formatted = item['formatted_address'] as String? ?? query;
            final name =
                _extractReadablePlaceName(item) ??
                formatted.split(',').first.trim();

            list.add(
              RouteLocation(
                name: name.isNotEmpty ? name : query,
                address: formatted,
                latitude: pLat,
                longitude: pLng,
              ),
            );
          }
          return list;
        }
      }
    } catch (e) {
      debugPrint('RouteNavigationService _searchViaGeocoding error: $e');
    }

    return [];
  }

  /// Returns nearby landmarks, parks, and places around ([lat], [lng]) using
  /// Google Places API (New) (`places:searchNearby`), falling back to
  /// OpenStreetMap Overpass API, then offline presets if unreachable.
  Future<List<RouteLocation>> getNearbyPlaces(double lat, double lng) async {
    final key = _placesKey;
    if (key.isNotEmpty) {
      final url = Uri.parse(
        'https://places.googleapis.com/v1/places:searchNearby',
      );
      final payload = {
        'includedTypes': [
          'park',
          'tourist_attraction',
          'church',
          'stadium',
          'athletic_field',
          'plaza',
        ],
        'maxResultCount': 8,
        'rankPreference': 'DISTANCE',
        'locationRestriction': {
          'circle': {
            'center': {'latitude': lat, 'longitude': lng},
            'radius': 5000.0,
          },
        },
      };

      try {
        final res = await _client
            .post(
              url,
              headers: {
                'Content-Type': 'application/json',
                'X-Goog-Api-Key': key,
                'X-Goog-FieldMask':
                    'places.id,places.displayName,places.formattedAddress,places.location,places.types',
              },
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 6));

        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final places = _parsePlacesResponse(data);
          if (places.isNotEmpty) return places;
        } else {
          debugPrint(
            'RouteNavigationService getNearbyPlaces HTTP ${res.statusCode}: ${res.body}',
          );
        }
      } catch (e) {
        debugPrint('RouteNavigationService getNearbyPlaces error: $e');
      }
    }

    final overpassPlaces = await _getNearbyViaOverpass(lat, lng);
    if (overpassPlaces.isNotEmpty) return overpassPlaces;

    return _generatePresetPlaces('', lat, lng);
  }

  Future<List<RouteLocation>> _getNearbyViaOverpass(
    double lat,
    double lng,
  ) async {
    try {
      final query =
          '''
[out:json][timeout:6];
(
  nwr(around:3000,$lat,$lng)[leisure~"^(park|garden|pitch|track)\$"][name];
  nwr(around:3000,$lat,$lng)[tourism~"^(attraction|viewpoint)\$"][name];
  nwr(around:3000,$lat,$lng)[amenity="place_of_worship"][name];
  nwr(around:3000,$lat,$lng)[place="square"][name];
);
out center 12;
''';
      final res = await _client
          .post(
            Uri.parse('https://overpass-api.de/api/interpreter'),
            headers: const {'User-Agent': 'RevivalStepTracker/1.0'},
            body: {'data': query},
          )
          .timeout(const Duration(seconds: 6));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final elements = data['elements'] as List<dynamic>?;
        if (elements == null || elements.isEmpty) return [];

        final places = <RouteLocation>[];
        final seen = <String>{};

        for (final raw in elements) {
          if (raw is! Map<String, dynamic>) continue;
          final tags = raw['tags'] as Map<String, dynamic>?;
          final name = (tags?['name'] as String?)?.trim();
          if (name == null || name.isEmpty) continue;

          final center = raw['center'] as Map<String, dynamic>?;
          final pLat = ((raw['lat'] ?? center?['lat']) as num?)?.toDouble();
          final pLng = ((raw['lon'] ?? center?['lon']) as num?)?.toDouble();
          if (pLat == null || pLng == null) continue;

          final dedupeKey =
              '${name.toLowerCase()}:${pLat.toStringAsFixed(4)},${pLng.toStringAsFixed(4)}';
          if (!seen.add(dedupeKey)) continue;

          final street = (tags?['addr:street'] as String?)?.trim();
          final suburb = (tags?['addr:suburb'] as String?)?.trim();
          final tagCategory =
              (tags?['leisure'] as String?) ??
              (tags?['tourism'] as String?) ??
              (tags?['amenity'] as String?) ??
              (tags?['place'] as String?);
          final formattedCategory = tagCategory
              ?.replaceAll('_', ' ')
              .split(' ')
              .where((w) => w.isNotEmpty)
              .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
              .join(' ');

          final addressParts = <String>[
            if (street != null && street.isNotEmpty) street,
            if (suburb != null && suburb.isNotEmpty) suburb,
          ];
          final address = addressParts.isNotEmpty
              ? addressParts.join(', ')
              : (formattedCategory ?? 'Nearby Landmark');

          final types = <String>[
            if (tagCategory != null && tagCategory.isNotEmpty) tagCategory,
          ];

          places.add(
            RouteLocation(
              name: name,
              address: address,
              latitude: pLat,
              longitude: pLng,
              placeId: 'osm_${raw['type']}_${raw['id']}',
              types: types,
            ),
          );
        }

        places.sort((a, b) {
          final da = Geolocator.distanceBetween(
            lat,
            lng,
            a.latitude,
            a.longitude,
          );
          final db = Geolocator.distanceBetween(
            lat,
            lng,
            b.latitude,
            b.longitude,
          );
          return da.compareTo(db);
        });

        return places.take(8).toList();
      }
    } catch (e) {
      debugPrint('RouteNavigationService _getNearbyViaOverpass error: $e');
    }
    return [];
  }

  /// Decodes a Google Encoded Polyline string into `[[lng, lat], ...]` pairs.
  static List<List<double>> decodeEncodedPolyline(String encoded) {
    final coords = <List<double>>[];
    int index = 0;
    final len = encoded.length;
    int lat = 0;
    int lng = 0;

    while (index < len) {
      int shift = 0;
      int result = 0;
      int byte;
      do {
        if (index >= len) return coords;
        byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      final dLat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lat += dLat;

      shift = 0;
      result = 0;
      do {
        if (index >= len) return coords;
        byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      final dLng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lng += dLng;

      coords.add([lng / 1e5, lat / 1e5]);
    }

    return coords;
  }

  /// Parses Google Routes API duration strings (e.g. `"842s"` or `"12.5s"`).
  static double? parseGoogleDurationSeconds(String? rawDuration) {
    if (rawDuration == null || rawDuration.isEmpty) return null;
    final cleaned = rawDuration.trim().replaceAll('s', '');
    return double.tryParse(cleaned);
  }

  List<RouteLocation> _parsePlacesResponse(Map<String, dynamic> data) {
    final rawPlaces = data['places'] as List<dynamic>?;
    if (rawPlaces == null || rawPlaces.isEmpty) return [];

    final list = <RouteLocation>[];
    final seen = <String>{};
    for (final item in rawPlaces) {
      final place = item as Map<String, dynamic>;
      final location = place['location'] as Map<String, dynamic>?;
      if (location == null) continue;

      final pLat = (location['latitude'] as num?)?.toDouble();
      final pLng = (location['longitude'] as num?)?.toDouble();
      if (pLat == null || pLng == null) continue;

      final displayName = place['displayName'] as Map<String, dynamic>?;
      final text = (displayName?['text'] as String?)?.trim();
      final address = (place['formattedAddress'] as String?)?.trim();
      final placeId = (place['id'] as String?)?.trim();
      final types =
          (place['types'] as List<dynamic>?)?.cast<String>() ?? const [];
      final resolvedName = (text != null && text.isNotEmpty)
          ? text
          : (address ?? 'Place');
      final dedupeKey = (placeId != null && placeId.isNotEmpty)
          ? placeId
          : '${resolvedName.toLowerCase()}:${pLat.toStringAsFixed(4)},${pLng.toStringAsFixed(4)}';
      if (!seen.add(dedupeKey)) continue;

      list.add(
        RouteLocation(
          name: resolvedName,
          address: address,
          latitude: pLat,
          longitude: pLng,
          placeId: placeId,
          types: types,
        ),
      );
    }
    return list;
  }

  String? _extractReadablePlaceName(Map<String, dynamic> geocodeResult) {
    final components = geocodeResult['address_components'] as List<dynamic>?;
    if (components == null) return null;

    const preferredTypes = [
      'point_of_interest',
      'establishment',
      'park',
      'premise',
      'route',
      'neighborhood',
      'sublocality',
      'locality',
    ];

    for (final targetType in preferredTypes) {
      for (final raw in components) {
        final comp = raw as Map<String, dynamic>;
        final types = (comp['types'] as List<dynamic>?)?.cast<String>() ?? [];
        if (types.contains(targetType)) {
          final longName = (comp['long_name'] as String?)?.trim();
          if (longName != null && longName.isNotEmpty) {
            return longName;
          }
        }
      }
    }
    return null;
  }

  /// Generates direct interpolated route with exact distance fallback.
  PlannedRoute _generateDirectRoute(
    RouteLocation start,
    RouteLocation destination,
  ) {
    const steps = 16;
    final coords = <List<double>>[];
    for (int i = 0; i <= steps; i++) {
      final t = i / steps;
      final lat = start.latitude + (destination.latitude - start.latitude) * t;
      final lng =
          start.longitude + (destination.longitude - start.longitude) * t;
      coords.add([lng, lat]);
    }

    final distance = Geolocator.distanceBetween(
      start.latitude,
      start.longitude,
      destination.latitude,
      destination.longitude,
    );

    return PlannedRoute(
      coordinates: coords,
      distanceMeters: distance,
      durationSeconds: distance / 1.4, // standard walking speed ~1.4 m/s
      start: start,
      destination: destination,
    );
  }

  List<RouteLocation> _generatePresetPlaces(
    String query,
    double? proximityLat,
    double? proximityLng,
  ) {
    final lat = proximityLat ?? GoogleMapsConfig.fallbackLatitude;
    final lng = proximityLng ?? GoogleMapsConfig.fallbackLongitude;

    final presets = [
      RouteLocation(
        name: 'City Central Park',
        address: 'Main Promenade & Green Trail',
        latitude: lat + 0.0095,
        longitude: lng + 0.0075,
      ),
      RouteLocation(
        name: 'Riverside Waterfront',
        address: 'Scenic River Run Path',
        latitude: lat + 0.0145,
        longitude: lng - 0.0080,
      ),
      RouteLocation(
        name: 'Cathedral Plaza',
        address: 'Historic Heritage Square',
        latitude: lat - 0.0085,
        longitude: lng + 0.0110,
      ),
      RouteLocation(
        name: 'Hilltop Viewpoint',
        address: 'Sunset Ridge Trail',
        latitude: lat + 0.0180,
        longitude: lng + 0.0160,
      ),
    ];

    if (query.trim().isEmpty) return presets;

    return presets
        .where(
          (p) =>
              p.name.toLowerCase().contains(query.toLowerCase()) ||
              (p.address?.toLowerCase().contains(query.toLowerCase()) ?? false),
        )
        .toList();
  }
}
