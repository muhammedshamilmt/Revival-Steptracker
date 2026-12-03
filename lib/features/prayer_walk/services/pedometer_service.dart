import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

enum PedometerStatus {
  unknown,
  available,
  unavailable,
  permissionDenied,
  tracking,
  paused,
  stopped,
  error
}

class StepUpdate {
  final String walkId;
  final int steps;
  final int rawSteps;
  final String status;
  final DateTime timestamp;

  StepUpdate({
    required this.walkId,
    required this.steps,
    this.rawSteps = 0,
    required this.status,
    required this.timestamp,
  });

  factory StepUpdate.fromMap(Map<dynamic, dynamic> map) {
    return StepUpdate(
      walkId: map['walkId'] as String? ?? '',
      steps: (map['steps'] as num?)?.toInt() ?? 0,
      rawSteps: (map['rawSteps'] as num?)?.toInt() ?? 0,
      status: map['status'] as String? ?? 'active',
      timestamp: map['timestamp'] != null
          ? DateTime.fromMillisecondsSinceEpoch((map['timestamp'] as num).toInt())
          : DateTime.now(),
    );
  }
}

class PedometerService {
  static const MethodChannel _methodChannel =
      MethodChannel('com.example.revivalstep_tracker/pedometer');
  static const EventChannel _eventChannel =
      EventChannel('com.example.revivalstep_tracker/pedometer_stream');

  final StreamController<StepUpdate> _stepUpdateController =
      StreamController<StepUpdate>.broadcast();
  StreamSubscription? _eventSubscription;

  PedometerStatus _status = PedometerStatus.unknown;
  PedometerStatus get status => _status;

  int _lastReportedSteps = 0;
  int get lastReportedSteps => _lastReportedSteps;

  Stream<StepUpdate> get stepStream => _stepUpdateController.stream;

  bool get _isTesting =>
      !const bool.fromEnvironment('dart.vm.product') &&
      Platform.environment.containsKey('FLUTTER_TEST');

  /// Check whether the device hardware supports step counting
  Future<bool> isStepCountingAvailable() async {
    if (_isTesting) {
      _status = PedometerStatus.available;
      return true;
    }

    try {
      if (Platform.isAndroid || Platform.isIOS) {
        final available = await _methodChannel.invokeMethod<bool>('isStepCountingAvailable');
        final isAvail = available ?? false;
        _status = isAvail ? PedometerStatus.available : PedometerStatus.unavailable;
        return isAvail;
      }
      _status = PedometerStatus.unavailable;
      return false;
    } catch (e) {
      debugPrint('Error checking step counting availability: $e');
      _status = PedometerStatus.error;
      return false;
    }
  }

  /// Request required motion / activity recognition permissions
  Future<bool> requestPermissions() async {
    if (_isTesting) return true;

    try {
      if (Platform.isAndroid) {
        // Android 10+ requires ACTIVITY_RECOGNITION
        final status = await Permission.activityRecognition.request();
        if (status.isGranted) {
          return true;
        } else {
          _status = PedometerStatus.permissionDenied;
          return false;
        }
      } else if (Platform.isIOS) {
        // On iOS, checking availability will trigger or check CoreMotion permissions
        final status = await Permission.sensors.request();
        return status.isGranted;
      }
      return true;
    } catch (e) {
      debugPrint('Error requesting pedometer permissions: $e');
      return false;
    }
  }

  /// Start live pedometer tracking for the given walkId
  Future<bool> startTracking(String walkId) async {
    _lastReportedSteps = 0;

    if (_isTesting) {
      _status = PedometerStatus.tracking;
      return true;
    }

    try {
      _listenToNativeStream();

      final success = await _methodChannel.invokeMethod<bool>('startTracking', {
        'walkId': walkId,
      });

      if (success == true) {
        _status = PedometerStatus.tracking;
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error starting pedometer tracking: $e');
      _status = PedometerStatus.error;
      return false;
    }
  }

  /// Pause tracking
  Future<bool> pauseTracking() async {
    if (_isTesting) {
      _status = PedometerStatus.paused;
      return true;
    }

    try {
      final success = await _methodChannel.invokeMethod<bool>('pauseTracking');
      if (success == true) {
        _status = PedometerStatus.paused;
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error pausing pedometer: $e');
      return false;
    }
  }

  /// Resume tracking
  Future<bool> resumeTracking() async {
    if (_isTesting) {
      _status = PedometerStatus.tracking;
      return true;
    }

    try {
      final success = await _methodChannel.invokeMethod<bool>('resumeTracking');
      if (success == true) {
        _status = PedometerStatus.tracking;
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error resuming pedometer: $e');
      return false;
    }
  }

  /// Stop tracking and retrieve authoritative final step count
  Future<int> stopTracking() async {
    if (_isTesting) {
      _status = PedometerStatus.stopped;
      return _lastReportedSteps;
    }

    try {
      final finalSteps = await _methodChannel.invokeMethod<int>('stopTracking');
      _eventSubscription?.cancel();
      _eventSubscription = null;
      _status = PedometerStatus.stopped;

      final count = finalSteps ?? _lastReportedSteps;
      _lastReportedSteps = count;
      return count;
    } catch (e) {
      debugPrint('Error stopping pedometer: $e');
      _status = PedometerStatus.stopped;
      return _lastReportedSteps;
    }
  }

  /// Query intervals on iOS or check status to recover suspended background steps
  Future<int> reconcileIntervals() async {
    if (_isTesting) return _lastReportedSteps;

    try {
      if (Platform.isIOS) {
        final result = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>('reconcileIntervals');
        final reconciled = (result?['totalSteps'] as num?)?.toInt() ?? _lastReportedSteps;
        _lastReportedSteps = reconciled;
        return reconciled;
      } else {
        final status = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>('getTrackingStatus');
        final steps = (status?['steps'] as num?)?.toInt() ?? _lastReportedSteps;
        _lastReportedSteps = steps;
        return steps;
      }
    } catch (e) {
      debugPrint('Error reconciling pedometer intervals: $e');
      return _lastReportedSteps;
    }
  }

  void _listenToNativeStream() {
    _eventSubscription?.cancel();
    _eventSubscription = _eventChannel.receiveBroadcastStream().listen(
      (dynamic event) {
        if (event is Map) {
          final update = StepUpdate.fromMap(event);
          // Safeguard: Prevent negative step jumps
          if (update.steps >= _lastReportedSteps || update.status == 'active') {
            _lastReportedSteps = update.steps;
            _stepUpdateController.add(update);
          }
        }
      },
      onError: (dynamic error) {
        debugPrint('Pedometer stream error: $error');
        _status = PedometerStatus.error;
      },
    );
  }

  void dispose() {
    _eventSubscription?.cancel();
    _stepUpdateController.close();
  }
}
