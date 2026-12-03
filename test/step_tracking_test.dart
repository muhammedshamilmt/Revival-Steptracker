import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:revivalstep_tracker/steps/steps.dart';

class FakeStepSource implements StepSource {
  final _controller = StreamController<StepUpdate>.broadcast();
  int currentSteps = 0;
  double? currentDistance;
  bool permissionGranted = true;
  bool batteryOptimized = false;
  StepAvailability availability = StepAvailability.available;
  bool isDisposed = false;

  @override
  Future<void> init() async {}

  @override
  Stream<StepUpdate> watchTodaySteps() => _controller.stream;

  @override
  Future<int> getTodayStepCount() async => currentSteps;

  @override
  Future<bool> checkPermission() async => permissionGranted;

  @override
  Future<bool> requestPermission() async => permissionGranted;

  @override
  Future<StepAvailability> checkAvailability() async => availability;

  @override
  Future<bool> isBatteryOptimized() async => batteryOptimized;

  @override
  Future<bool> requestBatteryOptimization() async {
    batteryOptimized = false;
    return true;
  }

  @override
  Future<void> refresh() async {
    _controller.add(
      StepUpdate(
        steps: currentSteps,
        distanceMeters: currentDistance,
        timestamp: DateTime.now(),
        availability: availability,
      ),
    );
  }

  Future<void> emit(int steps, {double? distanceMeters}) async {
    currentSteps = steps;
    currentDistance = distanceMeters;
    _controller.add(
      StepUpdate(
        steps: steps,
        distanceMeters: distanceMeters,
        timestamp: DateTime.now(),
        availability: availability,
      ),
    );
    await Future<void>.delayed(Duration.zero);
  }

  @override
  void dispose() {
    isDisposed = true;
    _controller.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Step Tracking Architecture & Models', () {
    test('StepUpdate preserves steps, distance, and availability', () {
      final now = DateTime.now();
      final update = StepUpdate(
        steps: 3500,
        distanceMeters: 2650.0,
        timestamp: now,
        availability: StepAvailability.available,
      );

      expect(update.steps, 3500);
      expect(update.distanceMeters, 2650.0);
      expect(update.availability, StepAvailability.available);
      expect(update.timestamp, now);
    });

    test('StepController enforces monotonic step accumulation within the day', () async {
      final fake = FakeStepSource();
      final controller = StepController(source: fake, dailyGoal: 10000, heightCm: 175.0);
      await controller.init();

      expect(controller.stepsToday, 0);

      // 1. Advance steps to 150
      await fake.emit(150);
      expect(controller.stepsToday, 150);

      // 2. Advance steps to 500
      await fake.emit(500);
      expect(controller.stepsToday, 500);

      // 3. Monotonic Guard: transient low reading (e.g. native service restart) MUST NOT decrease count!
      await fake.emit(120);
      expect(controller.stepsToday, 500); // Preserved at 500!

      // 4. Subsequent higher reading advances normally
      await fake.emit(750);
      expect(controller.stepsToday, 750);

      controller.dispose();
      expect(fake.isDisposed, isTrue);
    });

    test('Distance calculation uses native OS distance when provided (iOS) or height formula (Android)', () async {
      final fake = FakeStepSource();
      final controller = StepController(source: fake, heightCm: 170.0);
      await controller.init();

      // Emit without OS distance (uses Android height formula: steps * height * 0.415)
      // 1000 steps * (170cm * 0.415 = 70.55cm = 0.7055m) = 705.5m = 0.7055km
      await fake.emit(1000);
      expect(controller.distanceKm, closeTo(0.7055, 0.001));

      // Emit with native OS distance (e.g. from Apple CoreMotion: 1200m = 1.2km)
      await fake.emit(1500, distanceMeters: 1200.0);
      expect(controller.distanceKm, closeTo(1.2, 0.001));

      controller.dispose();
    });

    test('Progress and calorie estimation compute accurately', () async {
      final fake = FakeStepSource();
      final controller = StepController(source: fake, dailyGoal: 8000);
      await controller.init();

      await fake.emit(4000);
      expect(controller.progress, 0.5);
      // 4000 steps * 0.04 kcal = 160 kcal
      expect(controller.estimatedCalories, 160);

      await fake.emit(8000);
      expect(controller.progress, 1.0);
      expect(controller.estimatedCalories, 320);

      // Caps progress at 1.0
      await fake.emit(12000);
      expect(controller.progress, 1.0);

      controller.dispose();
    });

    test('Battery optimization warning and exemption flow propagate correctly', () async {
      final fake = FakeStepSource();
      fake.batteryOptimized = true;

      final controller = StepController(source: fake);
      await controller.init();

      expect(controller.isBatteryOptimized, isTrue);

      // Request exemption
      await controller.requestBatteryExemption();
      expect(controller.isBatteryOptimized, isFalse);

      controller.dispose();
    });

    test('Permission denial is flagged in controller state and retried', () async {
      final fake = FakeStepSource();
      fake.permissionGranted = false;

      final controller = StepController(source: fake);
      await controller.init();

      expect(controller.permissionDenied, isTrue);
      expect(controller.availability, StepAvailability.permissionDenied);

      // User grants permission and retries
      fake.permissionGranted = true;
      fake.availability = StepAvailability.available;
      await controller.retryPermission();

      expect(controller.permissionDenied, isFalse);
      expect(controller.availability, StepAvailability.available);

      controller.dispose();
    });
  });
}
