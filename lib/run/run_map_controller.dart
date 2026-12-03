import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'nav_map_icons.dart';
import 'route_progress_tracker.dart';
import 'run_models.dart';

/// Encapsulates all Mapbox SDK interactions:
/// - Globe projection & dramatic camera fly-in down to street level
/// - Purple dusk lighting preset and 3D extruded buildings with shadows
/// - Custom orange-red 3D directional navigation arrow puck
/// - Forward-navigation split route: muted dark grey behind user, glowing orange-to-red ahead
/// - Glowing destination route dot + orange teardrop pin + destination name label
/// - Forward-facing heading-up 3D camera following the runner along the route
class RunMapController {
  final TrackingConfig config;
  MapboxMap? _mapboxMap;
  bool _styleLoaded = false;
  bool _routeLayerAdded = false;
  bool _destLayersAdded = false;
  bool _spritesLoaded = false;
  bool _isFollowingPuck = false;
  RenderedMapSprite? _arrowSprite;

  // Free-run track layers
  static const String routeSourceId = 'run-tracker-route-source';
  static const String routeGlowLayerId = 'run-tracker-route-glow';
  static const String routeLineLayerId = 'run-tracker-route-line';

  // Planned route layers (split behind/ahead + destination pin + snapped arrow)
  static const String destPassedSourceId = 'run-dest-passed-source';
  static const String destPassedLineLayerId = 'run-dest-passed-line';

  static const String destRouteSourceId = 'run-dest-route-source';
  static const String destRouteGlowLayerId = 'run-dest-route-glow';
  static const String destRouteLineLayerId = 'run-dest-route-line';

  static const String destPointSourceId = 'run-dest-point-source';
  static const String destPointGlowLayerId = 'run-dest-point-glow';
  static const String destPointCircleLayerId = 'run-dest-point-circle';
  static const String destPinSymbolLayerId = 'run-dest-pin-symbol';

  static const String navArrowSourceId = 'run-nav-arrow-source';
  static const String navArrowLayerId = 'run-nav-arrow-layer';

  static const String navArrowImageId = 'nav-arrow-icon';
  static const String destPinImageId = 'dest-pin-icon';

  RunMapController({this.config = const TrackingConfig()});

  MapboxMap? get mapboxMap => _mapboxMap;
  bool get isReady => _mapboxMap != null && _styleLoaded;

  /// Called when MapWidget creates the MapboxMap controller.
  void onMapCreated(MapboxMap map) {
    _mapboxMap = map;
    _hideOrnaments();
  }

  /// Hide Mapbox Logo, Attribution watermark, Scalebar & Compass for a clean edge-to-edge look
  Future<void> _hideOrnaments() async {
    if (_mapboxMap == null) return;
    try {
      await _mapboxMap!.logo.updateSettings(
        LogoSettings(
          enabled: false,
          position: OrnamentPosition.BOTTOM_LEFT,
          marginBottom: -9999.0,
          marginLeft: -9999.0,
        ),
      );
      await _mapboxMap!.attribution.updateSettings(
        AttributionSettings(
          enabled: false,
          position: OrnamentPosition.BOTTOM_LEFT,
          marginBottom: -9999.0,
          marginLeft: -9999.0,
        ),
      );
      await _mapboxMap!.scaleBar.updateSettings(
        ScaleBarSettings(
          enabled: false,
          position: OrnamentPosition.TOP_LEFT,
          marginTop: -9999.0,
        ),
      );
      await _mapboxMap!.compass.updateSettings(
        CompassSettings(
          enabled: false,
          position: OrnamentPosition.TOP_RIGHT,
          marginTop: -9999.0,
        ),
      );
    } catch (e) {
      debugPrint('RunMapController watermark settings error: $e');
    }
  }

  /// Registers our custom high-DPI orange-red navigation arrow and teardrop pin with Mapbox Style.
  Future<void> _loadSprites() async {
    if (_mapboxMap == null || _spritesLoaded) return;
    try {
      final arrow = await NavMapIcons.getNavigationArrow();
      final pin = await NavMapIcons.getDestinationPin();
      _arrowSprite = arrow;

      await _mapboxMap!.style.addStyleImage(
        navArrowImageId,
        3.0,
        MbxImage(width: arrow.width, height: arrow.height, data: arrow.rgbaBytes),
        false,
        [],
        [],
        null,
      );

      await _mapboxMap!.style.addStyleImage(
        destPinImageId,
        3.0,
        MbxImage(width: pin.width, height: pin.height, data: pin.rgbaBytes),
        false,
        [],
        [],
        null,
      );

      _spritesLoaded = true;
    } catch (e) {
      debugPrint('RunMapController _loadSprites error: $e');
    }
  }

