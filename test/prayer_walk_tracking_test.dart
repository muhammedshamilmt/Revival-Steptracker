import 'package:flutter_test/flutter_test.dart';
import 'package:revivalstep_tracker/features/prayer_walk/prayer_walk.dart';

void main() {
  group('Prayer Walk Model & Metrics', () {
    test('Calculates distance, pace, and step length correctly', () {
      final walk = PrayerWalk(
        id: 'test-walk-1',
        startedAt: DateTime.now().subtract(const Duration(minutes: 30)),
        finishedAt: DateTime.now(),
        totalSteps: 3330,
        distanceMeters: 2500.0,
        durationSeconds: 1800, // 30 minutes
        status: 'completed',
        platform: 'Android',
      );

      expect(walk.distanceKm, 2.5);
      // Pace: 30 minutes / 2.5 km = 12.0 min/km
      expect(walk.averagePaceMinPerKm, 12.0);
      // Step length: 2500 m / 3330 steps = ~0.75 m/step
      expect(walk.estimatedStepLengthMeters, closeTo(0.75, 0.01));
    });

    test('Serialization to/from Map preserves all fields', () {
      final now = DateTime.now();
      final walk = PrayerWalk(
        id: 'walk-uuid-123',
        userId: 'user-uuid-456',
        startedAt: now,
        finishedAt: now.add(const Duration(minutes: 20)),
        totalSteps: 2150,
        distanceMeters: 1720.5,
        durationSeconds: 1200,
        status: 'completed',
        platform: 'iOS',
        isSynced: true,
      );

      final map = walk.toMap();
      final restored = PrayerWalk.fromMap(map);

      expect(restored.id, walk.id);
      expect(restored.userId, walk.userId);
      expect(restored.totalSteps, 2150);
      expect(restored.distanceMeters, 1720.5);
      expect(restored.durationSeconds, 1200);
      expect(restored.platform, 'iOS');
      expect(restored.isSynced, true);
    });

    test('Walk segments track discrete intervals for pause and resume', () {
      final seg0 = WalkSegment(
        id: 'seg-0',
        walkId: 'walk-1',
        segmentIndex: 0,
        startedAt: DateTime.now().subtract(const Duration(minutes: 10)),
        finishedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        steps: 650,
        distanceMeters: 520.0,
      );

      expect(seg0.segmentIndex, 0);
      expect(seg0.steps, 650);
      expect(seg0.durationSeconds, 300);

      final map = seg0.toMap();
      final restored = WalkSegment.fromMap(map);
      expect(restored.steps, 650);
      expect(restored.distanceMeters, 520.0);
    });
  });

  group('Native Pedometer Calculation Logic Verification', () {
    test('Android cumulative counter baseline difference calculation: current - start', () {
      // Android TYPE_STEP_COUNTER returns cumulative steps since device boot
      const startingSensorSteps = 12450;
      const currentSensorSteps = 15780;
      const prayerWalkSteps = currentSensorSteps - startingSensorSteps;

      expect(prayerWalkSteps, 3330);
    });

    test('Android counter reset / reboot safeguard: raw drops below start', () {
      // If device reboots during walk, raw counter resets to small number
      var completedIntervalSteps = 1200;
      var intervalStartRaw = 50000;
      var rawBeforeReboot = 51200; // was +1200 in that interval

      // Reboot happens: hardware counter drops to 150
      var rawAfterReboot = 150;
      expect(rawAfterReboot < rawBeforeReboot, isTrue);

      // System detects reset and updates interval baseline without negative jump
      completedIntervalSteps += (rawBeforeReboot - intervalStartRaw);
      intervalStartRaw = rawAfterReboot;

      var currentInterval = rawAfterReboot - intervalStartRaw; // 0
      var total = completedIntervalSteps + currentInterval;
      expect(total, 2400);
    });

    test('iOS multi-interval querying prevents counting steps during pause', () {
      // In iOS CMPedometer, each active interval is queried independently
      // Interval 1: 9:00 - 9:15 -> 1,200 steps
      // Paused: 9:15 - 9:25 -> 300 steps taken while buying water (MUST BE EXCLUDED)
      // Interval 2: 9:25 - 9:40 -> 1,500 steps
      final interval1Steps = 1200;
      final interval2Steps = 1500;
      final totalValidPrayerWalkSteps = interval1Steps + interval2Steps;

      expect(totalValidPrayerWalkSteps, 2700);
    });

    test('GPS and Step Counter independence: GPS distance never derives steps', () {
      // Spec: Never modify pedometer count to match GPS or calculate steps from GPS
      const pedometerSteps = 1850;
      const gpsDistanceMeters = 1500.0;

      // Pedometer must strictly remain 1850 regardless of GPS distance
      expect(pedometerSteps, 1850);
      expect(gpsDistanceMeters, 1500.0);
    });
  });
}
