class WalkSegment {
  final String id;
  final String walkId;
  final int segmentIndex;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final int steps;
  final double distanceMeters;

  WalkSegment({
    required this.id,
    required this.walkId,
    required this.segmentIndex,
    required this.startedAt,
    this.finishedAt,
    this.steps = 0,
    this.distanceMeters = 0.0,
  });

  int get durationSeconds {
    final end = finishedAt ?? DateTime.now();
    return end.difference(startedAt).inSeconds;
  }

  WalkSegment copyWith({
    String? id,
    String? walkId,
    int? segmentIndex,
    DateTime? startedAt,
    DateTime? finishedAt,
    int? steps,
    double? distanceMeters,
  }) {
    return WalkSegment(
      id: id ?? this.id,
      walkId: walkId ?? this.walkId,
      segmentIndex: segmentIndex ?? this.segmentIndex,
      startedAt: startedAt ?? this.startedAt,
      finishedAt: finishedAt ?? this.finishedAt,
      steps: steps ?? this.steps,
      distanceMeters: distanceMeters ?? this.distanceMeters,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'walk_id': walkId,
      'segment_index': segmentIndex,
      'started_at': startedAt.toIso8601String(),
      'finished_at': finishedAt?.toIso8601String(),
      'steps': steps,
      'distance_meters': distanceMeters,
    };
  }

  Map<String, dynamic> toSupabase() {
    return {
      'id': id,
      'walk_id': walkId,
      'segment_index': segmentIndex,
      'started_at': startedAt.toUtc().toIso8601String(),
      if (finishedAt != null) 'finished_at': finishedAt!.toUtc().toIso8601String(),
      'steps': steps,
      'distance_meters': distanceMeters,
    };
  }

  factory WalkSegment.fromMap(Map<String, dynamic> map) {
    return WalkSegment(
      id: map['id'] as String,
      walkId: map['walk_id'] as String,
      segmentIndex: (map['segment_index'] as num?)?.toInt() ?? 0,
      startedAt: DateTime.parse(map['started_at'] as String),
      finishedAt: map['finished_at'] != null ? DateTime.parse(map['finished_at'] as String) : null,
      steps: (map['steps'] as num?)?.toInt() ?? 0,
      distanceMeters: (map['distance_meters'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
