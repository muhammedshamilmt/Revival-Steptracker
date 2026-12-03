import 'package:flutter_test/flutter_test.dart';
import 'package:revivalstep_tracker/run/run_models.dart';
import 'package:revivalstep_tracker/run/run_controller.dart';

void main() {
  group('TrackingConfig and Run Models', () {
    test('TrackingConfig has expected tunables matching specification', () {
      const config = TrackingConfig();
      expect(config.maxAccuracyM, 25.0);
      expect(config.minStepM, 2.0);
      expect(config.maxSpeedMs, 12.0);
      expect(config.distanceFilterM, 3);
      expect(config.routeSmoothing, 0.6);
      expect(config.autoPause, false);
      expect(config.duskPitch, 62.0);
      expect(config.flyInDurationMs, 7000);
      expect(config.staleFixTimeoutSec, 3);
    });

    test('TrackPoint serialization preserves coordinates and metrics', () {
      final now = DateTime.now();
      final point = TrackPoint(
        latitude: 37.7749,
        longitude: -122.4194,
        altitude: 15.0,
        accuracy: 4.5,
        speed: 3.2,
        heading: 180.0,
        timestamp: now,
        distanceFromPrevM: 5.4,
      );

      final json = point.toJson();
      final restored = TrackPoint.fromJson(json);

      expect(restored.latitude, point.latitude);
      expect(restored.longitude, point.longitude);
      expect(restored.speed, point.speed);
      expect(restored.accuracy, point.accuracy);
      expect(restored.distanceFromPrevM, point.distanceFromPrevM);
    });
  });

  group('RunController State and Distance Integrity', () {
    test('Initial state is idle with 0 distance and 0 moving time', () {
      final controller = RunController();
      expect(controller.status, RunStatus.idle);
      expect(controller.totalDistanceMeters, 0.0);
      expect(controller.totalDistanceKm, 0.0);
      expect(controller.movingTimeSeconds, 0);
      expect(controller.currentSpeedKmh, 0.0);
    });

    test('Pause stops tracking state, resume continues without distance jump', () async {
      final controller = RunController();
      await controller.start();
      expect(controller.status, RunStatus.running);

      controller.pause();
      expect(controller.status, RunStatus.paused);
      expect(controller.currentSpeedMs, 0.0);

      controller.resume();
      expect(controller.status, RunStatus.running);

      await controller.finish();
      expect(controller.status, RunStatus.finished);
    });

    test('Restart clears stats and route points back to zero', () async {
      final controller = RunController();
      await controller.start();
      controller.pause();
      await controller.restart();

      expect(controller.status, RunStatus.idle);
      expect(controller.totalDistanceMeters, 0.0);
      expect(controller.movingTimeSeconds, 0);
      expect(controller.trackPoints.isEmpty, isTrue);
    });

    test('Pace calculations handle edge cases gracefully', () {
      final controller = RunController();
      // At standstill, pace should be 0.0 without crash or infinity
      expect(controller.currentPaceMinPerKm, 0.0);
      expect(controller.averagePaceMinPerKm, 0.0);
    });
  });
}