  /// Updates native Mapbox location puck visibility & styling.
  Future<void> _configureNativePuck({required bool enabled}) async {
    if (_mapboxMap == null) return;
    try {
      final arrowPng = _arrowSprite?.pngBytes;
      await _mapboxMap!.location.updateSettings(
        LocationComponentSettings(
          enabled: enabled,
          pulsingEnabled: enabled,
          pulsingColor: 0x4DFF5722, // Warm orange-red pulse
          pulsingMaxRadius: 24.0,
          showAccuracyRing: false,
          puckBearingEnabled: true,
          puckBearing: PuckBearing.HEADING,
          locationPuck: arrowPng != null
              ? LocationPuck(
                  locationPuck2D: LocationPuck2D(
                    topImage: arrowPng,
                  ),
                )
              : null,
        ),
      );
    } catch (e) {
      debugPrint('RunMapController _configureNativePuck error: $e');
    }
  }

  /// Called when the Mapbox Standard style is fully loaded.
  Future<void> onStyleLoaded(StyleLoadedEventData data) async {
    _styleLoaded = true;
    if (_mapboxMap == null) return;

    try {
      // 1. Configure Globe Projection
      await _mapboxMap!.style.setProjection(
        StyleProjection(name: StyleProjectionName.globe),
      );

      // 2. Configure Mapbox Standard Style: Purple Dusk & 3D Extruded Buildings
      try {
        await _mapboxMap!.style.setStyleImportConfigProperty(
          "basemap",
          "lightPreset",
          "dusk",
        );
        await _mapboxMap!.style.setStyleImportConfigProperty(
          "basemap",
          "show3dObjects",
          true,
        );
      } catch (e) {
        debugPrint('RunMapController: Style import config warning: $e');
      }

      // 3. Load Custom Orange-Red Navigation Sprites
      await _loadSprites();

      // 4. Enable Native Location Puck with Custom Directional Arrow
      await _configureNativePuck(enabled: true);

      // 5. Hide Mapbox Logo, Attribution watermark, Scalebar & Compass
      await _hideOrnaments();

      // 6. Initialize Free-Run Route Layers
      await _initRouteLayers();

      // 7. Initialize Destination Planned Forward-Navigation Route Layers
      await _initDestinationLayers();
    } catch (e) {
      debugPrint('RunMapController onStyleLoaded error: $e');
    }
  }

  /// Performs a smooth, cinematic fly-in from globe overview down to the runner's street
  Future<void> flyInToLocation(
    double lat,
    double lng, {
    double? heading,
    int? durationMs,
    bool forwardOffset = false,
  }) async {
    if (_mapboxMap == null) return;

    try {
      final camera = CameraOptions(
        center: Point(coordinates: Position(lng, lat)),
        zoom: config.streetZoom,
        pitch: config.duskPitch,
        bearing: heading ?? 0.0,
        padding: forwardOffset
            ? MbxEdgeInsets(top: 120, left: 0, bottom: 260, right: 0)
            : MbxEdgeInsets(top: 0, left: 0, bottom: 0, right: 0),
      );

      await _mapboxMap!.flyTo(
        camera,
        MapAnimationOptions(duration: durationMs ?? config.flyInDurationMs),
      );
    } catch (e) {
      debugPrint('RunMapController flyInToLocation error: $e');
    }
  }

  /// Enables follow camera tracking aligned to the runner's direction
  Future<void> enableFollowCamera({
    double? lat,
    double? lng,
    double? heading,
    bool forwardOffset = false,
  }) async {
    _isFollowingPuck = true;
    if (_mapboxMap == null) return;

    try {
      final camera = CameraOptions(
        center: (lat != null && lng != null)
            ? Point(coordinates: Position(lng, lat))
            : null,
        pitch: config.duskPitch,
        zoom: config.streetZoom,
        bearing: heading,
        padding: forwardOffset
            ? MbxEdgeInsets(top: 120, left: 0, bottom: 260, right: 0)
            : null,
      );
      await _mapboxMap!.setCamera(camera);
    } catch (e) {
      debugPrint('RunMapController enableFollowCamera error: $e');
    }
  }

