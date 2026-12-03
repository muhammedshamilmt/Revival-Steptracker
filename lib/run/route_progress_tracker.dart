import 'dart:math' as math;

/// Snapshot of the runner's live progress along a planned route, splitting the
/// geometry into passed (behind user) and remaining (ahead of user) segments,
/// along with a smooth forward-looking compass bearing.
class RouteProgressSnapshot {
  /// Snapped coordinate (or user's coordinate if off-route) on the map.
  final double snappedLat;
  final double snappedLng;

  /// Route coordinates already passed behind the runner (`[[lng, lat], ...]`).
  final List<List<double>> completedCoordinates;

  /// Remaining route coordinates ahead of the runner (`[[lng, lat], ...]`).
  final List<List<double>> remainingCoordinates;

  /// Forward compass bearing in degrees (`0..360`, 0 = North, 90 = East).
  final double forwardBearingDeg;

  /// Remaining route distance to destination in meters.
  final double remainingDistanceMeters;

  /// Distance already covered along the planned route in meters.
  final double traveledOnRouteMeters;

  /// Perpendicular distance from the runner's raw GPS fix to the route (meters).
  final double distanceOffRouteMeters;

  /// Normalized completion ratio (`0.0` at start, `1.0` at destination).
  final double progressFraction;

  /// True when within arrival radius of destination.
  final bool isArrived;

  const RouteProgressSnapshot({
    required this.snappedLat,
    required this.snappedLng,
    required this.completedCoordinates,
    required this.remainingCoordinates,
    required this.forwardBearingDeg,
    required this.remainingDistanceMeters,
    required this.traveledOnRouteMeters,
    required this.distanceOffRouteMeters,
    required this.progressFraction,
    required this.isArrived,
  });

  double get remainingDistanceKm => remainingDistanceMeters / 1000.0;
}

/// Pure-Dart geometry engine for forward route navigation:
/// - Snaps the runner's GPS position onto the closest segment of the route
/// - Splits the route into passed (behind) and forward (ahead) polylines
/// - Computes a smooth look-ahead bearing so the arrow & camera face forward
/// - Calculates accurate remaining distance along the actual street polyline
class RouteProgressTracker {
  /// Snap threshold: if user is within this distance of the route, snap the
  /// navigation arrow cleanly onto the route line.
  static const double snapThresholdMeters = 40.0;

  /// Look-ahead distance along the remaining route for smooth turn orientation.
  static const double lookAheadMeters = 25.0;

  /// Arrival threshold at the destination endpoint.
  static const double arrivalThresholdMeters = 20.0;

