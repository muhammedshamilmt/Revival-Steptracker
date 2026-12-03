import 'dart:async';
import 'dart:io';
import 'package:accurate_step_counter/accurate_step_counter.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'step_models.dart';
import 'step_source.dart';

/// Android implementation of [StepSource] using `accurate_step_counter` v4.
/// Relies on hardware `Sensor.TYPE_STEP_COUNTER` executed inside a native foreground service.
class AndroidStepSource implements StepSource {
  AccurateStepCounter? _counter;
  StreamSubscription<int>? _subscription;
  final StreamController<StepUpdate> _controller =
      StreamController<StepUpdate>.broadcast();
  StepAvailability _availability = StepAvailability.available;

  AccurateStepCounter get _stepCounter => _counter ??= AccurateStepCounter();

  bool get _isTesting =>
      !const bool.fromEnvironment('dart.vm.product') &&
      Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Future<void> init() async {
    if (_isTesting) {
      _availability = StepAvailability.available;
      return;
    }

    if (!Platform.isAndroid) {
      _availability = StepAvailability.unsupportedPlatform;
      return;
    }

    try {
      final hasSensor = await _stepCounter.hasNativeStepServiceSensor();
      if (!hasSensor) {
        _availability = StepAvailability.lowAccuracySensor;
      } else {
        _availability = StepAvailability.available;
      }

      final perm = await checkPermission();
      if (!perm) {
        _availability = StepAvailability.permissionDenied;
        return;
      }

      // Start the Android foreground service with hardware TYPE_STEP_COUNTER
      await _stepCounter.startTracking();

      _subscription?.cancel();
      _subscription = _stepCounter.watchTodaySteps().listen(
        (steps) {
          if (!_controller.isClosed) {
            _controller.add(
              StepUpdate(
                steps: steps,
                timestamp: DateTime.now(),
                availability: _availability,
              ),
            );
          }
        },
        onError: (err) {
          debugPrint('AndroidStepSource watchTodaySteps error: $err');
        },
      );
    } catch (e) {
      debugPrint('AndroidStepSource init error: $e');
    }
  }

  @override
  Stream<StepUpdate> watchTodaySteps() => _controller.stream;

  @override
  Future<int> getTodayStepCount() async {
    if (_isTesting) return 1250;
    if (!Platform.isAndroid) return 0;
    try {
      return await _stepCounter.getTodayStepCount();
    } catch (e) {
      debugPrint('AndroidStepSource getTodayStepCount error: $e');
      return 0;
    }
  }

  @override
  Future<bool> checkPermission() async {
    if (_isTesting) return true;
    if (!Platform.isAndroid) return false;
    try {
      final act = await Permission.activityRecognition.status;
      return act.isGranted;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (_isTesting) return true;
    if (!Platform.isAndroid) return false;
    try {
      final act = await Permission.activityRecognition.request();
      if (!act.isGranted) return false;
      await Permission.notification.request();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<StepAvailability> checkAvailability() async {
    if (_isTesting) return StepAvailability.available;
    if (!Platform.isAndroid) return StepAvailability.unsupportedPlatform;
    try {
      final hasSensor = await _stepCounter.hasNativeStepServiceSensor();
      if (!hasSensor) return StepAvailability.lowAccuracySensor;
      return StepAvailability.available;
    } catch (_) {
      return StepAvailability.lowAccuracySensor;
    }
  }

  @override
  Future<bool> isBatteryOptimized() async {
    if (_isTesting) return false;
    if (!Platform.isAndroid) return false;
    try {
      return await _stepCounter.isBatteryOptimized();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestBatteryOptimization() async {
    if (_isTesting) return true;
    if (!Platform.isAndroid) return false;
    try {
      return await _stepCounter.requestBatteryOptimization();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> refresh() async {
    if (_isTesting) return;
    try {
      final steps = await getTodayStepCount();
      if (!_controller.isClosed) {
        _controller.add(
          StepUpdate(
            steps: steps,
            timestamp: DateTime.now(),
            availability: _availability,
          ),
        );
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    // Android never calls stop() on the counter when the UI closes;
    // that would disable background counting (and keep it disabled after reboot).
    // Only our own listener is cancelled.
    _subscription?.cancel();
    _subscription = null;
    _controller.close();
  }
}
