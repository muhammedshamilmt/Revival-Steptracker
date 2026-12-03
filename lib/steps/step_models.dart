/// Availability status of hardware step counting sensors
enum StepAvailability {
  /// Hardware step counter available and active (highest accuracy & lowest battery usage)
  available,

  /// No hardware step counter available; falling back to accelerometer / legacy sensor
  lowAccuracySensor,

  /// Device does not support pedometer tracking
  noHardwareCounter,

  /// Platform unsupported (e.g. web or desktop)
  unsupportedPlatform,

  /// User has not granted activity recognition permission
  permissionDenied,
}

/// An immutable step count update from the active platform step source
class StepUpdate {
  /// Steps counted today since midnight
  final int steps;

  /// Optional physical distance in meters (reported by iOS CMPedometer)
  final double? distanceMeters;

  /// Timestamp of the step update
  final DateTime timestamp;

  /// Hardware sensor availability state
  final StepAvailability availability;

  const StepUpdate({
    required this.steps,
    this.distanceMeters,
    required this.timestamp,
    this.availability = StepAvailability.available,
  });

  @override
  String toString() =>
      'StepUpdate(steps: $steps, distance: ${distanceMeters?.toStringAsFixed(1)}m, time: $timestamp, availability: $availability)';
}