  /// Computes live route progress for `(userLat, userLng)` along `routeCoords`
  /// where each coordinate is `[longitude, latitude]`.
  ///
  /// Optionally pass `minSegmentIndex` to bias forward progression and prevent
  /// snapping backward onto earlier overlapping loops.
  static RouteProgressSnapshot computeProgress({
    required List<List<double>> routeCoords,
    required double userLat,
    required double userLng,
    double? fallbackHeadingDeg,
  }) {
    if (routeCoords.isEmpty) {
      return RouteProgressSnapshot(
        snappedLat: userLat,
        snappedLng: userLng,
        completedCoordinates: const [],
        remainingCoordinates: const [],
        forwardBearingDeg: _normalizeBearing(fallbackHeadingDeg ?? 0.0),
        remainingDistanceMeters: 0.0,
        traveledOnRouteMeters: 0.0,
        distanceOffRouteMeters: 0.0,
        progressFraction: 0.0,
        isArrived: false,
      );
    }

    if (routeCoords.length == 1) {
      final pLng = routeCoords.first[0];
      final pLat = routeCoords.first[1];
      final dist = haversineMeters(userLat, userLng, pLat, pLng);
      return RouteProgressSnapshot(
        snappedLat: pLat,
        snappedLng: pLng,
        completedCoordinates: [
          [userLng, userLat],
          [pLng, pLat],
        ],
        remainingCoordinates: [
          [pLng, pLat],
        ],
        forwardBearingDeg: computeBearing(userLat, userLng, pLat, pLng),
        remainingDistanceMeters: dist,
        traveledOnRouteMeters: 0.0,
        distanceOffRouteMeters: dist,
        progressFraction: dist <= arrivalThresholdMeters ? 1.0 : 0.0,
        isArrived: dist <= arrivalThresholdMeters,
      );
    }

    // Find closest projection across all segments of the route
    int bestSegIndex = 0;
    double bestT = 0.0;
    double bestDistM = double.infinity;
    double bestProjLat = routeCoords.first[1];
    double bestProjLng = routeCoords.first[0];

    for (int i = 0; i < routeCoords.length - 1; i++) {
      final aLng = routeCoords[i][0];
      final aLat = routeCoords[i][1];
      final bLng = routeCoords[i + 1][0];
      final bLat = routeCoords[i + 1][1];

      final proj = _projectOntoSegment(
        userLat,
        userLng,
        aLat,
        aLng,
        bLat,
        bLng,
      );

      if (proj.distanceMeters < bestDistM) {
        bestDistM = proj.distanceMeters;
        bestSegIndex = i;
        bestT = proj.t;
        bestProjLat = proj.lat;
        bestProjLng = proj.lng;
      }
    }

    final bool shouldSnap = bestDistM <= snapThresholdMeters;
    final double anchorLat = shouldSnap ? bestProjLat : userLat;
    final double anchorLng = shouldSnap ? bestProjLng : userLng;

    // Build passed/behind coordinates: route start -> bestSegIndex -> split point
    final List<List<double>> completed = [];
    for (int i = 0; i <= bestSegIndex; i++) {
      completed.add([routeCoords[i][0], routeCoords[i][1]]);
    }
    if (bestT > 0.001 || bestSegIndex > 0) {
      completed.add([bestProjLng, bestProjLat]);
    }
    if (!shouldSnap) {
      completed.add([userLng, userLat]);
    }

    // Build remaining/ahead coordinates: split point -> bestSegIndex+1 -> route end
    final List<List<double>> remaining = [];
    if (!shouldSnap) {
      remaining.add([userLng, userLat]);
    }
    remaining.add([bestProjLng, bestProjLat]);
    for (int i = bestSegIndex + 1; i < routeCoords.length; i++) {
      remaining.add([routeCoords[i][0], routeCoords[i][1]]);
    }

    // Calculate traveled & remaining polyline distances
    final double traveledM = _polylineLengthMeters(completed);
    final double remainingM = _polylineLengthMeters(remaining);
    final double totalM = traveledM + remainingM;
    final double progress =
        totalM > 0.0 ? (traveledM / totalM).clamp(0.0, 1.0) : 0.0;

    // Compute smooth look-ahead forward bearing along the remaining route
    final double forwardBearing = _computeLookAheadBearing(
      remaining: remaining,
      anchorLat: anchorLat,
      anchorLng: anchorLng,
      fallbackHeadingDeg: fallbackHeadingDeg,
    );

    final destLng = routeCoords.last[0];
    final destLat = routeCoords.last[1];
    final distToDest = haversineMeters(userLat, userLng, destLat, destLng);
    final bool arrived =
        remainingM <= arrivalThresholdMeters || distToDest <= arrivalThresholdMeters;

    return RouteProgressSnapshot(
      snappedLat: anchorLat,
      snappedLng: anchorLng,
      completedCoordinates: completed,
      remainingCoordinates: remaining,
      forwardBearingDeg: forwardBearing,
      remainingDistanceMeters: arrived ? 0.0 : remainingM,
      traveledOnRouteMeters: traveledM,
      distanceOffRouteMeters: bestDistM,
      progressFraction: arrived ? 1.0 : progress,
      isArrived: arrived,
    );
  }

  /// Computes initial forward bearing at the start of a planned route.
  static double initialRouteBearing(List<List<double>> routeCoords) {
    if (routeCoords.length < 2) return 0.0;
    return _computeLookAheadBearing(
      remaining: routeCoords,
      anchorLat: routeCoords.first[1],
      anchorLng: routeCoords.first[0],
      fallbackHeadingDeg: 0.0,
    );
  }

