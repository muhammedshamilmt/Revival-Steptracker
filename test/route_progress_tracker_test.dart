import 'package:flutter_test/flutter_test.dart';
import 'package:revivalstep_tracker/run/route_progress_tracker.dart';
import 'package:revivalstep_tracker/run/run_controller.dart';
import 'package:revivalstep_tracker/services/route_navigation_service.dart';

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
      expect(snap.isOffRoute, isFalse);
      expect(snap.roadConnectorCoordinates, isEmpty);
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
      expect(snap.isOffRoute, isFalse);
    });

    test('slightly offset from road (~15m): produces road-connector bridge while still snapped', () {
      final snap = RouteProgressTracker.computeProgress(
        routeCoords: lRoute,
        userLat: 10.0025,
        userLng: 76.00015, // ~16m east of road
      );

      expect(snap.roadConnectorCoordinates.length, equals(2));
      expect(snap.roadConnectorCoordinates.first[0], closeTo(76.00015, 1e-6));
      expect(snap.roadConnectorCoordinates.last[0], closeTo(76.000, 1e-4));
      expect(snap.isOffRoute, isFalse);
    });

    test('far off-route (> 55m): flags isOffRoute for automatic Google Routes rerouting', () {
      final snap = RouteProgressTracker.computeProgress(
        routeCoords: lRoute,
        userLat: 10.0025,
        userLng: 76.0010, // ~110m east of road
      );

      expect(snap.isOffRoute, isTrue);
      expect(snap.roadConnectorCoordinates.length, equals(2));
    });

    test('on second segment heading East: forward bearing rotates to ~90°', () {
      final snap = RouteProgressTracker.computeProgress(
        routeCoords: lRoute,
        userLat: 10.005,
        userLng: 76.0025,
      );

      expect(snap.forwardBearingDeg, closeTo(90.0, 2.0));
      expect(snap.progressFraction, greaterThan(0.65));
      expect(snap.activeSegmentIndex, equals(1));
      expect(snap.isArrived, isFalse);
    });

    test('at destination: marks arrived and remaining distance is 0', () {
      final snap = RouteProgressTracker.computeProgress(
        routeCoords: lRoute,
        userLat: 10.005,
        userLng: 76.00495,
      );

      expect(snap.isArrived, isTrue);
      expect(snap.isOffRoute, isFalse);
      expect(snap.remainingDistanceMeters, equals(0.0));
      expect(snap.progressFraction, equals(1.0));
    });

    test('lerpBearing smoothly crosses 350° -> 10° through 0° North', () {
      final mid = RouteProgressTracker.lerpBearing(350.0, 10.0, 0.5);
      expect(mid, anyOf(closeTo(0.0, 0.5), closeTo(360.0, 0.5)));
    });
  });

  group('Google Routes Polyline Decoder & Kalman Filter', () {
    test('decodes standard Google Encoded Polyline accurately', () {
      // Official Google Polyline Algorithm example:
      // (38.5, -120.2), (40.7, -120.95), (43.252, -126.453)
      const encoded = '_p~iF~ps|U_ulLnnqC_mqNvxq`@';
      final coords = RouteNavigationService.decodeEncodedPolyline(encoded);

      expect(coords.length, equals(3));
      expect(coords[0][1], closeTo(38.5, 1e-4));
      expect(coords[0][0], closeTo(-120.2, 1e-4));
      expect(coords[1][1], closeTo(40.7, 1e-4));
      expect(coords[1][0], closeTo(-120.95, 1e-4));
      expect(coords[2][1], closeTo(43.252, 1e-4));
      expect(coords[2][0], closeTo(-126.453, 1e-4));
    });

    test('parses Google Routes API v2 duration strings', () {
      expect(RouteNavigationService.parseGoogleDurationSeconds('842s'), 842.0);
      expect(RouteNavigationService.parseGoogleDurationSeconds('12.5s'), 12.5);
      expect(RouteNavigationService.parseGoogleDurationSeconds(null), isNull);
    });

    test('GpsKalmanFilter dampens noisy spike while converging on accurate fix', () {
      final kf = GpsKalmanFilter();
      final t0 = DateTime(2026, 1, 1, 10, 0, 0);

      final p0 = kf.process(lat: 10.0000, lng: 76.0000, accuracyM: 4.0, timestamp: t0);
      expect(p0.lat, closeTo(10.0000, 1e-6));

      // Noisy 25m spike 1 second later should be heavily damped
      final pNoisy = kf.process(
        lat: 10.0005,
        lng: 76.0005,
        accuracyM: 25.0,
        timestamp: t0.add(const Duration(seconds: 1)),
      );
      expect(pNoisy.lat, lessThan(10.00015));
      expect(pNoisy.lng, lessThan(76.00015));
    });
  });
}
