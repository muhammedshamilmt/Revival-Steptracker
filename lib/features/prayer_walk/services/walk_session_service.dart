import 'dart:async';
import 'dart:io';
import 'package:uuid/uuid.dart';
import '../data/models/prayer_walk.dart';
import '../data/models/walk_segment.dart';
import '../data/repositories/prayer_walk_repository.dart';
import 'pedometer_service.dart';
import 'gps_tracking_service.dart';
import 'background_tracking_service.dart';

class WalkSessionService {
  final PedometerService pedometerService;
  final GpsTrackingService gpsService;
  final BackgroundTrackingService backgroundService;
  final PrayerWalkRepository repository;

  PrayerWalk? _currentWalk;
  PrayerWalk? get currentWalk => _currentWalk;

  WalkSegment? _currentSegment;
  int _currentSegmentIndex = 0;
  int _segmentStartSteps = 0;
  double _segmentStartDistance = 0.0;

  bool _isTracking = false;
  bool _isPaused = false;
  int _activeDurationSeconds = 0;
  Timer? _durationTimer;

  StreamSubscription<StepUpdate>? _stepSubscription;
  StreamSubscription<GpsUpdate>? _gpsSubscription;

  final StreamController<PrayerWalk> _walkUpdateController =
      StreamController<PrayerWalk>.broadcast();
  Stream<PrayerWalk> get walkUpdates => _walkUpdateController.stream;

  WalkSessionService({
    PedometerService? pedometerService,
    GpsTrackingService? gpsService,
    BackgroundTrackingService? backgroundService,
    PrayerWalkRepository? repository,
  })  : pedometerService = pedometerService ?? PedometerService(),
        gpsService = gpsService ?? GpsTrackingService(),
        backgroundService = backgroundService ?? BackgroundTrackingService(),
        repository = repository ?? PrayerWalkRepository();

  bool get isTracking => _isTracking;
  bool get isPaused => _isPaused;
  int get activeDurationSeconds => _activeDurationSeconds;

  /// Start a new prayer walk session
  Future<PrayerWalk> startWalk({String? userId}) async {
    final walkId = const Uuid().v4();
    final now = DateTime.now();
    final platform = Platform.isIOS ? 'iOS' : 'Android';

    _currentWalk = PrayerWalk(
      id: walkId,
      userId: userId,
      startedAt: now,
      status: 'active',
      platform: platform,
    );

    _isTracking = true;
    _isPaused = false;
    _activeDurationSeconds = 0;
    _currentSegmentIndex = 0;
    _segmentStartSteps = 0;
    _segmentStartDistance = 0.0;

    // 1. Save initial walk record locally
    await repository.saveWalk(_currentWalk!);

    // 2. Create initial segment
    _currentSegment = WalkSegment(
      id: const Uuid().v4(),
      walkId: walkId,
      segmentIndex: _currentSegmentIndex,
      startedAt: now,
    );
    await repository.saveSegment(_currentSegment!);

    // 3. Start Pedometer & GPS
    await pedometerService.startTracking(walkId);
    await gpsService.startTracking();

    // 4. Persist active state for recovery
    await backgroundService.persistActiveSession(
      walkId: walkId,
      isTracking: true,
      isPaused: false,
      startedAt: now,
    );

    // 5. Start active duration clock
    _startDurationTimer();

    // 6. Listen to live streams
    _subscribeToStreams(walkId);

    _walkUpdateController.add(_currentWalk!);
    return _currentWalk!;
  }

  /// Pause current prayer walk
  Future<void> pauseWalk() async {
    if (!_isTracking || _isPaused || _currentWalk == null) return;

    _isPaused = true;
    _durationTimer?.cancel();

    // Pause native pedometer & GPS
    await pedometerService.pauseTracking();
    gpsService.pauseTracking();

    final now = DateTime.now();

    // Close current segment
    if (_currentSegment != null) {
      final segSteps = pedometerService.lastReportedSteps - _segmentStartSteps;
      final segDistance = gpsService.totalDistanceMeters - _segmentStartDistance;

      final closedSegment = _currentSegment!.copyWith(
        finishedAt: now,
        steps: segSteps > 0 ? segSteps : 0,
        distanceMeters: segDistance > 0 ? segDistance : 0.0,
      );
      await repository.saveSegment(closedSegment);
    }

    _currentWalk = _currentWalk!.copyWith(
      status: 'paused',
      durationSeconds: _activeDurationSeconds,
      totalSteps: pedometerService.lastReportedSteps,
      distanceMeters: gpsService.totalDistanceMeters,
    );
    await repository.saveWalk(_currentWalk!);

    await backgroundService.persistActiveSession(
      walkId: _currentWalk!.id,
      isTracking: true,
      isPaused: true,
      startedAt: _currentWalk!.startedAt,
    );

    _walkUpdateController.add(_currentWalk!);
  }

