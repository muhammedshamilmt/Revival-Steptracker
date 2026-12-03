import 'dart:async';
import 'step_models.dart';

/// Common platform contract for accurate daily step tracking.
/// Implementations read the OS counter directly (hardware TYPE_STEP_COUNTER on Android,
/// CMPedometer on iOS) without performing custom step detection.
abstract class StepSource {
  /// Initializes the step source and starts OS background tracking
  Future<void> init();

  /// Real-time stream of today's step count updates
  Stream<StepUpdate> watchTodaySteps();

  /// Reads today's current accumulated step total
  Future<int> getTodayStepCount();

  /// Checks if the required system permission is granted
  Future<bool> checkPermission();

  /// Requests the required system permission
  Future<bool> requestPermission();

  /// Checks the hardware sensor availability level
  Future<StepAvailability> checkAvailability();

  /// Checks whether Android battery optimization is enabled (can kill background counting)
  Future<bool> isBatteryOptimized();

  /// Opens the system flow to request battery optimization exemption
  Future<bool> requestBatteryOptimization();

  /// Re-reads current count from OS hardware
  Future<void> refresh();

  /// Disposes listeners
  void dispose();
}
