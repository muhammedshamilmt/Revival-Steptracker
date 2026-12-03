import 'package:flutter_test/flutter_test.dart';
import 'package:revivalstep_tracker/run/route_progress_tracker.dart';

void main() {
  group('RouteProgressTracker', () {
    // Simple 2-segment L-shaped route:
    // North from (10.000, 76.000) -> (10.005, 76.000), then East -> (10.005, 76.005)
    final lRoute = <List<double>>[
      [76.000, 10.000],
      [76.000, 10.005],
      [76.005, 10.005],
    ];

    test('at route start: entire route is ahead and bearing points North (~0°)', () {
      final snap = RouteProgressTracker.computeProgress(
        routeCoords: lRoute,
        userLat: 10.000,
        userLng: 76.000,
      );

      expect(snap.traveledOnRouteMeters, closeTo(0.0, 1.0));
      expect(snap.remainingDistanceMeters, greaterThan(1000.0));
      expect(snap.remainingCoordinates.length, greaterThanOrEqualTo(3));
      expect(snap.forwardBearingDeg, anyOf(closeTo(0.0, 2.0), closeTo(360.0, 2.0)));
      expect(snap.progressFraction, closeTo(0.0, 0.01));
      expect(snap.isArrived, isFalse);
    });

    test('midway along first segment: splits passed (grey) and remaining (orange-red)', () {
      // Slightly off-route by ~5m east, halfway up first North segment
      final snap = RouteProgressTracker.computeProgress(
        routeCoords: lRoute,
        userLat: 10.0025,
        userLng: 76.00004,
      );

      // Should snap onto the route line (lng == 76.000)
      expect(snap.snappedLng, closeTo(76.000, 0.0001));
      expect(snap.snappedLat, closeTo(10.0025, 0.0001));

      // Completed behind should end at the snapped point; remaining ahead should start there
      expect(snap.completedCoordinates.length, greaterThanOrEqualTo(2));
      expect(snap.remainingCoordinates.length, greaterThanOrEqualTo(3));
      expect(snap.completedCoordinates.last[0], closeTo(snap.snappedLng, 1e-6));
      expect(snap.remainingCoordinates.first[0], closeTo(snap.snappedLng, 1e-6));

      expect(snap.traveledOnRouteMeters, greaterThan(200.0));
      expect(snap.remainingDistanceMeters, greaterThan(700.0));
      expect(snap.progressFraction, inInclusiveRange(0.2, 0.35));
      expect(snap.isArrived, isFalse);
    });

    test('on second segment heading East: forward bearing rotates to ~90°', () {
      final snap = RouteProgressTracker.computeProgress(
        routeCoords: lRoute,
        userLat: 10.005,
        userLng: 76.0025,
      );

      expect(snap.forwardBearingDeg, closeTo(90.0, 2.0));
      expect(snap.progressFraction, greaterThan(0.65));
      expect(snap.isArrived, isFalse);
    });

    test('at destination: marks arrived and remaining distance is 0', () {
      final snap = RouteProgressTracker.computeProgress(
        routeCoords: lRoute,
        userLat: 10.005,
        userLng: 76.00495,
      );

      expect(snap.isArrived, isTrue);
      expect(snap.remainingDistanceMeters, equals(0.0));
      expect(snap.progressFraction, equals(1.0));
    });
  });
}
