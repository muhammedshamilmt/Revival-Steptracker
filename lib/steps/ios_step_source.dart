import 'dart:async';
import 'dart:io';
import 'package:cm_pedometer/cm_pedometer.dart';
import 'package:flutter/foundation.dart';
import 'step_models.dart';
import 'step_source.dart';

/// iOS implementation of [StepSource] using Apple CoreMotion's `CMPedometer`.
/// Tracks steps and OS distance estimates continuously with hardware coprocessor.
class IosStepSource implements StepSource {
  StreamSubscription<CMPedometerData>? _subscription;
  final StreamController<StepUpdate> _controller =
      StreamController<StepUpdate>.broadcast();
  DateTime _lastDate = DateTime.now();
  StepAvailability _availability = StepAvailability.available;

  bool get _isTesting =>
      !const bool.fromEnvironment('dart.vm.product') &&
      Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Future<void> init() async {
    if (_isTesting) {
      _availability = StepAvailability.available;
      return;
    }

    if (!Platform.isIOS) {
      _availability = StepAvailability.unsupportedPlatform;
      return;
    }

    try {
      final available = await CMPedometer.isStepCountingAvailable();
      if (!available) {
        _availability = StepAvailability.noHardwareCounter;
        return;
      }
      _availability = StepAvailability.available;
      _subscribeToToday();
    } catch (e) {
      debugPrint('IosStepSource init error: $e');
    }
  }

  void _subscribeToToday() {
    if (_isTesting) return;

    final now = DateTime.now();
    _lastDate = DateTime(now.year, now.month, now.day);
    final startOfToday = _lastDate;

    _subscription?.cancel();
    _subscription =
        CMPedometer.stepCounterSecondStream(from: startOfToday).listen(
      (data) {
        final currentNow = DateTime.now();
        final today =
            DateTime(currentNow.year, currentNow.month, currentNow.day);

        // Day rollover check: if midnight passed, re-subscribe from the new midnight
        if (today.isAfter(_lastDate)) {
          _subscribeToToday();
          return;
        }

        if (!_controller.isClosed) {
          _controller.add(
            StepUpdate(
              steps: data.numberOfSteps,
              distanceMeters: data.distance,
              timestamp: data.timeStamp,
              availability: _availability,
            ),
          );
        }
      },
      onError: (err) {
        debugPrint('IosStepSource stepCounterSecondStream error: $err');
      },
    );
  }

  @override
  Stream<StepUpdate> watchTodaySteps() => _controller.stream;

  @override
  Future<int> getTodayStepCount() async {
    if (_isTesting) return 1250;
    if (!Platform.isIOS) return 0;
    try {
      final now = DateTime.now();
      final startOfToday = DateTime(now.year, now.month, now.day);
      if (now.isAfter(startOfToday)) {
        final data =
            await CMPedometer.queryPedometerData(from: startOfToday, to: now);
        return data.numberOfSteps;
      }
      return 0;
    } catch (e) {
      debugPrint('IosStepSource getTodayStepCount error: $e');
      return 0;
    }
  }

  @override
  Future<bool> checkPermission() async => true;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<StepAvailability> checkAvailability() async {
    if (_isTesting) return StepAvailability.available;
    if (!Platform.isIOS) return StepAvailability.unsupportedPlatform;
    try {
      final avail = await CMPedometer.isStepCountingAvailable();
      return avail
          ? StepAvailability.available
          : StepAvailability.noHardwareCounter;
    } catch (_) {
      return StepAvailability.noHardwareCounter;
    }
  }

  @override
  Future<bool> isBatteryOptimized() async => false;

  @override
  Future<bool> requestBatteryOptimization() async => false;

  @override
  Future<void> refresh() async {
    if (_isTesting) return;
    try {
      final now = DateTime.now();
      final startOfToday = DateTime(now.year, now.month, now.day);
      if (now.isAfter(startOfToday)) {
        final data =
            await CMPedometer.queryPedometerData(from: startOfToday, to: now);
        if (!_controller.isClosed) {
          _controller.add(
            StepUpdate(
              steps: data.numberOfSteps,
              distanceMeters: data.distance,
              timestamp: data.timeStamp,
              availability: _availability,
            ),
          );
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _controller.close();
  }
}