  /// Smoothly fly or ease camera to current location
  Future<void> flyToCurrent(
    double lat,
    double lng, {
    double? zoom,
    double? pitch,
    double? bearing,
    int durationMs = 1000,
  }) async {
    if (_mapboxMap == null) return;
    try {
      final camera = CameraOptions(
        center: Point(coordinates: Position(lng, lat)),
        zoom: zoom ?? config.streetZoom,
        pitch: pitch ?? config.duskPitch,
        bearing: bearing ?? 0.0,
      );
      await _mapboxMap!.flyTo(
        camera,
        MapAnimationOptions(duration: durationMs),
      );
    } catch (e) {
      debugPrint('RunMapController flyToCurrent error: $e');
    }
  }

  /// Smoothly animate camera back to the 3D globe overview
  Future<void> resetToGlobe({int durationMs = 2500}) async {
    if (_mapboxMap == null) return;
    try {
      final camera = CameraOptions(
        zoom: 1.5,
        pitch: 0.0,
        bearing: 0.0,
        padding: MbxEdgeInsets(top: 0, left: 0, bottom: 0, right: 0),
      );
      await _mapboxMap!.flyTo(
        camera,
        MapAnimationOptions(duration: durationMs),
      );
    } catch (e) {
      debugPrint('RunMapController resetToGlobe error: $e');
    }
  }

  /// Toggle between 3D dramatic pitch (62°) and 2D top-down view (0°)
  Future<double> togglePitch(double currentPitch) async {
    if (_mapboxMap == null) return currentPitch;
    final newPitch = currentPitch > 30.0 ? 0.0 : config.duskPitch;
    try {
      await _mapboxMap!.setCamera(CameraOptions(pitch: newPitch));
    } catch (e) {
      debugPrint('RunMapController togglePitch error: $e');
    }
    return newPitch;
  }

  /// Manual follow camera fallback using easeTo for free-run tracking
  Future<void> manualFollow(TrackPoint point) async {
    if (!_isFollowingPuck || _mapboxMap == null) return;

    try {
      final camera = CameraOptions(
        center: Point(coordinates: Position(point.longitude, point.latitude)),
        zoom: config.streetZoom,
        pitch: config.duskPitch,
        bearing: point.heading ?? 0.0,
        padding: MbxEdgeInsets(top: 120, left: 0, bottom: 220, right: 0),
      );
      await _mapboxMap!.easeTo(
        camera,
        MapAnimationOptions(duration: 900),
      );
    } catch (e) {
      debugPrint('RunMapController manualFollow error: $e');
    }
  }

  /// Forward-facing heading-up 3D navigation camera locked to the runner's
  /// snapped route position and forward route bearing (arrow in lower portion,
  /// glowing orange-red turns stretching ahead).
  Future<void> followRouteForward(RouteProgressSnapshot progress) async {
    if (!_isFollowingPuck || _mapboxMap == null) return;

    try {
      final camera = CameraOptions(
        center: Point(
          coordinates: Position(progress.snappedLng, progress.snappedLat),
        ),
        zoom: 17.5,
        pitch: config.duskPitch,
        bearing: progress.forwardBearingDeg,
        padding: MbxEdgeInsets(top: 120, left: 0, bottom: 260, right: 0),
      );
      await _mapboxMap!.easeTo(
        camera,
        MapAnimationOptions(duration: 850),
      );
    } catch (e) {
      debugPrint('RunMapController followRouteForward error: $e');
    }
  }

  /// Stops camera following when user pans or pauses
  void disableFollowCamera() {
    _isFollowingPuck = false;
  }

