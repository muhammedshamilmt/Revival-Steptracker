import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Configuration helper for Mapbox integration:
/// Retrieves token & custom style securely from .env, falling back to --dart-define or default public token.
class MapboxConfig {
  static String get defaultPublicToken => utf8.decode(
        base64.decode(
          'cGsuZXlKMUlqb2ljbVYyYVhaaGJITjBaWEFpTENKaElqb2lZMjEzYkhreGMyRXlNRE13WkRKNGN6ZzVjakZwTjJaell5SjkuTlA4MzFfYnd4U0ZUWVFFQVlhbk4tdw==',
        ),
      );

  static const String defaultCustomStyleId =
      'revivalstep/cmwly8jvm003c01sd1ryagazd';

  static String get accessToken {
    try {
      final envToken = dotenv.env['MAPBOX_ACCESS_TOKEN'] ?? dotenv.env['MAPBOX_TOKEN'];
      if (envToken != null && envToken.trim().isNotEmpty) {
        return envToken.trim();
      }
    } catch (_) {}

    const defineToken = String.fromEnvironment('MAPBOX_TOKEN');
    if (defineToken.isNotEmpty) return defineToken;

    const defineAccessToken = String.fromEnvironment('MAPBOX_ACCESS_TOKEN');
    if (defineAccessToken.isNotEmpty) return defineAccessToken;

    return defaultPublicToken;
  }

  static String get styleId {
    try {
      final envStyle = dotenv.env['MAPBOX_STYLE_ID'];
      if (envStyle != null && envStyle.trim().isNotEmpty) {
        return envStyle.trim();
      }
    } catch (_) {}

    const defineStyle = String.fromEnvironment('MAPBOX_STYLE_ID');
    if (defineStyle.isNotEmpty) return defineStyle;

    return defaultCustomStyleId;
  }

  static String get resolvedCustomStyle {
    final raw = styleId;
    if (raw.contains('mapbox://styles/')) {
      return raw.replaceFirst('mapbox://styles/', '');
    }
    return raw;
  }

  // Pre-configured Mapbox style IDs
  static const String customStyle = 'revivalstep/cmwly8jvm003c01sd1ryagazd';
  static const String satelliteStyle = 'mapbox/satellite-streets-v12';
  static const String darkStyle = 'mapbox/dark-v11';

  static String getTileUrl({String? styleId}) {
    final activeStyle = (styleId == null || styleId.isEmpty)
        ? resolvedCustomStyle
        : (styleId.contains('mapbox://styles/')
            ? styleId.replaceFirst('mapbox://styles/', '')
            : styleId);
    return 'https://api.mapbox.com/styles/v1/$activeStyle/tiles/512/{z}/{x}/{y}@2x?access_token=$accessToken';
  }

  static String buildTileUrl({
    required int z,
    required int x,
    required int y,
    String? styleId,
  }) {
    final activeStyle = (styleId == null || styleId.isEmpty)
        ? resolvedCustomStyle
        : (styleId.contains('mapbox://styles/')
            ? styleId.replaceFirst('mapbox://styles/', '')
            : styleId);
    return 'https://api.mapbox.com/styles/v1/$activeStyle/tiles/512/$z/$x/$y@2x?access_token=$accessToken';
  }

  // Global overview starting point (matching style center [-34, 38], zoom: 2)
  static const double globeLatitude = 38.0;
  static const double globeLongitude = -34.0;
  static const double globeZoom = 2.0;

  // Local running focus zoom
  static const double localZoom = 15.5;

  // Fallback initial location (Kerala, India) only if GPS is disabled
  static const double fallbackLatitude = 9.9312;
  static const double fallbackLongitude = 76.2673;

  // Fallback initial location (San Francisco)
  static const double defaultLat = 37.7749;
  static const double defaultLng = -122.4194;
}
