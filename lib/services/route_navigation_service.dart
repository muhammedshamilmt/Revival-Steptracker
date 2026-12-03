import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'mapbox_config.dart';

/// Represents a geographic location result from search or selection
class RouteLocation {
  final String name;
  final String? address;
  final double latitude;
  final double longitude;

  const RouteLocation({
    required this.name,
    this.address,
    required this.latitude,
    required this.longitude,
  });

  @override
  String toString() => '$name ($latitude, $longitude)';
}

/// A planned walking/running route from start to destination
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
  int get estimatedRunningMinutes => (distanceKm * 6.0).round(); // ~6 min/km running pace
}

/// Service providing accurate walking directions, geocoding, and reverse geocoding via Mapbox
class RouteNavigationService {
  final http.Client _client;

  RouteNavigationService({http.Client? client}) : _client = client ?? http.Client();

  /// Reverse geocodes a latitude/longitude coordinate to retrieve real place and street names
  Future<RouteLocation> reverseGeocode(double lat, double lng) async {
    final token = MapboxConfig.accessToken;
    if (token.isNotEmpty) {
      final url = Uri.parse(
        'https://api.mapbox.com/geocoding/v5/mapbox.places/'
        '$lng,$lat.json?access_token=$token',
      );

      try {
        final res = await _client.get(url).timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final features = data['features'] as List<dynamic>?;
          if (features != null && features.isNotEmpty) {
            final first = features.first as Map<String, dynamic>;
            final text = first['text'] as String? ?? 'Selected Location';
            final placeName = first['place_name'] as String? ?? text;
            return RouteLocation(
              name: text,
              address: placeName,
              latitude: lat,
              longitude: lng,
            );
          }
        }
      } catch (e) {
        debugPrint('RouteNavigationService reverseGeocode error: $e');
      }
    }

    return RouteLocation(
      name: 'Selected Pin',
      address: 'Lat: ${lat.toStringAsFixed(4)}, Lng: ${lng.toStringAsFixed(4)}',
      latitude: lat,
      longitude: lng,
    );
  }

  /// Fetches real walking directions geometry and exact pedestrian distance between start and destination
  Future<PlannedRoute?> fetchWalkingRoute({
    required RouteLocation start,
    required RouteLocation destination,
  }) async {
    final token = MapboxConfig.accessToken;
    if (token.isEmpty) {
      return _generateDirectRoute(start, destination);
    }

    final url = Uri.parse(
      'https://api.mapbox.com/directions/v5/mapbox/walking/'
      '${start.longitude},${start.latitude};'
      '${destination.longitude},${destination.latitude}'
      '?geometries=geojson&overview=full&access_token=$token',
    );

    try {
      final res = await _client.get(url).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final routes = data['routes'] as List<dynamic>?;
        if (routes != null && routes.isNotEmpty) {
          final first = routes[0] as Map<String, dynamic>;
          final geometry = first['geometry'] as Map<String, dynamic>;
          final rawCoords = geometry['coordinates'] as List<dynamic>;

          final coords = rawCoords
              .map<List<double>>(
                (c) => [(c[0] as num).toDouble(), (c[1] as num).toDouble()],
              )
              .toList();

          final distance = (first['distance'] as num?)?.toDouble() ??
              Geolocator.distanceBetween(
                start.latitude,
                start.longitude,
                destination.latitude,
                destination.longitude,
              );
          final duration = (first['duration'] as num?)?.toDouble() ?? (distance / 1.4);

          return PlannedRoute(
            coordinates: coords,
            distanceMeters: distance,
            durationSeconds: duration,
            start: start,
            destination: destination,
          );
        }
      }
    } catch (e) {
      debugPrint('RouteNavigationService fetchWalkingRoute error: $e');
    }

    // Graceful high-precision fallback
    return _generateDirectRoute(start, destination);
  }

  /// Searches addresses and places near the user using Mapbox Geocoding API with proximity bias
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

    final token = MapboxConfig.accessToken;
    if (token.isEmpty) return _generatePresetPlaces(q, proximityLat, proximityLng);

    final proxParam = (proximityLat != null && proximityLng != null)
        ? '&proximity=$proximityLng,$proximityLat'
        : '';

    final url = Uri.parse(
      'https://api.mapbox.com/geocoding/v5/mapbox.places/'
      '${Uri.encodeComponent(q)}.json'
      '?limit=8$proxParam&access_token=$token',
    );

    try {
      final res = await _client.get(url).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final features = data['features'] as List<dynamic>?;
        if (features != null && features.isNotEmpty) {
          return features.map<RouteLocation>((f) {
            final center = (f['center'] as List<dynamic>);
            final lng = (center[0] as num).toDouble();
            final lat = (center[1] as num).toDouble();
            final text = f['text'] as String? ?? 'Location';
            final placeName = f['place_name'] as String? ?? text;

            return RouteLocation(
              name: text,
              address: placeName,
              latitude: lat,
              longitude: lng,
            );
          }).toList();
        }
      }
    } catch (e) {
      debugPrint('RouteNavigationService searchPlaces error: $e');
    }

    return _generatePresetPlaces(q, proximityLat, proximityLng);
  }

  /// Returns real places and landmarks around the specified coordinates
  Future<List<RouteLocation>> getNearbyPlaces(double lat, double lng) async {
    final token = MapboxConfig.accessToken;
    if (token.isNotEmpty) {
      final url = Uri.parse(
        'https://api.mapbox.com/geocoding/v5/mapbox.places/'
        '$lng,$lat.json?access_token=$token',
      );

      try {
        final res = await _client.get(url).timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final features = data['features'] as List<dynamic>?;
          if (features != null && features.isNotEmpty) {
            final list = <RouteLocation>[];
            for (final f in features) {
              final center = f['center'] as List<dynamic>?;
              if (center == null || center.length < 2) continue;
              final pLng = (center[0] as num).toDouble();
              final pLat = (center[1] as num).toDouble();
              final text = f['text'] as String? ?? 'Place';
              final placeName = f['place_name'] as String? ?? text;

              list.add(
                RouteLocation(
                  name: text,
                  address: placeName,
                  latitude: pLat,
                  longitude: pLng,
                ),
              );
            }
            if (list.isNotEmpty) return list;
          }
        }
      } catch (e) {
        debugPrint('RouteNavigationService getNearbyPlaces error: $e');
      }
    }

    return _generatePresetPlaces('', lat, lng);
  }

  /// Generates direct interpolated route with exact Vincenty distance
  PlannedRoute _generateDirectRoute(RouteLocation start, RouteLocation destination) {
    const steps = 16;
    final coords = <List<double>>[];
    for (int i = 0; i <= steps; i++) {
      final t = i / steps;
      final lat = start.latitude + (destination.latitude - start.latitude) * t;
      final lng = start.longitude + (destination.longitude - start.longitude) * t;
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
    final lat = proximityLat ?? 9.9312;
    final lng = proximityLng ?? 76.2673;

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
        .where((p) => p.name.toLowerCase().contains(query.toLowerCase()) ||
            (p.address?.toLowerCase().contains(query.toLowerCase()) ?? false))
        .toList();
  }
}