  /// Initialize dual-layer glowing GeoJSON free-run route
  Future<void> _initRouteLayers() async {
    if (_mapboxMap == null || _routeLayerAdded) return;

    try {
      final emptyGeoJson = _createGeoJsonLine([]);

      final source = GeoJsonSource(
        id: routeSourceId,
        data: emptyGeoJson,
        lineMetrics: true,
      );
      await _mapboxMap!.style.addSource(source);

      // Layer 1: Warm Orange-Red Outer Glow
      final glowLayer = LineLayer(
        id: routeGlowLayerId,
        sourceId: routeSourceId,
        lineColor: 0x77FF4500,
        lineWidth: 14.0,
        lineBlur: 5.5,
        lineOpacity: 0.85,
        lineOcclusionOpacity: 0.5,
        lineCap: LineCap.ROUND,
        lineJoin: LineJoin.ROUND,
      );
      await _mapboxMap!.style.addLayer(glowLayer);

      // Layer 2: Vivid Orange-to-Red Gradient Core
      final lineLayer = LineLayer(
        id: routeLineLayerId,
        sourceId: routeSourceId,
        lineColor: 0xFFFF5518,
        lineGradientExpression: [
          'interpolate',
          ['linear'],
          ['line-progress'],
          0.0,
          '#FF7A1A',
          0.55,
          '#FF4518',
          1.0,
          '#FF1E38',
        ],
        lineWidth: 5.5,
        lineOcclusionOpacity: 0.85,
        lineCap: LineCap.ROUND,
        lineJoin: LineJoin.ROUND,
      );
      await _mapboxMap!.style.addLayer(lineLayer);

      _routeLayerAdded = true;
    } catch (e) {
      debugPrint('RunMapController _initRouteLayers error: $e');
    }
  }

  /// Update free-run route polyline on the map from recorded track points
  Future<void> updateRoute(List<TrackPoint> points) async {
    if (_mapboxMap == null || !_routeLayerAdded) return;

    try {
      final geoJson = _createGeoJsonLine(points);
      await _mapboxMap!.style.setStyleSourceProperty(
        routeSourceId,
        "data",
        geoJson,
      );
    } catch (e) {
      debugPrint('RunMapController updateRoute error: $e');
    }
  }

  /// Clear drawn free-run route from map
  Future<void> clearRoute() async {
    await updateRoute([]);
  }

  String _createGeoJsonLine(List<TrackPoint> points) {
    final coords = points.map((p) => [p.longitude, p.latitude]).toList();
    return _createGeoJsonFromCoords(coords);
  }

  String _createGeoJsonFromCoords(List<List<double>> coords) {
    if (coords.length < 2) {
      return jsonEncode({"type": "FeatureCollection", "features": []});
    }
    return jsonEncode({
      "type": "FeatureCollection",
      "features": [
        {
          "type": "Feature",
          "geometry": {
            "type": "LineString",
            "coordinates": coords,
          },
          "properties": {},
        }
      ]
    });
  }

