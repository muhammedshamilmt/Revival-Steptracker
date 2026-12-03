class PrayerWalk {
  final String id;
  final String? userId;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final int totalSteps;
  final double distanceMeters;
  final int durationSeconds;
  final String status; // 'active', 'paused', 'completed'
  final String platform; // 'Android' or 'iOS'
  final DateTime createdAt;
  final bool isSynced;

  PrayerWalk({
    required this.id,
    this.userId,
    required this.startedAt,
    this.finishedAt,
    this.totalSteps = 0,
    this.distanceMeters = 0.0,
    this.durationSeconds = 0,
    this.status = 'active',
    required this.platform,
    DateTime? createdAt,
    this.isSynced = false,
  }) : createdAt = createdAt ?? DateTime.now();

  double get distanceKm => distanceMeters / 1000.0;

  double get averagePaceMinPerKm {
    if (distanceKm <= 0.01 || durationSeconds <= 0) return 0.0;
    return (durationSeconds / 60.0) / distanceKm;
  }

  double get estimatedStepLengthMeters {
    if (totalSteps <= 0) return 0.0;
    return distanceMeters / totalSteps;
  }

  PrayerWalk copyWith({
    String? id,
    String? userId,
    DateTime? startedAt,
    DateTime? finishedAt,
    int? totalSteps,
    double? distanceMeters,
    int? durationSeconds,
    String? status,
    String? platform,
    DateTime? createdAt,
    bool? isSynced,
  }) {
    return PrayerWalk(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      startedAt: startedAt ?? this.startedAt,
      finishedAt: finishedAt ?? this.finishedAt,
      totalSteps: totalSteps ?? this.totalSteps,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      status: status ?? this.status,
      platform: platform ?? this.platform,
      createdAt: createdAt ?? this.createdAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'user_id': userId,
      'started_at': startedAt.toIso8601String(),
      'finished_at': finishedAt?.toIso8601String(),
      'total_steps': totalSteps,
      'distance_meters': distanceMeters,
      'duration_seconds': durationSeconds,
      'status': status,
      'platform': platform,
      'created_at': createdAt.toIso8601String(),
      'is_synced': isSynced ? 1 : 0,
    };
  }

  Map<String, dynamic> toSupabase() {
    return {
      'id': id,
      if (userId != null) 'user_id': userId,
      'started_at': startedAt.toUtc().toIso8601String(),
      if (finishedAt != null) 'finished_at': finishedAt!.toUtc().toIso8601String(),
      'total_steps': totalSteps,
      'distance_meters': distanceMeters,
      'duration_seconds': durationSeconds,
      'status': status,
      'platform': platform,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  factory PrayerWalk.fromMap(Map<String, dynamic> map) {
    return PrayerWalk(
      id: map['id'] as String,
      userId: map['user_id'] as String?,
      startedAt: DateTime.parse(map['started_at'] as String),
      finishedAt: map['finished_at'] != null ? DateTime.parse(map['finished_at'] as String) : null,
      totalSteps: (map['total_steps'] as num?)?.toInt() ?? 0,
      distanceMeters: (map['distance_meters'] as num?)?.toDouble() ?? 0.0,
      durationSeconds: (map['duration_seconds'] as num?)?.toInt() ?? 0,
      status: map['status'] as String? ?? 'completed',
      platform: map['platform'] as String? ?? 'Unknown',
      createdAt: map['created_at'] != null ? DateTime.parse(map['created_at'] as String) : DateTime.now(),
      isSynced: (map['is_synced'] as int? ?? 0) == 1,
    );
  }
}
