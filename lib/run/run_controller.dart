import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'location_service.dart';
import 'route_progress_tracker.dart';
import 'run_models.dart';
import 'run_storage.dart';

/// Lightweight 2D accuracy-weighted Kalman filter for GPS lat/lng smoothing.
/// Keeps crisp responsiveness on sharp turns when satellite accuracy is high
/// (~3–6m) while suppressing urban-canyon drift when accuracy degrades.
class GpsKalmanFilter {
  static const double _minAccuracyM = 1.0;

  double? _lat;
  double? _lng;
  double _variance = -1.0; // negative = uninitialized
  DateTime? _timestamp;

  /// Process noise parameter (m/s) representing expected runner agility.
  final double qMetersPerSecond;

  GpsKalmanFilter({this.qMetersPerSecond = 3.0});

  bool get isInitialized => _variance >= 0.0;

  void reset() {
    _lat = null;
    _lng = null;
    _variance = -1.0;
    _timestamp = null;
  }

  ({double lat, double lng}) process({
    required double lat,
    required double lng,
    required double accuracyM,
    required DateTime timestamp,
  }) {
    final clampedAcc = accuracyM < _minAccuracyM ? _minAccuracyM : accuracyM;

    if (_variance < 0.0 || _lat == null || _lng == null || _timestamp == null) {
      _lat = lat;
      _lng = lng;
      _variance = clampedAcc * clampedAcc;
      _timestamp = timestamp;
      return (lat: lat, lng: lng);
    }

    final dtSeconds =
        timestamp.difference(_timestamp!).inMilliseconds.abs() / 1000.0;
    if (dtSeconds > 0.0) {
      // Predict step: state uncertainty grows with time and runner agility
      _variance += dtSeconds * qMetersPerSecond * qMetersPerSecond;
      _timestamp = timestamp;
    }

    // Kalman gain K = variance / (variance + measurementVariance)
    final measurementVariance = clampedAcc * clampedAcc;
    final k = _variance / (_variance + measurementVariance);

    _lat = _lat! + k * (lat - _lat!);
    _lng = _lng! + k * (lng - _lng!);
    _variance = (1.0 - k) * _variance;

    return (lat: _lat!, lng: _lng!);
  }
}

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

  double _smoothedHeadingDeg = 0.0;
  double get smoothedHeadingDeg => _smoothedHeadingDeg;

  final GpsKalmanFilter _kalmanFilter = GpsKalmanFilter();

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

  /// Estimated calories burned (~62 kcal/km for standard adult runner)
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
    // Reset Kalman filter & last fix time so resuming does not cause a distance
    // jump or lag back to the pre-pause position.
    _kalmanFilter.reset();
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
    _smoothedHeadingDeg = 0.0;
    _trackPoints.clear();
    _lastAcceptedPoint = null;
    _lastFixTime = null;
    _kalmanFilter.reset();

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

  /// Exposed for unit testing or simulated GPS replay.
  @visibleForTesting
  void ingestPosition(Position pos) => _handlePositionUpdate(pos);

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

  /// Process raw GPS fixes through accuracy, teleport, Kalman smoothing, and
  /// course-over-ground heading fusion filters.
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
      final rawStep = Geolocator.distanceBetween(
        _lastAcceptedPoint!.latitude,
        _lastAcceptedPoint!.longitude,
        pos.latitude,
        pos.longitude,
      );

      // 3. Jitter Filter: ignore tiny steps (< minStepM) to prevent stationary drift
      if (rawStep < config.minStepM) {
        return;
      }

      // 4. GPS Lock Refinement vs Teleport Filter
      final bool isInitialRefinement = _trackPoints.length <= 1 &&
          _lastAcceptedPoint!.accuracy != null &&
          pos.accuracy < (_lastAcceptedPoint!.accuracy! * 0.75);

      if (isInitialRefinement) {
        _lastAcceptedPoint = null;
        _totalDistanceMeters = 0.0;
        _trackPoints.clear();
        _kalmanFilter.reset();
        stepDistanceMeters = 0.0;
      } else {
        final timeDeltaSeconds =
            now.difference(_lastAcceptedPoint!.timestamp).inMilliseconds.abs() /
                1000.0;
        if (timeDeltaSeconds > 0) {
          final impliedSpeed = rawStep / timeDeltaSeconds;
          if (impliedSpeed > config.maxSpeedMs) {
            debugPrint(
              'RunController: Dropping teleport fix: delta=$rawStep m in $timeDeltaSeconds s ($impliedSpeed m/s)',
            );
            return;
          }
        } else if (rawStep > 30.0) {
          return;
        }
      }
    }

    // 5. Accuracy-weighted 2D Kalman smoothing blended with config.routeSmoothing
    final kalman = _kalmanFilter.process(
      lat: pos.latitude,
      lng: pos.longitude,
      accuracyM: pos.accuracy > 0 ? pos.accuracy : 8.0,
      timestamp: now,
    );

    final alpha = config.routeSmoothing.clamp(0.05, 1.0);
    double smoothedLat = kalman.lat;
    double smoothedLng = kalman.lng;

    if (_lastAcceptedPoint != null) {
      // Recalculate true filtered step distance from last accepted point
      stepDistanceMeters = Geolocator.distanceBetween(
        _lastAcceptedPoint!.latitude,
        _lastAcceptedPoint!.longitude,
        smoothedLat,
        smoothedLng,
      );
      if (stepDistanceMeters < config.minStepM * 0.5) {
        return;
      }
    }

    // 6. Smooth Speed (prefer hardware Doppler speed when valid, else implied speed)
    double measuredSpeed = pos.speed > 0 ? pos.speed : 0.0;
    if (measuredSpeed <= 0 && _lastAcceptedPoint != null) {
      final dt =
          now.difference(_lastAcceptedPoint!.timestamp).inMilliseconds.abs() /
              1000.0;
      if (dt > 0.2) {
        measuredSpeed = (stepDistanceMeters / dt).clamp(0.0, config.maxSpeedMs);
      }
    }
    _currentSpeedMs = _currentSpeedMs * (1 - alpha) + measuredSpeed * alpha;
    _lastFixTime = DateTime.now();

    // 7. Smooth Bearing Fusion (hardware heading when moving cleanly, else course-over-ground)
    double? resolvedHeading;
    final hasValidHardwareHeading =
        !pos.heading.isNaN && pos.heading >= 0.0 && pos.heading <= 360.0;
    if (hasValidHardwareHeading && _currentSpeedMs >= 0.8) {
      resolvedHeading = pos.heading;
    } else if (_lastAcceptedPoint != null && stepDistanceMeters >= 2.0) {
      resolvedHeading = RouteProgressTracker.computeBearing(
        _lastAcceptedPoint!.latitude,
        _lastAcceptedPoint!.longitude,
        smoothedLat,
        smoothedLng,
      );
    } else if (hasValidHardwareHeading) {
      resolvedHeading = pos.heading;
    }

    if (resolvedHeading != null) {
      _smoothedHeadingDeg = _trackPoints.isEmpty
          ? resolvedHeading
          : RouteProgressTracker.lerpBearing(
              _smoothedHeadingDeg,
              resolvedHeading,
              0.35,
            );
    }

    // Accumulate verified distance
    _totalDistanceMeters += stepDistanceMeters;

    final acceptedPoint = TrackPoint(
      latitude: smoothedLat,
      longitude: smoothedLng,
      altitude: pos.altitude,
      accuracy: pos.accuracy,
      speed: _currentSpeedMs,
      heading: _smoothedHeadingDeg,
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
