import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Centralized configuration for Google Maps Platform:
/// - Maps SDK for Android & iOS
/// - Routes API (v2)
/// - Places API (New)
/// - Geocoding API
/// - Roads API (optional free-run road snapping)
///
/// Keys are read from `.env` (via flutter_dotenv) with `--dart-define` fallback.
/// Never hardcode production API keys in source code.
class GoogleMapsConfig {
  static const String _placeholder = 'your_google_maps_api_key_here';

  static String _readKey(String envName, String defineValue) {
    try {
      final envVal = dotenv.env[envName]?.trim();
      if (envVal != null && envVal.isNotEmpty && envVal != _placeholder) {
        return envVal;
      }
    } catch (_) {
      // dotenv may not be initialized in unit tests
    }

    final trimmedDefine = defineValue.trim();
    if (trimmedDefine.isNotEmpty && trimmedDefine != _placeholder) {
      return trimmedDefine;
    }
    return '';
  }

  /// Primary shared Google Maps API key from `.env` or `--dart-define=GOOGLE_MAPS_API_KEY`.
  static String get apiKey => _readKey(
        'GOOGLE_MAPS_API_KEY',
        const String.fromEnvironment('GOOGLE_MAPS_API_KEY'),
      );

  /// Android-specific key override, falling back to [apiKey].
  static String get androidApiKey {
    final override = _readKey(
      'GOOGLE_MAPS_ANDROID_API_KEY',
      const String.fromEnvironment('GOOGLE_MAPS_ANDROID_API_KEY'),
    );
    return override.isNotEmpty ? override : apiKey;
  }

  /// iOS-specific key override, falling back to [apiKey].
  static String get iosApiKey {
    final override = _readKey(
      'GOOGLE_MAPS_IOS_API_KEY',
      const String.fromEnvironment('GOOGLE_MAPS_IOS_API_KEY'),
    );
    return override.isNotEmpty ? override : apiKey;
  }

  /// Web-service key for Routes API v2, Places API (New), Geocoding, and Roads API.
  static String get routesApiKey {
    final override = _readKey(
      'GOOGLE_MAPS_ROUTES_API_KEY',
      const String.fromEnvironment('GOOGLE_MAPS_ROUTES_API_KEY'),
    );
    return override.isNotEmpty ? override : apiKey;
  }

  static String get placesApiKey => routesApiKey;
  static String get geocodingApiKey => routesApiKey;
  static String get roadsApiKey => routesApiKey;

  static bool get hasApiKey => routesApiKey.isNotEmpty;

  // Initial overview zoom before flying into street level
  static const double overviewLatitude = 38.0;
  static const double overviewLongitude = -34.0;
  static const double overviewZoom = 2.5;

  // Local running focus zoom
  static const double localZoom = 16.5;
  static const double navigationZoom = 17.8;

  // Fallback initial location (Kerala, India) only if GPS is disabled
  static const double fallbackLatitude = 9.9312;
  static const double fallbackLongitude = 76.2673;

  // Secondary fallback initial location (San Francisco)
  static const double defaultLat = 37.7749;
  static const double defaultLng = -122.4194;

  /// Custom Dark Purple-Dusk JSON map style for Google Maps SDK.
  /// Designed for RevivalStep: deep obsidian-indigo terrain, crisp readable roads,
  /// warm glowing route contrast, and minimal POI clutter.
  static const String darkDuskMapStyle = r'''
[
  {
    "elementType": "geometry",
    "stylers": [{"color": "#111827"}]
  },
  {
    "elementType": "labels.icon",
    "stylers": [{"visibility": "off"}]
  },
  {
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#8E9AAF"}]
  },
  {
    "elementType": "labels.text.stroke",
    "stylers": [{"color": "#0B101B"}]
  },
  {
    "featureType": "administrative",
    "elementType": "geometry",
    "stylers": [{"color": "#2A354D"}]
  },
  {
    "featureType": "administrative.country",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#9FB0CE"}]
  },
  {
    "featureType": "administrative.locality",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#C5D2E8"}]
  },
  {
    "featureType": "landscape.man_made",
    "elementType": "geometry.fill",
    "stylers": [{"color": "#151D30"}]
  },
  {
    "featureType": "landscape.natural",
    "elementType": "geometry",
    "stylers": [{"color": "#121A2B"}]
  },
  {
    "featureType": "poi",
    "stylers": [{"visibility": "off"}]
  },
  {
    "featureType": "poi.park",
    "stylers": [{"visibility": "on"}]
  },
  {
    "featureType": "poi.park",
    "elementType": "geometry",
    "stylers": [{"color": "#142731"}]
  },
  {
    "featureType": "poi.park",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#5C8A7A"}]
  },
  {
    "featureType": "road",
    "elementType": "geometry.fill",
    "stylers": [{"color": "#232F46"}]
  },
  {
    "featureType": "road",
    "elementType": "geometry.stroke",
    "stylers": [{"color": "#182133"}]
  },
  {
    "featureType": "road",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#8A9BB8"}]
  },
  {
    "featureType": "road.local",
    "elementType": "geometry.fill",
    "stylers": [{"color": "#1F2A3F"}]
  },
  {
    "featureType": "road.arterial",
    "elementType": "geometry.fill",
    "stylers": [{"color": "#2D3B56"}]
  },
  {
    "featureType": "road.highway",
    "elementType": "geometry.fill",
    "stylers": [{"color": "#38466B"}]
  },
  {
    "featureType": "road.highway",
    "elementType": "geometry.stroke",
    "stylers": [{"color": "#1E2842"}]
  },
  {
    "featureType": "road.highway.controlled_access",
    "elementType": "geometry.fill",
    "stylers": [{"color": "#44537D"}]
  },
  {
    "featureType": "transit",
    "elementType": "geometry",
    "stylers": [{"color": "#1E2940"}]
  },
  {
    "featureType": "transit.station",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#7B8CA8"}]
  },
  {
    "featureType": "water",
    "elementType": "geometry",
    "stylers": [{"color": "#0A1220"}]
  },
  {
    "featureType": "water",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#4C6285"}]
  }
]
''';
}
