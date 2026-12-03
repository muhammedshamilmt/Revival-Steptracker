import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

class LocationService {
  StreamSubscription<Position>? _positionSubscription;
  final StreamController<Position> _controller =
      StreamController<Position>.broadcast();

  Stream<Position> get positionStream => _controller.stream;

  bool get _isTesting =>
      !const bool.fromEnvironment('dart.vm.product') &&
      Platform.environment.containsKey('FLUTTER_TEST');

  /// Check whether device location services (GPS) are enabled.
  Future<bool> isLocationServiceEnabled() async {
    if (_isTesting) return true;
    try {
      return await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      return false;
    }
  }

  /// Check if location permission is already granted.
  Future<bool> hasPermission() async {
    if (_isTesting) return true;
    try {
      final perm = await Geolocator.checkPermission();
      return perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  /// Request required location and notification permissions.
  /// Returns true if granted.
  Future<bool> requestPermission() async {
    if (_isTesting) return true;

    try {
      // 1. If permission is ALREADY granted, return true immediately!
      // NEVER redirect the user to system settings or re-request if already permitted.
      final currentPerm = await Geolocator.checkPermission();
      if (currentPerm == LocationPermission.always ||
          currentPerm == LocationPermission.whileInUse) {
        return true;
      }

      // 2. Request Notification permission for Android 13+ foreground service if needed
      if (Platform.isAndroid) {
        try {
          final notifStatus = await Permission.notification.status;
          if (!notifStatus.isGranted) {
            await Permission.notification.request();
          }
        } catch (_) {}
      }

      // 3. Request location permission only if currently denied
      if (currentPerm == LocationPermission.denied) {
        final newPerm = await Geolocator.requestPermission();
        return newPerm == LocationPermission.whileInUse ||
            newPerm == LocationPermission.always;
      }

      return false;
    } catch (e) {
      debugPrint('LocationService requestPermission error: $e');
      return false;
    }
  }

  /// Open system app settings when permission was permanently denied.
  Future<bool> openAppSettings() async {
    return await Geolocator.openAppSettings();
  }

  /// Open device location settings.
  Future<bool> openLocationSettings() async {
    return await Geolocator.openLocationSettings();
  }

  /// Quick fix: fetch last known location if cached (~10ms).
  Future<Position?> getLastKnownPosition() async {
    if (_isTesting) return null;
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }

  /// Single high-accuracy fix with timeout.
  Future<Position?> getCurrentPosition({Duration? timeout}) async {
    if (_isTesting) {
      return Position(
        longitude: -122.4194,
        latitude: 37.7749,
        timestamp: DateTime.now(),
        accuracy: 5.0,
        altitude: 10.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 0.0,
        speedAccuracy: 0.0,
      );
    }

    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          timeLimit: timeout ?? const Duration(seconds: 8),
        ),
      );
    } catch (e) {
      debugPrint('LocationService getCurrentPosition error: $e');
      return null;
    }
  }

  /// Start continuous GPS streaming with platform-specific foreground options.
  void startLocationStream({int distanceFilterM = 2}) {
    if (_isTesting) return;

    _positionSubscription?.cancel();

    LocationSettings locationSettings;

    if (defaultTargetPlatform == TargetPlatform.android) {
      locationSettings = AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: distanceFilterM,
        forceLocationManager: false,
        intervalDuration: const Duration(seconds: 1),
        maxUpdateAge: const Duration(seconds: 1),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationText: "Recording your run route and metrics",
          notificationTitle: "Run Tracker Active",
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    } else if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      locationSettings = AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        activityType: ActivityType.fitness,
        distanceFilter: distanceFilterM,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    } else {
      locationSettings = LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: distanceFilterM,
      );
    }

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen(
      (pos) {
        if (!_controller.isClosed) {
          _controller.add(pos);
        }
      },
      onError: (err) {
        debugPrint('LocationService stream error: $err');
      },
    );
  }

  /// Stop the location stream.
  void stopLocationStream() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
  }

  void dispose() {
    stopLocationStream();
    _controller.close();
  }
}