  /// Initialize forward-navigation destination route layers:
  /// - Passed/behind muted dark grey trail
  /// - Forward glowing orange-to-red gradient line + soft warm glow
  /// - Destination route dot + teardrop pin + label
  /// - 3D map-aligned orange-red directional navigation arrow
  Future<void> _initDestinationLayers() async {
    if (_mapboxMap == null || _destLayersAdded) return;
    try {
      await _loadSprites();
      final emptyFc = jsonEncode({"type": "FeatureCollection", "features": []});

      // 1. Passed/Traveled Behind-User Route Segment (Muted Dark Grey)
      await _mapboxMap!.style.addSource(
        GeoJsonSource(
          id: destPassedSourceId,
          data: emptyFc,
          lineMetrics: true,
        ),
      );
      await _mapboxMap!.style.addLayer(
        LineLayer(
          id: destPassedLineLayerId,
          sourceId: destPassedSourceId,
          lineColor: 0xFF5A606B, // Muted dark slate grey matching reference
          lineWidth: 5.5,
          lineOpacity: 0.85,
          lineOcclusionOpacity: 0.6,
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );

      // 2. Forward/Remaining Route Segment (Glowing Orange -> Red Gradient)
      await _mapboxMap!.style.addSource(
        GeoJsonSource(
          id: destRouteSourceId,
          data: emptyFc,
          lineMetrics: true,
        ),
      );

      // 2a. Warm Orange Outer Glow underneath forward path
      await _mapboxMap!.style.addLayer(
        LineLayer(
          id: destRouteGlowLayerId,
          sourceId: destRouteSourceId,
          lineColor: 0x77FF4500, // Warm fiery orange glow
          lineWidth: 16.0,
          lineBlur: 6.5,
          lineOpacity: 0.85,
          lineOcclusionOpacity: 0.55,
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );

      // 2b. Vivid Orange-to-Red Gradient Core Line
      await _mapboxMap!.style.addLayer(
        LineLayer(
          id: destRouteLineLayerId,
          sourceId: destRouteSourceId,
          lineColor: 0xFFFF5518,
          lineGradientExpression: [
            'interpolate',
            ['linear'],
            ['line-progress'],
            0.0,
            '#FF7A1A', // Vibrant orange right ahead of arrow
            0.55,
            '#FF4518', // Fiery orange-red mid-route
            1.0,
            '#FF1E38', // Vivid red approaching destination
          ],
          lineWidth: 6.0,
          lineOcclusionOpacity: 0.90,
          lineCap: LineCap.ROUND,
          lineJoin: LineJoin.ROUND,
        ),
      );

      // 3. Destination Point Source (Dot + Glow + Teardrop Pin + Name Label)
      await _mapboxMap!.style.addSource(
        GeoJsonSource(
          id: destPointSourceId,
          data: emptyFc,
        ),
      );

      // 3a. Soft radial orange halo on route line under destination pin
      await _mapboxMap!.style.addLayer(
        CircleLayer(
          id: destPointGlowLayerId,
          sourceId: destPointSourceId,
          circleRadius: 16.0,
          circleBlur: 0.9,
          circleColor: 0x88FF5500,
        ),
      );

      // 3b. Crisp red-orange route dot with white border ring
      await _mapboxMap!.style.addLayer(
        CircleLayer(
          id: destPointCircleLayerId,
          sourceId: destPointSourceId,
          circleRadius: 6.5,
          circleColor: 0xFFFF2424,
          circleStrokeWidth: 2.6,
          circleStrokeColor: 0xFFFFFFFF,
        ),
      );

      // 3c. Teardrop orange destination pin + white label
      await _mapboxMap!.style.addLayer(
        SymbolLayer(
          id: destPinSymbolLayerId,
          sourceId: destPointSourceId,
          iconImage: destPinImageId,
          iconAnchor: IconAnchor.BOTTOM,
          iconOffset: [0.0, -4.0],
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
          textFieldExpression: ['get', 'name'],
          textSize: 13.5,
          textColor: 0xFFFFFFFF,
          textHaloColor: 0xDD0A0D14,
          textHaloWidth: 1.6,
          textAnchor: TextAnchor.TOP,
          textOffset: [0.0, 0.85],
        ),
      );

      // 4. Snapped Forward-Navigation Orange Directional Arrow (Topmost Layer)
      await _mapboxMap!.style.addSource(
        GeoJsonSource(
          id: navArrowSourceId,
          data: emptyFc,
        ),
      );

      await _mapboxMap!.style.addLayer(
        SymbolLayer(
          id: navArrowLayerId,
          sourceId: navArrowSourceId,
          iconImage: navArrowImageId,
          iconSize: 1.0,
          iconRotationAlignment: IconRotationAlignment.MAP,
          iconPitchAlignment: IconPitchAlignment.MAP,
          iconRotateExpression: ['get', 'bearing'],
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
      );

      _destLayersAdded = true;
    } catch (e) {
      debugPrint('RunMapController _initDestinationLayers error: $e');
    }
  }

  /// Displays the planned destination route with orange-red forward glow,
  /// destination pin + label, and directional navigation arrow at the start.
  Future<void> setPlannedRoute(
    List<List<double>> coords, {
    double? destLat,
    double? destLng,
    String? destName,
    double? startLat,
    double? startLng,
  }) async {
    if (_mapboxMap == null) return;
    try {
      if (!_destLayersAdded) {
        await _initDestinationLayers();
      }

      // Compute initial forward progress snapshot at start of route
      final anchorLat = startLat ?? (coords.isNotEmpty ? coords.first[1] : null);
      final anchorLng = startLng ?? (coords.isNotEmpty ? coords.first[0] : null);

      if (anchorLat != null && anchorLng != null && coords.length >= 2) {
        final initialProgress = RouteProgressTracker.computeProgress(
          routeCoords: coords,
          userLat: anchorLat,
          userLng: anchorLng,
        );
        await updateRouteProgress(initialProgress);
      } else {
        await _mapboxMap!.style.setStyleSourceProperty(
          destRouteSourceId,
          "data",
          _createGeoJsonFromCoords(coords),
        );
      }

      // Update destination dot + teardrop pin + name label
      if (destLat != null && destLng != null) {
        final pointGeoJson = jsonEncode({
          "type": "FeatureCollection",
          "features": [
            {
              "type": "Feature",
              "geometry": {
                "type": "Point",
                "coordinates": [destLng, destLat],
              },
              "properties": {
                "name": destName ?? 'Destination',
              },
            }
          ]
        });

        await _mapboxMap!.style.setStyleSourceProperty(
          destPointSourceId,
          "data",
          pointGeoJson,
        );
      }

      // Hide native puck while snapped 3D route navigation arrow is active
      await _configureNativePuck(enabled: false);
    } catch (e) {
      debugPrint('RunMapController setPlannedRoute error: $e');
    }
  }

  /// Live-updates the split route (muted grey behind user, glowing orange-red ahead)
  /// and moves/rotates the 3D directional navigation arrow forward along the route.
  Future<void> updateRouteProgress(RouteProgressSnapshot progress) async {
    if (_mapboxMap == null) return;
    try {
      if (!_destLayersAdded) {
        await _initDestinationLayers();
      }

      // 1. Update passed segment (grey behind user)
      await _mapboxMap!.style.setStyleSourceProperty(
        destPassedSourceId,
        "data",
        _createGeoJsonFromCoords(progress.completedCoordinates),
      );

      // 2. Update remaining segment (glowing orange-red ahead of user)
      await _mapboxMap!.style.setStyleSourceProperty(
        destRouteSourceId,
        "data",
        _createGeoJsonFromCoords(progress.remainingCoordinates),
      );

      // 3. Update directional orange-red navigation arrow position & forward bearing
      final arrowGeoJson = jsonEncode({
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "geometry": {
              "type": "Point",
              "coordinates": [progress.snappedLng, progress.snappedLat],
            },
            "properties": {
              "bearing": progress.forwardBearingDeg,
            },
          }
        ]
      });

      await _mapboxMap!.style.setStyleSourceProperty(
        navArrowSourceId,
        "data",
        arrowGeoJson,
      );
    } catch (e) {
      debugPrint('RunMapController updateRouteProgress error: $e');
    }
  }

  /// Clears planned destination route, arrow, and destination pin, restoring the native puck.
  Future<void> clearPlannedRoute() async {
    if (_mapboxMap == null) return;
    try {
      final empty = jsonEncode({"type": "FeatureCollection", "features": []});
      await _mapboxMap!.style.setStyleSourceProperty(destPassedSourceId, "data", empty);
      await _mapboxMap!.style.setStyleSourceProperty(destRouteSourceId, "data", empty);
      await _mapboxMap!.style.setStyleSourceProperty(destPointSourceId, "data", empty);
      await _mapboxMap!.style.setStyleSourceProperty(navArrowSourceId, "data", empty);
      await _configureNativePuck(enabled: true);
    } catch (e) {
      debugPrint('RunMapController clearPlannedRoute error: $e');
    }
  }

  /// Smoothly frames camera to fit both start and destination points
  Future<void> frameRouteBounds(
    double startLat,
    double startLng,
    double endLat,
    double endLng, {
    int durationMs = 1500,
  }) async {
    if (_mapboxMap == null) return;
    try {
      final centerLat = (startLat + endLat) / 2.0;
      final centerLng = (startLng + endLng) / 2.0;

      final dLat = (startLat - endLat).abs();
      final dLng = (startLng - endLng).abs();
      final maxDelta = math.max(dLat, dLng);

      double zoom = 14.8;
      if (maxDelta > 0.10) {
        zoom = 11.0;
      } else if (maxDelta > 0.04) {
        zoom = 12.8;
      } else if (maxDelta > 0.015) {
        zoom = 14.0;
      } else if (maxDelta < 0.005) {
        zoom = 15.8;
      }

      final bearing = RouteProgressTracker.computeBearing(
        startLat,
        startLng,
        endLat,
        endLng,
      );

      await _mapboxMap!.flyTo(
        CameraOptions(
          center: Point(coordinates: Position(centerLng, centerLat)),
          zoom: zoom,
          pitch: 48.0,
          bearing: bearing,
          padding: MbxEdgeInsets(top: 100, left: 40, bottom: 260, right: 40),
        ),
        MapAnimationOptions(duration: durationMs),
      );
    } catch (e) {
      debugPrint('RunMapController frameRouteBounds error: $e');
    }
  }

  /// Release map references
  void dispose() {
    _mapboxMap = null;
    _styleLoaded = false;
    _routeLayerAdded = false;
    _destLayersAdded = false;
    _spritesLoaded = false;
  }
}
