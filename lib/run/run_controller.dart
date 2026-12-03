import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'location_service.dart';
import 'run_models.dart';
import 'run_storage.dart';

class RunController extends ChangeNotifier {
  final LocationService locationService;
  final RunStorage storage;
  final TrackingConfig config;

  RunStatus _status = RunStatus.idle;
  RunStatus get status => _status;

  final List<TrackPoint> _trackPoints = [];
  List<TrackPoint> get trackPoints => List.unmodifiable(_trackPoints);

  TrackPoint? _lastAcceptedPoint;
  TrackPoint? get lastAcceptedPoint => _lastAcceptedPoint;

  double _totalDistanceMeters = 0.0;
  double get totalDistanceMeters => _totalDistanceMeters;
  double get totalDistanceKm => _totalDistanceMeters / 1000.0;

  int _movingTimeSeconds = 0;
  int get movingTimeSeconds => _movingTimeSeconds;
  Duration get movingDuration => Duration(seconds: _movingTimeSeconds);

  double _currentSpeedMs = 0.0;
  double get currentSpeedMs => _currentSpeedMs;
  double get currentSpeedKmh => _currentSpeedMs * 3.6;

  DateTime? _lastFixTime;
  Timer? _oneSecTicker;
  StreamSubscription<Position>? _positionSubscription;

  RunController({
    LocationService? locationService,
    RunStorage? storage,
    this.config = const TrackingConfig(),
  })  : locationService = locationService ?? LocationService(),
        storage = storage ?? RunStorage();

  bool get isRunning => _status == RunStatus.running;
  bool get isPaused => _status == RunStatus.paused;
  bool get isFinished => _status == RunStatus.finished;
  bool get isIdle => _status == RunStatus.idle;

  /// Current Pace in min/km
  double get currentPaceMinPerKm {
    if (_currentSpeedMs <= 0.2) return 0.0;
    return (1000.0 / _currentSpeedMs) / 60.0;
  }

  /// Average Pace in min/km
  double get averagePaceMinPerKm {
    if (totalDistanceKm <= 0.01 || _movingTimeSeconds <= 0) return 0.0;
    return (_movingTimeSeconds / 60.0) / totalDistanceKm;
  }

  /// Estimated calories burned (~60 kcal/km for standard adult runner)
  int get estimatedCalories => (totalDistanceKm * 62.0).round();

  /// Start a new run or begin tracking
  Future<void> start() async {
    if (_status == RunStatus.running) return;

    await storage.init();
    _status = RunStatus.running;
    _startTicker();

    _positionSubscription?.cancel();
    locationService.startLocationStream(
      distanceFilterM: config.distanceFilterM,
    );
    _positionSubscription = locationService.positionStream.listen(
      _handlePositionUpdate,
      onError: (err) {
        debugPrint('RunController position stream error: $err');
      },
    );

    notifyListeners();
  }

  /// Pause the current run
  void pause() {
    if (_status != RunStatus.running) return;

    _status = RunStatus.paused;
    _currentSpeedMs = 0.0;
    notifyListeners();
  }

  /// Resume a paused run
  void resume() {
    if (_status != RunStatus.paused) return;

    _status = RunStatus.running;
    // Reset last fix time so next point does not calculate distance or teleport jump during pause!
    _lastFixTime = DateTime.now();
    notifyListeners();
  }

  /// Restart the run from zero, clearing existing track
  Future<void> restart() async {
    _status = RunStatus.idle;
    _oneSecTicker?.cancel();
    _positionSubscription?.cancel();
    locationService.stopLocationStream();

    _totalDistanceMeters = 0.0;
    _movingTimeSeconds = 0;
    _currentSpeedMs = 0.0;
    _trackPoints.clear();
    _lastAcceptedPoint = null;
    _lastFixTime = null;

    await storage.clearCurrentRun();
    notifyListeners();
  }

  /// Finish the run and archive data
  Future<void> finish() async {
    if (_status == RunStatus.finished) return;

    _status = RunStatus.finished;
    _currentSpeedMs = 0.0;
    _oneSecTicker?.cancel();
    _positionSubscription?.cancel();
    locationService.stopLocationStream();

    final runId = DateTime.now().millisecondsSinceEpoch.toString();
    await storage.archiveRun(runId);

    notifyListeners();
  }

  /// 1-second ticker for moving time calculation and stale-fix speed zeroing
  void _startTicker() {
    _oneSecTicker?.cancel();
    _oneSecTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_status != RunStatus.running) return;

      // Auto-pause check: if enabled and runner is stopped, don't increment moving time
      if (!config.autoPause || _currentSpeedMs > 0.3) {
        _movingTimeSeconds++;
      }