  /// Walks `lookAheadMeters` along the remaining polyline and computes the
  /// compass bearing from the anchor to that look-ahead target.
  static double _computeLookAheadBearing({
    required List<List<double>> remaining,
    required double anchorLat,
    required double anchorLng,
    double? fallbackHeadingDeg,
  }) {
    if (remaining.length < 2) {
      return _normalizeBearing(fallbackHeadingDeg ?? 0.0);
    }

    double accumulated = 0.0;
    for (int i = 0; i < remaining.length - 1; i++) {
      final aLng = remaining[i][0];
      final aLat = remaining[i][1];
      final bLng = remaining[i + 1][0];
      final bLat = remaining[i + 1][1];
      final segLen = haversineMeters(aLat, aLng, bLat, bLng);

      if (accumulated + segLen >= lookAheadMeters && segLen > 0.5) {
        final needed = lookAheadMeters - accumulated;
        final frac = (needed / segLen).clamp(0.0, 1.0);
        final targetLat = aLat + (bLat - aLat) * frac;
        final targetLng = aLng + (bLng - aLng) * frac;
        return computeBearing(anchorLat, anchorLng, targetLat, targetLng);
      }
      accumulated += segLen;
    }

    // Route shorter than lookAheadMeters: aim straight at final destination
    final last = remaining.last;
    final distToEnd = haversineMeters(anchorLat, anchorLng, last[1], last[0]);
    if (distToEnd > 0.5) {
      return computeBearing(anchorLat, anchorLng, last[1], last[0]);
    }
    return _normalizeBearing(fallbackHeadingDeg ?? 0.0);
  }

  /// Projects point `(pLat, pLng)` onto segment `(aLat, aLng) -> (bLat, bLng)`
  /// in local meters using equirectangular projection scaled by `cos(lat)`.
  static _SegmentProjection _projectOntoSegment(
    double pLat,
    double pLng,
    double aLat,
    double aLng,
    double bLat,
    double bLng,
  ) {
    final cosLat = math.cos(pLat * math.pi / 180.0);
    const metersPerDegLat = 111320.0;
    final metersPerDegLng = metersPerDegLat * cosLat;

    final ax = (aLng - pLng) * metersPerDegLng;
    final ay = (aLat - pLat) * metersPerDegLat;
    final bx = (bLng - pLng) * metersPerDegLng;
    final by = (bLat - pLat) * metersPerDegLat;

    final abx = bx - ax;
    final aby = by - ay;
    final abLenSq = abx * abx + aby * aby;

    double t = 0.0;
    if (abLenSq > 1e-9) {
      // Point P is at (0, 0), so AP = (-ax, -ay)
      t = ((-ax) * abx + (-ay) * aby) / abLenSq;
      t = t.clamp(0.0, 1.0);
    }

    final projLat = aLat + (bLat - aLat) * t;
    final projLng = aLng + (bLng - aLng) * t;
    final distM = haversineMeters(pLat, pLng, projLat, projLng);

    return _SegmentProjection(
      lat: projLat,
      lng: projLng,
      t: t,
      distanceMeters: distM,
    );
  }

  /// Total length of a `[[lng, lat], ...]` polyline in meters.
  static double _polylineLengthMeters(List<List<double>> coords) {
    if (coords.length < 2) return 0.0;
    double total = 0.0;
    for (int i = 0; i < coords.length - 1; i++) {
      total += haversineMeters(
        coords[i][1],
        coords[i][0],
        coords[i + 1][1],
        coords[i + 1][0],
      );
    }
    return total;
  }

  /// Haversine spherical distance in meters.
  static double haversineMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const r = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final sinLat = math.sin(dLat / 2.0);
    final sinLon = math.sin(dLon / 2.0);
    final a = sinLat * sinLat +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            sinLon *
            sinLon;
    final c = 2.0 * math.atan2(math.sqrt(a), math.sqrt((1.0 - a).clamp(0.0, 1.0)));
    return r * c;
  }

  /// Forward azimuth (compass bearing) in degrees (`0..360`) from point 1 to point 2.
  static double computeBearing(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final phi1 = lat1 * math.pi / 180.0;
    final phi2 = lat2 * math.pi / 180.0;
    final dLambda = (lon2 - lon1) * math.pi / 180.0;

    final y = math.sin(dLambda) * math.cos(phi2);
    final x = math.cos(phi1) * math.sin(phi2) -
        math.sin(phi1) * math.cos(phi2) * math.cos(dLambda);
    final theta = math.atan2(y, x);
    return _normalizeBearing(theta * 180.0 / math.pi);
  }

  static double _normalizeBearing(double deg) {
    final mod = deg % 360.0;
    return mod < 0 ? mod + 360.0 : mod;
  }
}

class _SegmentProjection {
  final double lat;
  final double lng;
  final double t;
  final double distanceMeters;

  const _SegmentProjection({
    required this.lat,
    required this.lng,
    required this.t,
    required this.distanceMeters,
  });
}
