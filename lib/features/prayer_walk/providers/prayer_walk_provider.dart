import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../data/models/prayer_walk.dart';
import '../data/repositories/prayer_walk_repository.dart';
import '../services/walk_session_service.dart';
import '../services/pedometer_service.dart';
import '../services/gps_tracking_service.dart';

class PrayerWalkProvider extends ChangeNotifier {
  final WalkSessionService _sessionService;
  final PrayerWalkRepository _repository;

  StreamSubscription<PrayerWalk>? _walkSubscription;
  StreamSubscription<GpsUpdate>? _gpsSubscription;

  PrayerWalk? _currentWalk;
  PrayerWalk? get currentWalk => _currentWalk;

  List<PrayerWalk> _historyWalks = [];
  List<PrayerWalk> get historyWalks => _historyWalks;

  final List<LatLng> _liveRoutePoints = [];
  List<LatLng> get liveRoutePoints => List.unmodifiable(_liveRoutePoints);

  double _currentHeading = 0.0;
  double get currentHeading => _currentHeading;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  bool get isTracking => _sessionService.isTracking;
  bool get isPaused => _sessionService.isPaused;
  int get activeDurationSeconds => _sessionService.activeDurationSeconds;
  int get totalSteps => _currentWalk?.totalSteps ?? _sessionService.pedometerService.lastReportedSteps;
  double get distanceMeters => _currentWalk?.distanceMeters ?? _sessionService.gpsService.totalDistanceMeters;
  double get distanceKm => distanceMeters / 1000.0;

  PedometerStatus get pedometerStatus => _sessionService.pedometerService.status;

  PrayerWalkProvider({
    WalkSessionService? sessionService,
    PrayerWalkRepository? repository,
  })  : _sessionService = sessionService ?? WalkSessionService(),
        _repository = repository ?? PrayerWalkRepository() {
    _init();
  }

  void _init() {
    _walkSubscription = _sessionService.walkUpdates.listen((walk) {
      _currentWalk = walk;
      notifyListeners();
    });

    _gpsSubscription = _sessionService.gpsService.gpsStream.listen((gps) {
      _liveRoutePoints.add(gps.position);
      if (gps.heading != null) {
        _currentHeading = gps.heading!;
      }
      notifyListeners();
    });

    loadHistory();
    restoreSessionIfAny();
  }

  Future<void> loadHistory() async {
    try {
      _historyWalks = await _repository.getAllWalks();
      notifyListeners();
    } catch (e) {
      debugPrint('Error loading walk history: $e');
    }
  }

  Future<void> restoreSessionIfAny() async {
    try {
      final restored = await _sessionService.restoreActiveSession();
      if (restored != null) {
        _currentWalk = restored;
        // Load existing locations for route
        final locations = await _repository.getLocations(restored.id);
        _liveRoutePoints.clear();
        _liveRoutePoints.addAll(locations.map((l) => LatLng(l.latitude, l.longitude)));
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error restoring session: $e');
    }
  }

  Future<bool> startWalk({String? userId}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      // 1. Check pedometer hardware and permissions
      final pedometerAvailable = await _sessionService.pedometerService.isStepCountingAvailable();
      if (!pedometerAvailable) {
        _errorMessage = 'Step counter hardware is unavailable on this device. Tracking distance only.';
      } else {
        final pedometerPermGranted = await _sessionService.pedometerService.requestPermissions();
        if (!pedometerPermGranted) {
          _errorMessage = 'Motion tracking permission is required for accurate step counting.';
        }
      }

      // 2. Check GPS permissions
      final gpsPermGranted = await _sessionService.gpsService.checkAndRequestPermissions();
      if (!gpsPermGranted) {
        _errorMessage = 'Location permissions are required to map your prayer walk.';
      }

      _liveRoutePoints.clear();
      _currentWalk = await _sessionService.startWalk(userId: userId);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _isLoading = false;
      _errorMessage = 'Failed to start prayer walk: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> pauseWalk() async {
    await _sessionService.pauseWalk();
    notifyListeners();
  }

  Future<void> resumeWalk() async {
    await _sessionService.resumeWalk();
    notifyListeners();
  }

  Future<PrayerWalk?> finishWalk() async {
    _isLoading = true;
    notifyListeners();

    try {
      final finished = await _sessionService.finishWalk();
      _currentWalk = finished;
      await loadHistory();
      _isLoading = false;
      notifyListeners();
      return finished;
    } catch (e) {
      _isLoading = false;
      _errorMessage = 'Failed to finish walk: $e';
      notifyListeners();
      return null;
    }
  }

  @override
  void dispose() {
    _walkSubscription?.cancel();
    _gpsSubscription?.cancel();
    _sessionService.dispose();
    super.dispose();
  }
}