      // Stale fix handling: if no GPS fix arrived for staleFixTimeoutSec, zero out speed
      if (_lastFixTime != null) {
        final secSinceFix =
            DateTime.now().difference(_lastFixTime!).inSeconds;
        if (secSinceFix >= config.staleFixTimeoutSec && _currentSpeedMs > 0) {
          _currentSpeedMs = 0.0;
          notifyListeners();
          return;
        }
      }

      notifyListeners();
    });
  }

  /// Process raw GPS fixes through accuracy, jitter, teleport, and exponential smoothing filters
  void _handlePositionUpdate(Position pos) {
    if (_status != RunStatus.running) return;

    // 1. Accuracy Filter: drop fixes with accuracy worse than threshold (e.g. > 25m)
    if (pos.accuracy > config.maxAccuracyM) {
      return;
    }

    // 2. Validate Coordinate Range
    if (pos.latitude < -90.0 || pos.latitude > 90.0) return;
    if (pos.longitude < -180.0 || pos.longitude > 180.0) return;

    final now = pos.timestamp;
    double stepDistanceMeters = 0.0;

    if (_lastAcceptedPoint != null) {
      stepDistanceMeters = Geolocator.distanceBetween(
        _lastAcceptedPoint!.latitude,
        _lastAcceptedPoint!.longitude,
        pos.latitude,
        pos.longitude,
      );

      // 3. Jitter Filter: ignore tiny steps (< minStepM, e.g. < 2m) to prevent distance inflation while standing
      if (stepDistanceMeters < config.minStepM) {
        return;
      }

      // 4. GPS Lock Refinement vs Teleport Filter:
      // When GPS satellite lock is initially acquired, accuracy improves dramatically (e.g. 50m -> 8m).
      // If the fix is significantly more accurate at session start, refine the starting anchor rather
      // than rejecting the true location as a teleport jump!
      final bool isInitialRefinement = _trackPoints.isEmpty &&
          _lastAcceptedPoint!.accuracy != null &&
          pos.accuracy < (_lastAcceptedPoint!.accuracy! * 0.85);

      if (isInitialRefinement) {
        // High-precision GPS lock acquired: replace initial coarse anchor before movement accumulates
        _lastAcceptedPoint = null;
        _totalDistanceMeters = 0.0;
        _trackPoints.clear();
        stepDistanceMeters = 0.0;
      } else {
        final timeDeltaSeconds =
            now.difference(_lastAcceptedPoint!.timestamp).inMilliseconds.abs() /
                1000.0;
        if (timeDeltaSeconds > 0) {
          final impliedSpeed = stepDistanceMeters / timeDeltaSeconds;
          if (impliedSpeed > config.maxSpeedMs) {
            debugPrint(
                'RunController: Dropping teleport fix: delta=$stepDistanceMeters m in $timeDeltaSeconds s ($impliedSpeed m/s)');
            return;
          }
        } else if (stepDistanceMeters > 30.0) {
          return;
        }
      }
    }

    // 5. Exponential Smoothing on Coordinates
    double smoothedLat = pos.latitude;
    double smoothedLng = pos.longitude;
    final alpha = config.routeSmoothing.clamp(0.05, 1.0);

    if (_lastAcceptedPoint != null) {
      smoothedLat =
          _lastAcceptedPoint!.latitude * (1 - alpha) + pos.latitude * alpha;
      smoothedLng =
          _lastAcceptedPoint!.longitude * (1 - alpha) + pos.longitude * alpha;
    }

    // 6. Exponential Smoothing on Speed
    final rawSpeed = pos.speed > 0 ? pos.speed : 0.0;
    _currentSpeedMs = _currentSpeedMs * (1 - alpha) + rawSpeed * alpha;
    _lastFixTime = DateTime.now();

    // Accumulate verified distance
    _totalDistanceMeters += stepDistanceMeters;

    final acceptedPoint = TrackPoint(
      latitude: smoothedLat,
      longitude: smoothedLng,
      altitude: pos.altitude,
      accuracy: pos.accuracy,
      speed: _currentSpeedMs,
      heading: pos.heading,
      timestamp: now,
      distanceFromPrevM: stepDistanceMeters,
    );

    _lastAcceptedPoint = acceptedPoint;
    _trackPoints.add(acceptedPoint);

    // Save to crash-safe storage
    storage.appendPoint(acceptedPoint);

    notifyListeners();
  }

  @override
  void dispose() {
    _oneSecTicker?.cancel();
    _positionSubscription?.cancel();
    locationService.dispose();
    storage.dispose();
    super.dispose();
  }
}
