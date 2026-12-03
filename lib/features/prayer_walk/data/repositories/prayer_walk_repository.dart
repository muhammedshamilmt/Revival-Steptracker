import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../local/prayer_walk_database.dart';
import '../models/prayer_walk.dart';
import '../models/walk_segment.dart';
import '../models/walk_location.dart';

class PrayerWalkRepository {
  final PrayerWalkDatabase _localDb;

  PrayerWalkRepository({PrayerWalkDatabase? localDb})
      : _localDb = localDb ?? PrayerWalkDatabase.instance;

  // Local Operations
  Future<void> saveWalk(PrayerWalk walk) async {
    await _localDb.insertOrUpdateWalk(walk);
  }

  Future<PrayerWalk?> getWalk(String id) async {
    return await _localDb.getWalk(id);
  }

  Future<List<PrayerWalk>> getAllWalks() async {
    return await _localDb.getAllWalks();
  }

  Future<void> saveSegment(WalkSegment segment) async {
    await _localDb.insertSegment(segment);
  }

  Future<List<WalkSegment>> getSegments(String walkId) async {
    return await _localDb.getSegmentsForWalk(walkId);
  }

  Future<void> saveLocation(WalkLocation location) async {
    await _localDb.insertLocation(location);
  }

  Future<List<WalkLocation>> getLocations(String walkId) async {
    return await _localDb.getLocationsForWalk(walkId);
  }

  // Supabase Cloud Sync
  // Safely syncs completed or updated walks to Supabase backend with RLS protection
  Future<bool> syncPendingWalks() async {
    try {
      // Check if Supabase is initialized
      try {
        Supabase.instance.client;
      } catch (_) {
        debugPrint('Supabase not initialized, skipping remote sync');
        return false;
      }

      final client = Supabase.instance.client;
      final currentUser = client.auth.currentUser;
      final unsynced = await _localDb.getUnsyncedWalks();

      if (unsynced.isEmpty) return true;

      for (final walk in unsynced) {
        final walkToUpload = currentUser != null && walk.userId == null
            ? walk.copyWith(userId: currentUser.id)
            : walk;

        // Upsert prayer walk record
        await client.from('prayer_walks').upsert(walkToUpload.toSupabase());

        // Sync segments
        final segments = await _localDb.getSegmentsForWalk(walk.id);
        if (segments.isNotEmpty) {
          final segmentsPayload = segments.map((s) => s.toSupabase()).toList();
          await client.from('prayer_walk_segments').upsert(segmentsPayload);
        }

        // Sync GPS coordinates
        final locations = await _localDb.getLocationsForWalk(walk.id);
        if (locations.isNotEmpty) {
          final locationsPayload = locations.map((l) => l.toSupabase()).toList();
          // Chunk in 200 items max to avoid request payload limits
          for (var i = 0; i < locationsPayload.length; i += 200) {
            final chunk = locationsPayload.sublist(
              i,
              i + 200 > locationsPayload.length ? locationsPayload.length : i + 200,
            );
            await client.from('prayer_walk_locations').upsert(chunk);
          }
        }

        // Mark local record as synced
        await _localDb.markWalkSynced(walk.id);
      }

      return true;
    } catch (e) {
      debugPrint('Sync failed: $e');
      return false;
    }
  }
}
