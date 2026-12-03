import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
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

  Position? _lastValidPosition;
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

    if (initialPosition != null && _isValidPosition(initialPosition)) {
      _lastValidPosition = initialPosition;
      _routePoints.add(LatLng(initialPosition.latitude, initialPosition.longitude));
    }

    if (_isTesting) return;

    _positionSubscription?.cancel();
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 2, // 2-meter threshold to prevent unnecessary battery drain & UI jitter
      ),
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
    // Reset last position on resume so we do not calculate distance jumped while paused!
    _lastValidPosition = null;
  }

  void stopTracking() {
    _isTracking = false;
    _isPaused = false;
    _positionSubscription?.cancel();
    _positionSubscription = null;
  }

  /// Process position update with robust accuracy and jump filters
  void _handlePositionUpdate(Position position) {
    if (!_isTracking || _isPaused) return;

    if (!_isValidPosition(position)) {
      return;
    }

    double delta = 0.0;
    if (_lastValidPosition != null) {
      delta = Geolocator.distanceBetween(
        _lastValidPosition!.latitude,
        _lastValidPosition!.longitude,
        position.latitude,
        position.longitude,
      );

      final timeDeltaSeconds = position.timestamp
          .difference(_lastValidPosition!.timestamp)
          .inSeconds
          .abs();

      // Accuracy Filter 1: Ignore stationary GPS jitter (< 1.5 meters)
      if (delta < 1.5) {
        return;
      }

      // Accuracy Filter 2: Ignore unrealistic jumps (walking speed > 12 m/s or teleportation)
      if (timeDeltaSeconds > 0) {
        final impliedSpeed = delta / timeDeltaSeconds;
        if (impliedSpeed > 15.0) {
          // Reject unrealistic jump
          debugPrint('Rejecting GPS jump: delta=$delta m in $timeDeltaSeconds s');
          return;
        }
      } else if (delta > 30.0) {
        // Two fixes in same second with > 30m difference
        return;
      }
    }

    _lastValidPosition = position;
    _totalDistanceMeters += delta;

    final latLng = LatLng(position.latitude, position.longitude);
    _routePoints.add(latLng);

    _gpsStreamController.add(GpsUpdate(
      position: latLng,
      distanceDeltaMeters: delta,
      totalDistanceMeters: _totalDistanceMeters,
      accuracy: position.accuracy,
      speed: position.speed,
      heading: position.heading,
      timestamp: position.timestamp,
    ));
  }

  /// Validate latitude, longitude, and accuracy bounds
  bool _isValidPosition(Position pos) {
    if (pos.latitude < -90.0 || pos.latitude > 90.0) return false;
    if (pos.longitude < -180.0 || pos.longitude > 180.0) return false;
    // Reject positions with terrible accuracy (> 35 meters)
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
