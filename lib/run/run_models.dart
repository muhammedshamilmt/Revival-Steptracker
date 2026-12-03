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
        distanceFromPrevM:
            (json['distanceFromPrevM'] as num?)?.toDouble() ?? 0.0,
      );
}

enum RunStatus {
  idle,
  running,
  paused,
  finished,
}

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
