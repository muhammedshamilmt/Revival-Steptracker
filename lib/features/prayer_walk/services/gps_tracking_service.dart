import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../../run/route_progress_tracker.dart';
import '../../../run/run_controller.dart';
import '../data/models/walk_location.dart';

class GpsUpdate {
  final LatLng position;
  final double distanceDeltaMeters;
  final double totalDistanceMeters;
  final double? accuracy;
  final double? speed;
  final double? heading;
  final DateTime timestamp;

  GpsUpdate({
    required this.position,
    required this.distanceDeltaMeters,
    required this.totalDistanceMeters,
    this.accuracy,
    this.speed,
    this.heading,
    required this.timestamp,
  });
}

class GpsTrackingService {
  final StreamController<GpsUpdate> _gpsStreamController =
      StreamController<GpsUpdate>.broadcast();
  StreamSubscription<Position>? _positionSubscription;

  final List<LatLng> _routePoints = [];
  List<LatLng> get routePoints => List.unmodifiable(_routePoints);

  double _totalDistanceMeters = 0.0;
  double get totalDistanceMeters => _totalDistanceMeters;

  double _smoothedHeadingDeg = 0.0;
  double get smoothedHeadingDeg => _smoothedHeadingDeg;

  final GpsKalmanFilter _kalmanFilter = GpsKalmanFilter(qMetersPerSecond: 2.5);

  Position? _lastValidPosition;
  LatLng? _lastAcceptedLatLng;
  bool _isTracking = false;
  bool _isPaused = false;

  Stream<GpsUpdate> get gpsStream => _gpsStreamController.stream;

  bool get _isTesting =>
      !const bool.fromEnvironment('dart.vm.product') &&
      Platform.environment.containsKey('FLUTTER_TEST');

  /// Check and request location permissions
  Future<bool> checkAndRequestPermissions() async {
    if (_isTesting) return true;

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return false;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  /// Start recording GPS coordinates and calculating walking distance
  Future<void> startTracking({Position? initialPosition}) async {
    _isTracking = true;
    _isPaused = false;
    _routePoints.clear();
    _totalDistanceMeters = 0.0;
    _lastValidPosition = null;
    _lastAcceptedLatLng = null;
    _smoothedHeadingDeg = 0.0;
    _kalmanFilter.reset();

    if (initialPosition != null && _isValidPosition(initialPosition)) {
      _lastValidPosition = initialPosition;
      final start = LatLng(initialPosition.latitude, initialPosition.longitude);
      _lastAcceptedLatLng = start;
      _routePoints.add(start);
    }

    if (_isTesting) return;

    _positionSubscription?.cancel();

    final LocationSettings locationSettings;
    if (defaultTargetPlatform == TargetPlatform.android) {
      locationSettings = AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 2,
        intervalDuration: const Duration(seconds: 1),
        maxUpdateAge: const Duration(seconds: 1),
      );
    } else if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      locationSettings = AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        activityType: ActivityType.fitness,
        distanceFilter: 2,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    } else {
      locationSettings = const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 2,
      );
    }

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen(
      _handlePositionUpdate,
      onError: (err) {
        debugPrint('GPS stream error: $err');
      },
    );
  }

  void pauseTracking() {
    _isPaused = true;
  }

  void resumeTracking() {
    _isPaused = false;
    // Reset anchor & Kalman filter on resume so no distance jump accumulates while paused
    _lastValidPosition = null;
    _lastAcceptedLatLng = null;
    _kalmanFilter.reset();
  }

  void stopTracking() {
    _isTracking = false;
    _isPaused = false;
    _positionSubscription?.cancel();
    _positionSubscription = null;
  }

  /// Process position update with accuracy, teleport, Kalman smoothing, and heading fusion
  void _handlePositionUpdate(Position position) {
    if (!_isTracking || _isPaused) return;

    if (!_isValidPosition(position)) {
      return;
    }

    if (_lastValidPosition != null) {
      final rawDelta = Geolocator.distanceBetween(
        _lastValidPosition!.latitude,
        _lastValidPosition!.longitude,
        position.latitude,
        position.longitude,
      );

      final timeDeltaSeconds = position.timestamp
              .difference(_lastValidPosition!.timestamp)
              .inMilliseconds
              .abs() /
          1000.0;

      // Accuracy Filter 1: Ignore stationary GPS jitter (< 1.5 meters)
      if (rawDelta < 1.5) {
        return;
      }

      // Accuracy Filter 2: Ignore unrealistic jumps (> 15 m/s teleportation)
      if (timeDeltaSeconds > 0) {
        final impliedSpeed = rawDelta / timeDeltaSeconds;
        if (impliedSpeed > 15.0) {
          debugPrint(
            'Rejecting GPS jump: delta=$rawDelta m in $timeDeltaSeconds s',
          );
          return;
        }
      } else if (rawDelta > 30.0) {
        return;
      }
    }

    final filtered = _kalmanFilter.process(
      lat: position.latitude,
      lng: position.longitude,
      accuracyM: position.accuracy > 0 ? position.accuracy : 8.0,
      timestamp: position.timestamp,
    );

    final latLng = LatLng(filtered.lat, filtered.lng);
    double delta = 0.0;
    if (_lastAcceptedLatLng != null) {
      delta = Geolocator.distanceBetween(
        _lastAcceptedLatLng!.latitude,
        _lastAcceptedLatLng!.longitude,
        latLng.latitude,
        latLng.longitude,
      );
      if (delta < 1.0) return;
    }

    // Fuse heading smoothly across 0°/360° wraparound
    double? resolvedHeading;
    if (!position.heading.isNaN &&
        position.heading >= 0.0 &&
        position.speed >= 0.7) {
      resolvedHeading = position.heading;
    } else if (_lastAcceptedLatLng != null && delta >= 1.5) {
      resolvedHeading = RouteProgressTracker.computeBearing(
        _lastAcceptedLatLng!.latitude,
        _lastAcceptedLatLng!.longitude,
        latLng.latitude,
        latLng.longitude,
      );
    }

    if (resolvedHeading != null) {
      _smoothedHeadingDeg = _routePoints.isEmpty
          ? resolvedHeading
          : RouteProgressTracker.lerpBearing(
              _smoothedHeadingDeg,
              resolvedHeading,
              0.35,
            );
    }

    _lastValidPosition = position;
    _lastAcceptedLatLng = latLng;
    _totalDistanceMeters += delta;
    _routePoints.add(latLng);

    _gpsStreamController.add(
      GpsUpdate(
        position: latLng,
        distanceDeltaMeters: delta,
        totalDistanceMeters: _totalDistanceMeters,
        accuracy: position.accuracy,
        speed: position.speed,
        heading: _smoothedHeadingDeg,
        timestamp: position.timestamp,
      ),
    );
  }

  /// Validate latitude, longitude, and accuracy bounds
  bool _isValidPosition(Position pos) {
    if (pos.latitude < -90.0 || pos.latitude > 90.0) return false;
    if (pos.longitude < -180.0 || pos.longitude > 180.0) return false;
    if (pos.accuracy > 35.0) return false;
    return true;
  }

  WalkLocation createLocationModel(String walkId, LatLng pos, Position? rawPos) {
    return WalkLocation(
      id: '${walkId}_${DateTime.now().millisecondsSinceEpoch}',
      walkId: walkId,
      latitude: pos.latitude,
      longitude: pos.longitude,
      altitude: rawPos?.altitude,
      accuracy: rawPos?.accuracy,
      speed: rawPos?.speed,
      timestamp: DateTime.now(),
    );
  }

  void dispose() {
    _positionSubscription?.cancel();
    _gpsStreamController.close();
  }
}
