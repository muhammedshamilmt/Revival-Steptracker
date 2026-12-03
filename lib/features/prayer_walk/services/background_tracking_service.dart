import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BackgroundTrackingService {
  static const String _prefActiveWalkId = 'active_prayer_walk_id';
  static const String _prefIsTracking = 'active_prayer_walk_is_tracking';
  static const String _prefIsPaused = 'active_prayer_walk_is_paused';
  static const String _prefStartTime = 'active_prayer_walk_start_time';

  /// Persist session state so that if the process terminates, it can be recovered
  Future<void> persistActiveSession({
    required String walkId,
    required bool isTracking,
    required bool isPaused,
    required DateTime startedAt,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefActiveWalkId, walkId);
      await prefs.setBool(_prefIsTracking, isTracking);
      await prefs.setBool(_prefIsPaused, isPaused);
      await prefs.setString(_prefStartTime, startedAt.toIso8601String());
    } catch (e) {
      debugPrint('Error persisting active session: $e');
    }
  }

  /// Retrieve active session if app was killed while tracking
  Future<Map<String, dynamic>?> getPersistedActiveSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final walkId = prefs.getString(_prefActiveWalkId);
      final isTracking = prefs.getBool(_prefIsTracking) ?? false;

      if (walkId != null && isTracking) {
        return {
          'walkId': walkId,
          'isTracking': isTracking,
          'isPaused': prefs.getBool(_prefIsPaused) ?? false,
          'startedAt': prefs.getString(_prefStartTime) != null
              ? DateTime.parse(prefs.getString(_prefStartTime)!)
              : DateTime.now(),
        };
      }
      return null;
    } catch (e) {
      debugPrint('Error restoring persisted active session: $e');
      return null;
    }
  }

  /// Clear persisted session state on completion
  Future<void> clearActiveSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefActiveWalkId);
      await prefs.remove(_prefIsTracking);
      await prefs.remove(_prefIsPaused);
      await prefs.remove(_prefStartTime);
    } catch (e) {
      debugPrint('Error clearing active session: $e');
    }
  }
}
