import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../services/google_maps_config.dart';
import '../theme/app_colors.dart';
import 'nav_map_icons.dart';
import 'route_progress_tracker.dart';
import 'run_models.dart';

/// Encapsulates all Google Maps SDK interactions and reactive overlays:
/// - Native Google Maps light style with original places, POIs, labels, roads, and paths
/// - Clean Google-style directional navigation arrow marker (theme red inside white puck)
/// - Crisp solid theme-red (`AppColors.primary`) route polylines without glow/shadow/spread
/// - Split forward navigation: muted slate behind runner, solid theme red ahead,
///   and dashed theme-red road-connector bridge when slightly off-road
/// - Throttled follow camera that preserves user zoom level and prevents
///   Android SurfaceView `BLASTBufferQueue` frame flooding
class RunMapController extends ChangeNotifier {
  final TrackingConfig config;

  GoogleMapController? _googleMap;
  bool _spritesLoaded = false;
  bool _isFollowingPuck = false;
  bool _is3DEnabled = true;

  BitmapDescriptor? _destPinIcon;
  BitmapDescriptor? _destDotIcon;
  BitmapDescriptor? _notePinIcon;

  MapType _mapType = MapType.normal;
  EdgeInsets _mapPadding = EdgeInsets.zero;

  double? _userZoom;
  DateTime? _lastCameraAnimAt;
  static const Duration _cameraFollowThrottle = Duration(milliseconds: 1400);

  // Overlay sets rendered by GoogleMap widget
  final Map<PolylineId, Polyline> _polylines = {};
  final Map<MarkerId, Marker> _markers = {};

  // Free-run track polyline ID
  static const PolylineId freeRunCoreId = PolylineId('run_free_core');

  // Planned route split polyline IDs + dashed road connector
  static const PolylineId destPassedId = PolylineId('run_dest_passed');
  static const PolylineId destAheadNearId = PolylineId('run_dest_ahead_near');
  static const PolylineId roadConnectorId = PolylineId('run_road_connector');

  // Marker IDs (destination only; native Google Maps location dot is used for user)
  static const MarkerId destDotMarkerId = MarkerId('run_dest_dot');
  static const MarkerId destPinMarkerId = MarkerId('run_dest_pin');

  RunMapController({this.config = const TrackingConfig()});

  GoogleMapController? get googleMap => _googleMap;
  bool get isReady => _googleMap != null;
  bool get isFollowing => _isFollowingPuck;
  bool get is3DEnabled => _is3DEnabled;

  double get _activeTilt => _is3DEnabled ? _clampedTilt(config.duskPitch) : 0.0;

  MapType get mapType => _mapType;
  // Use native Google Maps light style so all original POIs, labels, roads, and footpaths remain visible
  String? get mapStyle => null;
  EdgeInsets get mapPadding => _mapPadding;

  Set<Polyline> get polylines => Set.unmodifiable(_polylines.values);
  Set<Marker> get markers => Set.unmodifiable(_markers.values);
  Set<Circle> get circles => const {};

  /// Tracks user-selected zoom level so auto-follow never overrides manual pinch-zoom.
  void onCameraMove(CameraPosition position) {
    _userZoom = position.zoom;
  }

  /// Called when GoogleMap creates its native controller.
  Future<void> onMapCreated(GoogleMapController controller) async {
    _googleMap = controller;
    await _ensureSpritesLoaded();
    notifyListeners();
  }

  /// Pre-renders destination dot and teardrop pin sprites.
  Future<void> _ensureSpritesLoaded() async {
    if (_spritesLoaded) return;
    try {
      final results = await Future.wait([
        NavMapIcons.getDestinationPinDescriptor(),
        NavMapIcons.getDestinationDotDescriptor(),
        NavMapIcons.getNotePinDescriptor(),
      ]);
      _destPinIcon = results[0];
      _destDotIcon = results[1];
      _notePinIcon = results[2];
      _spritesLoaded = true;
    } catch (e) {
      debugPrint('RunMapController _ensureSpritesLoaded error: $e');
    }
  }

  /// Toggles between normal vector map and satellite hybrid view.
  void toggleMapType() {
    _mapType = _mapType == MapType.normal ? MapType.hybrid : MapType.normal;
    notifyListeners();
  }

