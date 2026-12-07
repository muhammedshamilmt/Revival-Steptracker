class TrackPoint {
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? accuracy;
  final double? speed; // in meters/sec
  final double? heading;
  final DateTime timestamp;
  final double distanceFromPrevM;

  const TrackPoint({
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.accuracy,
    this.speed,
    this.heading,
    required this.timestamp,
    this.distanceFromPrevM = 0.0,
  });

  TrackPoint copyWith({
    double? latitude,
    double? longitude,
    double? altitude,
    double? accuracy,
    double? speed,
    double? heading,
    DateTime? timestamp,
    double? distanceFromPrevM,
  }) {
    return TrackPoint(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      altitude: altitude ?? this.altitude,
      accuracy: accuracy ?? this.accuracy,
      speed: speed ?? this.speed,
      heading: heading ?? this.heading,
      timestamp: timestamp ?? this.timestamp,
      distanceFromPrevM: distanceFromPrevM ?? this.distanceFromPrevM,
    );
  }

  Map<String, dynamic> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'altitude': altitude,
    'accuracy': accuracy,
    'speed': speed,
    'heading': heading,
    'timestamp': timestamp.toIso8601String(),
    'distanceFromPrevM': distanceFromPrevM,
  };

  factory TrackPoint.fromJson(Map<String, dynamic> json) => TrackPoint(
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    altitude: (json['altitude'] as num?)?.toDouble(),
    accuracy: (json['accuracy'] as num?)?.toDouble(),
    speed: (json['speed'] as num?)?.toDouble(),
    heading: (json['heading'] as num?)?.toDouble(),
    timestamp: DateTime.parse(json['timestamp'] as String),
    distanceFromPrevM: (json['distanceFromPrevM'] as num?)?.toDouble() ?? 0.0,
  );
}

enum RunStatus { idle, running, paused, finished }

class TrackingConfig {
  /// Drops GPS fixes with accuracy worse than this threshold (meters).
  final double maxAccuracyM;

  /// Jitter filter: ignore location updates closer than this distance (meters).
  final double minStepM;

  /// Implied speed ceiling: fixes with implied speed above this are dropped as teleports (m/s).
  final double maxSpeedMs;

  /// Native GPS distance filter parameter for location stream (meters).
  final int distanceFilterM;

  /// Exponential smoothing factor for coordinates (0.0 to 1.0).
  /// Lower means smoother line but slightly more lag behind real position.
  final double routeSmoothing;

  /// If true, active moving time timer stops when runner is stationary.
  final bool autoPause;

  /// Camera pitch angle matching reference 3D perspective (~62 degrees).
  final double duskPitch;

  /// Camera street-level zoom for tracking runner (~17.0).
  final double streetZoom;

  /// Initial globe overview zoom (~1.5).
  final double globeZoom;

  /// 3D globe fly-in duration in milliseconds (~7000ms).
  final int flyInDurationMs;

  /// Seconds without a GPS fix before speed is automatically zeroed out.
  final int staleFixTimeoutSec;

  const TrackingConfig({
    this.maxAccuracyM = 25.0,
    this.minStepM = 2.0,
    this.maxSpeedMs = 12.0,
    this.distanceFilterM = 3,
    this.routeSmoothing = 0.6,
    this.autoPause = false,
    this.duskPitch = 62.0,
    this.streetZoom = 17.0,
    this.globeZoom = 1.5,
    this.flyInDurationMs = 7000,
    this.staleFixTimeoutSec = 3,
  });
}

/// Controls whether a walk's covered map & notes are visible on the community map.
enum WalkVisibility {
  community,
  private;

  bool get isPrivate => this == WalkVisibility.private;
}

/// A note pinned at a GPS coordinate during a walk.
class WalkNote {
  final String id;
  final String text;
  final double latitude;
  final double longitude;
  final DateTime timestamp;

  const WalkNote({
    required this.id,
    required this.text,
    required this.latitude,
    required this.longitude,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'latitude': latitude,
    'longitude': longitude,
    'timestamp': timestamp.toIso8601String(),
  };

  factory WalkNote.fromJson(Map<String, dynamic> json) => WalkNote(
    id: json['id'] as String,
    text: json['text'] as String,
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    timestamp: DateTime.parse(json['timestamp'] as String),
  );
}

/// Completed walk archive including visibility setting, route coordinates, and pinned notes.
class SavedWalkRecord {
  final String id;
  final DateTime completedAt;
  final double distanceKm;
  final int steps;
  final int durationSeconds;
  final WalkVisibility visibility;
  final String? locationLabel;
  final List<List<double>> coordinates; // [[lng, lat], ...]
  final List<WalkNote> notes;

  const SavedWalkRecord({
    required this.id,
    required this.completedAt,
    required this.distanceKm,
    required this.steps,
    required this.durationSeconds,
    required this.visibility,
    this.locationLabel,
    this.coordinates = const [],
    this.notes = const [],
  });

  SavedWalkRecord copyWith({WalkVisibility? visibility}) {
    return SavedWalkRecord(
      id: id,
      completedAt: completedAt,
      distanceKm: distanceKm,
      steps: steps,
      durationSeconds: durationSeconds,
      visibility: visibility ?? this.visibility,
      locationLabel: locationLabel,
      coordinates: coordinates,
      notes: notes,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'completedAt': completedAt.toIso8601String(),
    'distanceKm': distanceKm,
    'steps': steps,
    'durationSeconds': durationSeconds,
    'visibility': visibility.name,
    'locationLabel': locationLabel,
    'coordinates': coordinates,
    'notes': notes.map((n) => n.toJson()).toList(),
  };

  factory SavedWalkRecord.fromJson(Map<String, dynamic> json) {
    final rawVis = json['visibility'] as String?;
    final visibility = WalkVisibility.values.firstWhere(
      (v) => v.name == rawVis,
      orElse: () => WalkVisibility.community,
    );
    final rawCoords = json['coordinates'] as List<dynamic>? ?? const [];
    final coords = rawCoords
        .map(
          (c) =>
              (c as List<dynamic>).map((v) => (v as num).toDouble()).toList(),
        )
        .toList();
    final rawNotes = json['notes'] as List<dynamic>? ?? const [];
    final parsedNotes = rawNotes
        .map((n) => WalkNote.fromJson(n as Map<String, dynamic>))
        .toList();

    return SavedWalkRecord(
      id: json['id'] as String,
      completedAt: DateTime.parse(json['completedAt'] as String),
      distanceKm: (json['distanceKm'] as num).toDouble(),
      steps: (json['steps'] as num).toInt(),
      durationSeconds: (json['durationSeconds'] as num).toInt(),
      visibility: visibility,
      locationLabel: json['locationLabel'] as String?,
      coordinates: coords,
      notes: parsedNotes,
    );
  }
}

/// Filters saved walks to only those shared with the community coverage map.
List<SavedWalkRecord> filterWalksForCommunity(List<SavedWalkRecord> records) {
  return records
      .where((r) => r.visibility == WalkVisibility.community)
      .toList();
}
