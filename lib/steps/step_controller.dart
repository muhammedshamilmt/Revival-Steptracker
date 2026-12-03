import 'dart:async';
import 'package:flutter/widgets.dart';
import 'step_models.dart';
import 'step_source.dart';
import 'step_source_factory.dart';

/// Single source of truth for daily step tracking:
/// - Enforces monotonic step accumulation within the day (cannot jump backwards)
/// - Automatically detects midnight day rollover and resets
/// - Refreshes on app resume (lifecycle observer)
/// - Computes distance (OS CoreMotion distance on iOS, height-based estimate on Android)
/// - Exposes permission, battery optimization, and sensor availability warnings
class StepController with ChangeNotifier, WidgetsBindingObserver {
  final StepSource _source;
  StreamSubscription<StepUpdate>? _subscription;

  int _stepsToday = 0;
  int _dailyGoal = 8000;
  double _heightCm = 170.0;
  double _distanceKm = 0.0;
  DateTime _currentDay = DateTime.now();
  StepAvailability _availability = StepAvailability.available;
  bool _isBatteryOptimized = false;
  bool _permissionDenied = false;
  bool _isInitialized = false;

  StepController({
    StepSource? source,
    int? dailyGoal,
    double? heightCm,
  })  : _source = source ?? StepSourceFactory.create(),
        _dailyGoal = dailyGoal ?? 8000,
        _heightCm = heightCm ?? 170.0 {
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {}
  }

  int get stepsToday => _stepsToday;
  int get dailyGoal => _dailyGoal;
  double get heightCm => _heightCm;
  double get distanceKm => _distanceKm;
  StepAvailability get availability => _availability;
  bool get isBatteryOptimized => _isBatteryOptimized;
  bool get permissionDenied => _permissionDenied;
  bool get isInitialized => _isInitialized;

  double get progress =>
      (_stepsToday / (_dailyGoal > 0 ? _dailyGoal : 8000)).clamp(0.0, 1.0);

  int get estimatedCalories => (_stepsToday * 0.04).round();

  /// Starts the step source and initial baseline sync
  Future<void> init() async {
    _currentDay = _dateOnly(DateTime.now());

    final hasPerm = await _source.checkPermission();
    if (!hasPerm) {
      final granted = await _source.requestPermission();
      if (!granted) {
        _permissionDenied = true;
        _availability = StepAvailability.permissionDenied;
        notifyListeners();
        return;
      }
    }
    _permissionDenied = false;

    _availability = await _source.checkAvailability();
    _isBatteryOptimized = await _source.isBatteryOptimized();

    await _source.init();

    // Initial baseline sync
    final initialSteps = await _source.getTodayStepCount();
    _onUpdate(
      StepUpdate(
        steps: initialSteps,
        timestamp: DateTime.now(),
        availability: _availability,
      ),
    );

    _subscription?.cancel();
    _subscription = _source.watchTodaySteps().listen(_onUpdate);

    _isInitialized = true;
    notifyListeners();
  }

  void _onUpdate(StepUpdate update) {
    final now = DateTime.now();
    final today = _dateOnly(now);

    // 4. Day rollover: reset to 0 on new date
    if (today.isAfter(_currentDay)) {
      _currentDay = today;
      _stepsToday = 0;
      _distanceKm = 0.0;
    }

    // 3. Monotonic guard: within one day the total can only go up
    if (update.steps >= _stepsToday) {
      _stepsToday = update.steps;

      // Distance calculation: OS distance if available (iOS), else height-based estimate (Android)
      if (update.distanceMeters != null && update.distanceMeters! > 0) {
        _distanceKm = update.distanceMeters! / 1000.0;
      } else {
        _distanceKm = _stepsToday * (_heightCm * 0.415) / 100000.0;
      }
    }

    _availability = update.availability;
    notifyListeners();
  }

  DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  // 5. App resume: refresh re-reads the total
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      refresh();
    }
  }

  /// Re-syncs step counter with OS hardware
  Future<void> refresh() async {
    _checkDayRollover();
    await _source.refresh();
    _isBatteryOptimized = await _source.isBatteryOptimized();
    notifyListeners();
  }

  void _checkDayRollover() {
    final today = _dateOnly(DateTime.now());
    if (today.isAfter(_currentDay)) {
      _currentDay = today;
      _stepsToday = 0;
      _distanceKm = 0.0;
      notifyListeners();
    }
  }

  Future<void> requestBatteryExemption() async {
    await _source.requestBatteryOptimization();
    _isBatteryOptimized = await _source.isBatteryOptimized();
    notifyListeners();
  }

  Future<void> retryPermission() async {
    await init();
  }

  void updateDailyGoal(int newGoal) {
    if (newGoal > 0) {
      _dailyGoal = newGoal;
      notifyListeners();
    }
  }

  void updateHeightCm(double newHeight) {
    if (newHeight > 50) {
      _heightCm = newHeight;
      // Re-estimate distance if no native OS distance
      _distanceKm = _stepsToday * (_heightCm * 0.415) / 100000.0;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
    _subscription?.cancel();
    _source.dispose();
    super.dispose();
  }
}