  /// Toggles 3D extruded building tilt (60°) vs 2D top-down view (0°).
  Future<void> set3DEnabled(
    bool enabled, {
    required double lat,
    required double lng,
    double bearing = 0.0,
  }) async {
    _is3DEnabled = enabled;
    notifyListeners();
    if (_googleMap == null) return;

    try {
      final targetZoom = enabled
          ? math.max(_userZoom ?? 17.2, 17.0)
          : (_userZoom ?? 16.0);
      _lastCameraAnimAt = DateTime.now();
      await _googleMap!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(lat, lng),
            zoom: targetZoom,
            tilt: _activeTilt,
            bearing: bearing,
          ),
        ),
      );
    } catch (e) {
      debugPrint('RunMapController set3DEnabled error: $e');
    }
  }

  /// Smooth animated camera fly-in down to street-level 3D tilt.
  Future<void> flyInToLocation(
    double lat,
    double lng, {
    double? heading,
    int? durationMs,
    bool forwardOffset = false,
  }) async {
    _setForwardPadding(forwardOffset);
    if (_googleMap == null) return;

    try {
      final targetZoom =
          _userZoom ??
          (forwardOffset ? GoogleMapsConfig.navigationZoom : config.streetZoom);
      _lastCameraAnimAt = DateTime.now();
      await _googleMap!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(lat, lng),
            zoom: targetZoom,
            tilt: _activeTilt,
            bearing: heading ?? 0.0,
          ),
        ),
      );
    } catch (e) {
      debugPrint('RunMapController flyInToLocation error: $e');
    }
  }

  /// Enables heading-up 3D follow camera aligned to the runner's direction.
  Future<void> enableFollowCamera({
    double? lat,
    double? lng,
    double? heading,
    bool forwardOffset = false,
  }) async {
    _isFollowingPuck = true;
    _setForwardPadding(forwardOffset);
    if (_googleMap == null || lat == null || lng == null) return;

    try {
      _lastCameraAnimAt = DateTime.now();
      await _googleMap!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(lat, lng),
            zoom:
                _userZoom ??
                (forwardOffset
                    ? GoogleMapsConfig.navigationZoom
                    : config.streetZoom),
            tilt: _activeTilt,
            bearing: heading ?? 0.0,
          ),
        ),
      );
    } catch (e) {
      debugPrint('RunMapController enableFollowCamera error: $e');
    }
  }

  /// Smoothly animate camera to current location.
  Future<void> flyToCurrent(
    double lat,
    double lng, {
    double? zoom,
    double? pitch,
    double? bearing,
    int durationMs = 1000,
  }) async {
    if (_googleMap == null) return;
    try {
      _lastCameraAnimAt = DateTime.now();
      await _googleMap!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(lat, lng),
            zoom: zoom ?? _userZoom ?? config.streetZoom,
            tilt: pitch != null ? _clampedTilt(pitch) : _activeTilt,
            bearing: bearing ?? 0.0,
          ),
        ),
      );
    } catch (e) {
      debugPrint('RunMapController flyToCurrent error: $e');
    }
  }

  /// Smoothly animates camera back out to overview zoom.
  Future<void> resetToGlobe({
    double? lat,
    double? lng,
    int durationMs = 2500,
  }) async {
    _isFollowingPuck = false;
    _userZoom = null;
    _setForwardPadding(false);
    if (_googleMap == null) return;

    try {
      _lastCameraAnimAt = DateTime.now();
      await _googleMap!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(
              lat ?? GoogleMapsConfig.fallbackLatitude,
              lng ?? GoogleMapsConfig.fallbackLongitude,
            ),
            zoom: GoogleMapsConfig.overviewZoom,
            tilt: 0.0,
            bearing: 0.0,
          ),
        ),
      );
    } catch (e) {
      debugPrint('RunMapController resetToGlobe error: $e');
    }
  }

  /// Toggles between 3D tilted perspective (60°) and 2D top-down view (0°).
  Future<double> togglePitch(
    double currentPitch, {
    required double lat,
    required double lng,
    double bearing = 0.0,
  }) async {
    final newPitch = currentPitch > 30.0 ? 0.0 : _clampedTilt(config.duskPitch);
    if (_googleMap == null) return newPitch;
    try {
      _lastCameraAnimAt = DateTime.now();
      await _googleMap!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(lat, lng),
            zoom: _userZoom ?? config.streetZoom,
            tilt: newPitch,
            bearing: bearing,
          ),
        ),
      );
    } catch (e) {
      debugPrint('RunMapController togglePitch error: $e');
    }
    return newPitch;
  }

  bool _canAnimateFollowNow() {
    if (_lastCameraAnimAt == null) return true;
    return DateTime.now().difference(_lastCameraAnimAt!) >=
        _cameraFollowThrottle;
  }

  /// Throttled follow camera for free-run tracking (no planned destination).
  Future<void> manualFollow(TrackPoint point) async {
    if (!_isFollowingPuck || _googleMap == null || !_canAnimateFollowNow()) {
      return;
    }

    try {
      _lastCameraAnimAt = DateTime.now();
      await _googleMap!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(point.latitude, point.longitude),
            zoom: _userZoom ?? config.streetZoom,
            tilt: _activeTilt,
            bearing: point.heading ?? 0.0,
          ),
        ),
      );
    } catch (e) {
      debugPrint('RunMapController manualFollow error: $e');
    }
  }

  /// Throttled forward-facing heading-up 3D navigation camera locked to the
  /// runner's snapped road position and forward route bearing.
  Future<void> followRouteForward(RouteProgressSnapshot progress) async {
    if (!_isFollowingPuck || _googleMap == null || !_canAnimateFollowNow()) {
      return;
    }

    try {
      _lastCameraAnimAt = DateTime.now();
      await _googleMap!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(progress.snappedLat, progress.snappedLng),
            zoom: _userZoom ?? GoogleMapsConfig.navigationZoom,
            tilt: _activeTilt,
            bearing: progress.forwardBearingDeg,
          ),
        ),
      );
    } catch (e) {
      debugPrint('RunMapController followRouteForward error: $e');
    }
  }

  /// Stops camera following when user pans, zooms manually, or pauses.
  void disableFollowCamera() {
    _isFollowingPuck = false;
  }

  /// Updates the solid theme-red free-run route polyline from recorded track points.
  Future<void> updateRoute(List<TrackPoint> points) async {
    final latLngs = points.map((p) => LatLng(p.latitude, p.longitude)).toList();
    _applyFreeRunPolylines(latLngs);
    notifyListeners();
  }

  /// Replaces the displayed free-run trail with road-snapped coordinates
  /// (`[[lng, lat], ...]`) returned by Google Roads API (`snapToRoads`).
  Future<void> updateSnappedFreeRunCoords(List<List<double>> coords) async {
    final latLngs = coords.map((c) => LatLng(c[1], c[0])).toList();
    _applyFreeRunPolylines(latLngs);
    notifyListeners();
  }

  void _applyFreeRunPolylines(List<LatLng> latLngs) {
    if (latLngs.length < 2) {
      _polylines.remove(freeRunCoreId);
      return;
    }

    _polylines[freeRunCoreId] = Polyline(
      polylineId: freeRunCoreId,
      points: latLngs,
      color: AppColors.primary,
      width: 5,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      jointType: JointType.round,
      zIndex: 2,
    );
  }

  /// Clears drawn free-run route polylines.
  Future<void> clearRoute() async {
    _polylines.remove(freeRunCoreId);
    notifyListeners();
  }

  /// Displays the planned Google Routes v2 destination route with split
  /// passed/forward polylines, theme-red destination dot, teardrop pin, and
  /// road-snapped directional navigation arrow.
  Future<void> setPlannedRoute(
    List<List<double>> coords, {
    double? destLat,
    double? destLng,
    String? destName,
    double? startLat,
    double? startLng,
  }) async {
    await _ensureSpritesLoaded();

    final anchorLat = startLat ?? (coords.isNotEmpty ? coords.first[1] : null);
    final anchorLng = startLng ?? (coords.isNotEmpty ? coords.first[0] : null);

    if (anchorLat != null && anchorLng != null && coords.length >= 2) {
      final initialProgress = RouteProgressTracker.computeProgress(
        routeCoords: coords,
        userLat: anchorLat,
        userLng: anchorLng,
      );
      _applyRouteProgressOverlays(initialProgress);
    } else if (coords.length >= 2) {
      final aheadLatLngs = coords.map((c) => LatLng(c[1], c[0])).toList();
      _applyForwardPolylines(aheadLatLngs);
    }

    if (destLat != null && destLng != null) {
      final destPos = LatLng(destLat, destLng);

      // Clean theme-red anchor dot directly on the route endpoint
      _markers[destDotMarkerId] = Marker(
        markerId: destDotMarkerId,
        position: destPos,
        icon:
            _destDotIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRose),
        anchor: const Offset(0.5, 0.5),
        flat: true,
        zIndexInt: 5,
      );

      // Teardrop theme-red flag pin floating cleanly above the road dot
      _markers[destPinMarkerId] = Marker(
        markerId: destPinMarkerId,
        position: destPos,
        icon:
            _destPinIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRose),
        anchor: const Offset(0.5, 1.0),
        infoWindow: InfoWindow(title: destName ?? 'Destination'),
        zIndexInt: 6,
      );
    }

    notifyListeners();
  }

  /// Live-updates the split route (muted grey behind user, solid theme-red ahead,
  /// dashed theme-red road-connector bridge if slightly off-road)
  /// and moves/rotates the directional navigation arrow forward along the road.
  Future<void> updateRouteProgress(RouteProgressSnapshot progress) async {
    await _ensureSpritesLoaded();
    _applyRouteProgressOverlays(progress);
    notifyListeners();
  }

  void _applyRouteProgressOverlays(RouteProgressSnapshot progress) {
    // 1. Passed/Traveled segment behind runner (clean muted grey)
    if (progress.completedCoordinates.length >= 2) {
      _polylines[destPassedId] = Polyline(
        polylineId: destPassedId,
        points: progress.completedCoordinates
            .map((c) => LatLng(c[1], c[0]))
            .toList(),
        color: const Color(0xB36B7280),
        width: 5,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        jointType: JointType.round,
        zIndex: 1,
      );
    } else {
      _polylines.remove(destPassedId);
    }

    // 2. Remaining/Forward segment ahead of runner (clean solid theme red)
    final remainingLatLngs = progress.remainingCoordinates
        .map((c) => LatLng(c[1], c[0]))
        .toList();
    _applyForwardPolylines(remainingLatLngs);

    // 3. Dashed road-connector bridge when slightly off the road centerline
    if (progress.roadConnectorCoordinates.length >= 2) {
      _polylines[roadConnectorId] = Polyline(
        polylineId: roadConnectorId,
        points: progress.roadConnectorCoordinates
            .map((c) => LatLng(c[1], c[0]))
            .toList(),
        color: AppColors.primary,
        width: 3,
        patterns: [PatternItem.dash(10), PatternItem.gap(8)],
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        zIndex: 4,
      );
    } else {
      _polylines.remove(roadConnectorId);
    }
  }

  void _applyForwardPolylines(List<LatLng> remainingLatLngs) {
    if (remainingLatLngs.length < 2) {
      _polylines.remove(destAheadNearId);
      return;
    }

    _polylines[destAheadNearId] = Polyline(
      polylineId: destAheadNearId,
      points: remainingLatLngs,
      color: AppColors.primary,
      width: 5,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      jointType: JointType.round,
      zIndex: 3,
    );
  }

  /// Clears planned destination route, road connector, and destination pin.
  Future<void> clearPlannedRoute() async {
    _setForwardPadding(false);

    _polylines.remove(destPassedId);
    _polylines.remove(destAheadNearId);
    _polylines.remove(roadConnectorId);
    _markers.remove(destDotMarkerId);
    _markers.remove(destPinMarkerId);
    notifyListeners();
  }

  /// Renders pinned walk note markers along the map.
  Future<void> setWalkNotes(List<WalkNote> notes) async {
    await _ensureSpritesLoaded();
    _markers.removeWhere((id, _) => id.value.startsWith('walk_note_'));
    for (final note in notes) {
      final markerId = MarkerId('walk_note_${note.id}');
      _markers[markerId] = Marker(
        markerId: markerId,
        position: LatLng(note.latitude, note.longitude),
        icon:
            _notePinIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueYellow),
        anchor: const Offset(0.5, 0.5),
        infoWindow: InfoWindow(title: 'Walk Note', snippet: note.text),
        zIndexInt: 7,
      );
    }
    notifyListeners();
  }

  /// Removes all walk note markers from the map.
  void clearWalkNotes() {
    _markers.removeWhere((id, _) => id.value.startsWith('walk_note_'));
    notifyListeners();
  }

  /// Smoothly frames camera to fit both start and destination points.
  Future<void> frameRouteBounds(
    double startLat,
    double startLng,
    double endLat,
    double endLng, {
    int durationMs = 1500,
  }) async {
    _setForwardPadding(false);
    if (_googleMap == null) return;

    try {
      final south = math.min(startLat, endLat);
      final north = math.max(startLat, endLat);
      final west = math.min(startLng, endLng);
      final east = math.max(startLng, endLng);

      // Guard against identical start/end coordinates which throw in newLatLngBounds
      if ((north - south).abs() < 0.0002 && (east - west).abs() < 0.0002) {
        await flyToCurrent(startLat, startLng, zoom: 16.0, pitch: 0.0);
        return;
      }

      final bounds = LatLngBounds(
        southwest: LatLng(south, west),
        northeast: LatLng(north, east),
      );
      _lastCameraAnimAt = DateTime.now();
      await _googleMap!.animateCamera(
        CameraUpdate.newLatLngBounds(bounds, 96.0),
      );
    } catch (e) {
      debugPrint('RunMapController frameRouteBounds error: $e');
    }
  }

  void _setForwardPadding(bool forwardOffset) {
    final next = forwardOffset
        ? const EdgeInsets.only(top: 100, bottom: 240)
        : EdgeInsets.zero;
    if (_mapPadding != next) {
      _mapPadding = next;
      notifyListeners();
    }
  }

  /// Google Maps supports 0..67.5° tilt cleanly across Android and iOS.
  double _clampedTilt(double desired) => desired.clamp(0.0, 65.0);

  @override
  void dispose() {
    _googleMap?.dispose();
    _googleMap = null;
    super.dispose();
  }
}