  /// Resume paused prayer walk
  Future<void> resumeWalk() async {
    if (!_isTracking || !_isPaused || _currentWalk == null) return;

    _isPaused = false;
    final now = DateTime.now();

    // Resume native pedometer & GPS
    await pedometerService.resumeTracking();
    gpsService.resumeTracking();

    // Start new segment
    _currentSegmentIndex++;
    _segmentStartSteps = pedometerService.lastReportedSteps;
    _segmentStartDistance = gpsService.totalDistanceMeters;

    _currentSegment = WalkSegment(
      id: const Uuid().v4(),
      walkId: _currentWalk!.id,
      segmentIndex: _currentSegmentIndex,
      startedAt: now,
    );
    await repository.saveSegment(_currentSegment!);

    _currentWalk = _currentWalk!.copyWith(status: 'active');
    await repository.saveWalk(_currentWalk!);

    await backgroundService.persistActiveSession(
      walkId: _currentWalk!.id,
      isTracking: true,
      isPaused: false,
      startedAt: _currentWalk!.startedAt,
    );

    _startDurationTimer();
    _walkUpdateController.add(_currentWalk!);
  }

  /// Finish prayer walk and reconcile final steps and route
  Future<PrayerWalk> finishWalk() async {
    _durationTimer?.cancel();
    final now = DateTime.now();

    // Stop native services & reconcile authoritative final steps
    final finalSteps = await pedometerService.stopTracking();
    gpsService.stopTracking();

    _unsubscribeStreams();

    // Close final segment
    if (_currentSegment != null) {
      final segSteps = finalSteps - _segmentStartSteps;
      final segDistance = gpsService.totalDistanceMeters - _segmentStartDistance;

      final closedSegment = _currentSegment!.copyWith(
        finishedAt: now,
        steps: segSteps > 0 ? segSteps : 0,
        distanceMeters: segDistance > 0 ? segDistance : 0.0,
      );
      await repository.saveSegment(closedSegment);
    }

    final finishedWalk = _currentWalk!.copyWith(
      finishedAt: now,
      status: 'completed',
      totalSteps: finalSteps,
      distanceMeters: gpsService.totalDistanceMeters,
      durationSeconds: _activeDurationSeconds,
    );

    // Persist final walk locally
    await repository.saveWalk(finishedWalk);
    await backgroundService.clearActiveSession();

    _isTracking = false;
    _isPaused = false;
    _currentWalk = finishedWalk;

    // Asynchronously sync with Supabase backend
    unawaited(repository.syncPendingWalks());

    _walkUpdateController.add(finishedWalk);
    return finishedWalk;
  }

  /// Restore an interrupted session after app reopen or recovery
  Future<PrayerWalk?> restoreActiveSession() async {
    final sessionData = await backgroundService.getPersistedActiveSession();
    if (sessionData == null) return null;

    final walkId = sessionData['walkId'] as String;
    final persistedWalk = await repository.getWalk(walkId);
    if (persistedWalk == null || persistedWalk.status == 'completed') return null;

    _currentWalk = persistedWalk;
    _isTracking = true;
    _isPaused = sessionData['isPaused'] as bool? ?? false;
    _activeDurationSeconds = persistedWalk.durationSeconds;

    // Authoritative pedometer interval reconciliation from background
    final recoveredSteps = await pedometerService.reconcileIntervals();
    _currentWalk = _currentWalk!.copyWith(
      totalSteps: recoveredSteps,
    );

    _subscribeToStreams(walkId);

    if (!_isPaused) {
      _startDurationTimer();
    }

    _walkUpdateController.add(_currentWalk!);
    return _currentWalk;
  }

  void _startDurationTimer() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_isPaused && _isTracking) {
        _activeDurationSeconds++;
        if (_currentWalk != null) {
          _currentWalk = _currentWalk!.copyWith(
            durationSeconds: _activeDurationSeconds,
          );
          _walkUpdateController.add(_currentWalk!);
        }
      }
    });
  }

  void _subscribeToStreams(String walkId) {
    _unsubscribeStreams();

    _stepSubscription = pedometerService.stepStream.listen((update) {
      if (_currentWalk != null) {
        _currentWalk = _currentWalk!.copyWith(
          totalSteps: update.steps,
        );
        _walkUpdateController.add(_currentWalk!);
      }
    });

    _gpsSubscription = gpsService.gpsStream.listen((update) {
      if (_currentWalk != null) {
        _currentWalk = _currentWalk!.copyWith(
          distanceMeters: update.totalDistanceMeters,
        );
        _walkUpdateController.add(_currentWalk!);

        // Persist location point
        final loc = gpsService.createLocationModel(walkId, update.position, null);
        repository.saveLocation(loc);
      }
    });
  }

  void _unsubscribeStreams() {
    _stepSubscription?.cancel();
    _stepSubscription = null;
    _gpsSubscription?.cancel();
    _gpsSubscription = null;
  }

  void dispose() {
    _durationTimer?.cancel();
    _unsubscribeStreams();
    _walkUpdateController.close();
  }
}
