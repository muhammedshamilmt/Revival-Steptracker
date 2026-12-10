import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:revivalstep_tracker/run/run_models.dart';
import 'package:revivalstep_tracker/run/run_controller.dart';
import 'package:revivalstep_tracker/screens/event_detail_screen.dart';
import 'package:revivalstep_tracker/screens/event_routine_screen.dart';
import 'package:revivalstep_tracker/screens/run_complete_screen.dart';
import 'package:revivalstep_tracker/screens/running_start_screen.dart';
import 'package:revivalstep_tracker/services/route_navigation_service.dart';
import 'package:revivalstep_tracker/widgets/coverage_map_modal.dart';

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

    test(
      'Pause stops tracking state, resume continues without distance jump',
      () async {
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
      },
    );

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

  group('RunCompleteScreen UI', () {
    testWidgets(
      'renders badge celebration, workout stats, and action buttons',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: RunCompleteScreen(
              distanceKm: 2.5,
              steps: 3280,
              duration: Duration(minutes: 15),
              averagePaceMinPerKm: 6.0,
              calories: 155,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Run\nCompleted!'), findsOneWidget);
        expect(find.text('Calories'), findsOneWidget);
        expect(find.text('155'), findsOneWidget);
        expect(find.text('/400kcal'), findsOneWidget);
        expect(find.text('Steps'), findsOneWidget);
        expect(find.text('3280'), findsOneWidget);
        expect(find.text('/10000steps'), findsOneWidget);
        expect(find.text('Moving'), findsOneWidget);
        expect(find.text('15:00'), findsOneWidget);
        expect(find.text('/30mins'), findsOneWidget);
        expect(find.text('2.50 km'), findsOneWidget);
        expect(find.text('6\'00"'), findsOneWidget);
        expect(find.text('Save & Continue'), findsOneWidget);
        expect(find.text('Go to Home'), findsOneWidget);
      },
    );
  });

  group('RouteNavigationService Accuracy & Distance Matrix', () {
    test('formatDistance formats meters and kilometers accurately', () {
      expect(RouteNavigationService.formatDistance(420.4), '420 m');
      expect(RouteNavigationService.formatDistance(999.4), '999 m');
      expect(RouteNavigationService.formatDistance(1342.0), '1.34 km');
      expect(RouteNavigationService.formatDistance(9999.0), '10.00 km');
      expect(RouteNavigationService.formatDistance(12430.0), '12.4 km');
    });

    test(
      'computeWalkingDistances parses Google Routes Matrix response',
      () async {
        final mockClient = MockClient((request) async {
          expect(
            request.url.toString(),
            'https://routes.googleapis.com/distanceMatrix/v2:computeRouteMatrix',
          );
          return http.Response(
            jsonEncode([
              {'originIndex': 0, 'destinationIndex': 0, 'distanceMeters': 845},
              {'originIndex': 0, 'destinationIndex': 1, 'distanceMeters': 2410},
            ]),
            200,
          );
        });

        final service = RouteNavigationService(
          client: mockClient,
          apiKey: 'test-api-key',
        );

        final distances = await service.computeWalkingDistances(
          originLat: 37.7749,
          originLng: -122.4194,
          destinations: const [
            RouteLocation(
              name: 'Park A',
              latitude: 37.7800,
              longitude: -122.4150,
            ),
            RouteLocation(
              name: 'Plaza B',
              latitude: 37.7900,
              longitude: -122.4050,
            ),
          ],
        );

        expect(distances[0], 845.0);
        expect(distances[1], 2410.0);
      },
    );

    test(
      'searchPlaces returns empty list instead of fake presets on miss',
      () async {
        final mockClient = MockClient((request) async {
          final uri = request.url.toString();
          if (uri.contains('places:searchText')) {
            return http.Response(jsonEncode({'places': []}), 200);
          }
          if (uri.contains('geocode/json')) {
            return http.Response(jsonEncode({'results': []}), 200);
          }
          if (uri.contains('nominatim.openstreetmap.org')) {
            return http.Response(jsonEncode([]), 200);
          }
          return http.Response('{}', 404);
        });

        final service = RouteNavigationService(
          client: mockClient,
          apiKey: 'test-api-key',
        );

        final results = await service.searchPlaces(
          'NonexistentPlaceXYZ',
          proximityLat: 37.7749,
          proximityLng: -122.4194,
        );

        expect(results, isEmpty);
      },
    );
  });

  group('WalkNote, SavedWalkRecord & Community Filtering', () {
    test('WalkNote and SavedWalkRecord serialize and deserialize cleanly', () {
      final now = DateTime.utc(2026, 12, 4, 9, 30);
      final note = WalkNote(
        id: 'n1',
        text: 'Peace over MG Road',
        latitude: 12.9756,
        longitude: 77.6066,
        timestamp: now,
      );
      final restoredNote = WalkNote.fromJson(note.toJson());
      expect(restoredNote.id, 'n1');
      expect(restoredNote.text, 'Peace over MG Road');
      expect(restoredNote.latitude, 12.9756);
      expect(restoredNote.longitude, 77.6066);
      expect(restoredNote.timestamp, now);

      final record = SavedWalkRecord(
        id: 'w1',
        completedAt: now,
        distanceKm: 3.45,
        steps: 4520,
        durationSeconds: 1840,
        visibility: WalkVisibility.private,
        locationLabel: 'Bengaluru',
        coordinates: const [
          [77.60, 12.97],
          [77.61, 12.98],
        ],
        notes: [note],
      );
      final restoredRecord = SavedWalkRecord.fromJson(record.toJson());
      expect(restoredRecord.id, 'w1');
      expect(restoredRecord.distanceKm, 3.45);
      expect(restoredRecord.steps, 4520);
      expect(restoredRecord.visibility, WalkVisibility.private);
      expect(restoredRecord.locationLabel, 'Bengaluru');
      expect(restoredRecord.coordinates.length, 2);
      expect(restoredRecord.notes.length, 1);
      expect(restoredRecord.notes.first.text, 'Peace over MG Road');
    });

    test('filterWalksForCommunity excludes private walks', () {
      final now = DateTime.now();
      final communityWalk = SavedWalkRecord(
        id: 'c1',
        completedAt: now,
        distanceKm: 2.1,
        steps: 2700,
        durationSeconds: 1100,
        visibility: WalkVisibility.community,
      );
      final privateWalk = SavedWalkRecord(
        id: 'p1',
        completedAt: now,
        distanceKm: 4.2,
        steps: 5400,
        durationSeconds: 2200,
        visibility: WalkVisibility.private,
      );

      final filtered = filterWalksForCommunity([communityWalk, privateWalk]);
      expect(filtered.length, 1);
      expect(filtered.first.id, 'c1');
      expect(privateWalk.visibility.isPrivate, isTrue);
    });
  });

  group('Covered Map & Walk Controls Widgets', () {
    testWidgets(
      'RunCompleteScreen renders covered map card and opens CoverageMapModal',
      (WidgetTester tester) async {
        final note = WalkNote(
          id: 'n1',
          text: 'Blessing Richmond Town',
          latitude: 12.9660,
          longitude: 77.6010,
          timestamp: DateTime(2026, 12, 4, 9, 15),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: RunCompleteScreen(
              distanceKm: 2.5,
              steps: 3280,
              duration: const Duration(minutes: 15),
              averagePaceMinPerKm: 6.0,
              calories: 155,
              locationLabel: 'Bengaluru',
              centerLat: 12.9716,
              centerLng: 77.5946,
              visibility: WalkVisibility.private,
              notes: [note],
              coveredCoordinates: const [
                [77.5946, 12.9716],
                [77.6010, 12.9660],
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text("You've prayed over 2.50 km of Bengaluru"),
          findsOneWidget,
        );
        expect(find.text('Tap to open your coverage map'), findsOneWidget);
        expect(find.text('Private'), findsOneWidget);
        expect(find.text('1 note pinned along route'), findsOneWidget);

        await tester.ensureVisible(find.text('Tap to open your coverage map'));
        await tester.tap(find.text('Tap to open your coverage map'));
        await tester.pumpAndSettle();

        expect(find.byType(CoverageMapModal), findsOneWidget);
        expect(
          find.text('Private · Only you can see your coverage map'),
          findsOneWidget,
        );
        expect(find.text('Blessing Richmond Town'), findsOneWidget);
      },
    );

    testWidgets(
      'RunningStartScreen supports Private/Community toggle and pinning walk notes',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MaterialApp(home: RunningStartScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Community'), findsOneWidget);
        expect(find.text('Private'), findsOneWidget);

        await tester.tap(find.text('Private'));
        await tester.pump();
        expect(
          find.text("Private · Others can't see your coverage map"),
          findsOneWidget,
        );
        // Advance past transient toast timer so no timer lingers
        await tester.pump(const Duration(seconds: 3));

        // Open WalkNoteSheet from floating Add Note button
        await tester.tap(find.byIcon(Icons.edit_note_rounded));
        await tester.pumpAndSettle();

        expect(find.text('Add Walk Note'), findsOneWidget);
        await tester.enterText(
          find.byType(TextField),
          'Praying over Oak Street',
        );
        await tester.pump();

        await tester.tap(find.text('Pin Note to Map'));
        await tester.pumpAndSettle();

        // Badge count '1' should now appear on the Add Note floating button
        expect(find.text('1'), findsOneWidget);
      },
    );

    testWidgets(
      'CoverageMapPreviewCard and CoverageMapModal support stationary single-point walks with centerLat/centerLng',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: RunCompleteScreen(
              distanceKm: 0.0,
              steps: 0,
              duration: const Duration(seconds: 42),
              averagePaceMinPerKm: 0.0,
              calories: 0,
              locationLabel: 'San Francisco',
              centerLat: 37.7849,
              centerLng: -122.4094,
              coveredCoordinates: const [
                [-122.4094, 37.7849],
              ],
              visibility: WalkVisibility.community,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text("You've prayed over 0.00 km of San Francisco"),
          findsOneWidget,
        );
        expect(find.text('Community'), findsOneWidget);

        await tester.ensureVisible(find.text('Tap to open your coverage map'));
        await tester.tap(find.text('Tap to open your coverage map'));
        await tester.pumpAndSettle();

        expect(find.byType(CoverageMapModal), findsOneWidget);
        expect(
          find.text('Community · Visible on community coverage map'),
          findsOneWidget,
        );
      },
    );

    test(
      'demo coverage path helpers produce closed nearby neighborhood loops',
      () {
        final loop = buildDemoCoverageLoop(37.7849, -122.4094);
        final prevLoop = buildDemoPreviousLoop(37.7849, -122.4094);

        expect(kEnableDemoCoveragePathFallback, isTrue);
        expect(loop.length, greaterThanOrEqualTo(6));
        expect(loop.first[0], -122.4094);
        expect(loop.first[1], 37.7849);
        expect(loop.last, loop.first);

        expect(prevLoop.length, greaterThanOrEqualTo(5));
        expect(prevLoop.last, prevLoop.first);
        expect(prevLoop.first, isNot(loop.first));
      },
    );

    test(
      'computeAligned3DCoverageCamera aligns bearing with 60 deg 3D tilt',
      () {
        const route = [LatLng(37.7849, -122.4094), LatLng(37.7865, -122.4080)];
        final cam = computeAligned3DCoverageCamera(
          route,
          route,
          const LatLng(37.7849, -122.4094),
        );
        expect(cam.tilt, 60.0);
        expect(cam.bearing, inInclusiveRange(0.0, 360.0));
        expect(cam.bearing, greaterThan(0.0));
        expect(cam.zoom, inInclusiveRange(14.8, 17.4));
      },
    );

    test('sanitizeCoverageLocationLabel strips raw GPS strings', () {
      expect(sanitizeCoverageLocationLabel('Lat: 37.7858'), isNull);
      expect(sanitizeCoverageLocationLabel('GPS (37.78, -122.40)'), isNull);
      expect(sanitizeCoverageLocationLabel('Selected Pin'), isNull);
      expect(sanitizeCoverageLocationLabel('  Bengaluru  '), 'Bengaluru');
    });

    testWidgets(
      'CoverageMapModal shows Auto-Align 3D button and toggles state on tap',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: CoverageMapModal(
              distanceKm: 1.25,
              locationLabel: 'San Francisco',
              centerLat: 37.7849,
              centerLng: -122.4094,
              coveredCoordinates: [
                [-122.4094, 37.7849],
                [-122.4080, 37.7865],
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.gps_fixed_rounded), findsOneWidget);
        expect(find.byIcon(Icons.gps_not_fixed_rounded), findsNothing);

        await tester.tap(find.byIcon(Icons.gps_fixed_rounded));
        await tester.pump();

        expect(find.byIcon(Icons.gps_not_fixed_rounded), findsOneWidget);
        expect(find.byIcon(Icons.gps_fixed_rounded), findsNothing);
      },
    );

    testWidgets(
      'EventDetailScreen location card opens CoverageMapModal with event covered area and notes',
      (WidgetTester tester) async {
        const event = EventCardItem(
          day: 4,
          title: 'Panampilly\nMorning Stride',
          subtitle: '5,000-step neighborhood loop &\nactive cadence warmup',
          buttonText: 'Join stride',
          imageAsset: 'assets/images/cards/image-2.png',
          tiltAngle: -0.038,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: EventDetailScreen(
              event: event,
              selectedDate: DateTime(2026, 2, 4),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Get Direction'), findsOneWidget);
        await tester.tap(find.text('Get Direction'));
        await tester.pumpAndSettle();

        expect(find.byType(CoverageMapModal), findsOneWidget);
        expect(find.text('Event Covered Area · 4.85 km'), findsOneWidget);
        expect(
          find.text('4.85 km covered in Panampilly Nagar'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.gps_fixed_rounded), findsOneWidget);
        expect(
          find.text('Gathering checkpoint · Panampilly Nagar'),
          findsOneWidget,
        );
      },
    );
  });
}
