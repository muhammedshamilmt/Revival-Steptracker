import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'run_models.dart';

/// Appends points to a crash-safe NDJSON file during the run.
class RunStorage {
  static const String currentRunFilename = 'current_run_track.jsonl';
  static const String completedWalksFilename = 'completed_walks.jsonl';
  File? _file;
  IOSink? _sink;
  bool _initialized = false;

  bool get _isTesting =>
      !const bool.fromEnvironment('dart.vm.product') &&
      Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> init() async {
    if (_isTesting || _initialized) return;

    try {
      final dir = await getApplicationDocumentsDirectory();
      _file = File('${dir.path}/$currentRunFilename');
      _sink = _file!.openWrite(mode: FileMode.append);
      _initialized = true;
    } catch (e) {
      debugPrint('RunStorage init error: $e');
    }
  }

  /// Append a single TrackPoint as a JSON line.
  Future<void> appendPoint(TrackPoint point) async {
    if (_isTesting) return;
    try {
      if (!_initialized || _sink == null) {
        await init();
      }
      final line = jsonEncode(point.toJson());
      _sink?.writeln(line);
      await _sink?.flush();
    } catch (e) {
      debugPrint('RunStorage appendPoint error: $e');
    }
  }

  /// Load points recorded in the current active run.
  Future<List<TrackPoint>> loadCurrentRun() async {
    if (_isTesting) return [];
    try {
      if (_file == null) {
        final dir = await getApplicationDocumentsDirectory();
        _file = File('${dir.path}/$currentRunFilename');
      }
      if (!await _file!.exists()) return [];

      final lines = await _file!.readAsLines();
      final points = <TrackPoint>[];
      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        try {
          final json = jsonDecode(trimmed) as Map<String, dynamic>;
          points.add(TrackPoint.fromJson(json));
        } catch (_) {}
      }
      return points;
    } catch (e) {
      debugPrint('RunStorage loadCurrentRun error: $e');
      return [];
    }
  }

  /// Clear the current run tracking file.
  Future<void> clearCurrentRun() async {
    if (_isTesting) return;
    try {
      await _sink?.close();
      _sink = null;
      _initialized = false;
      if (_file != null && await _file!.exists()) {
        await _file!.delete();
      }
    } catch (e) {
      debugPrint('RunStorage clearCurrentRun error: $e');
    }
  }

  /// Archive the completed run to a timestamped file.
  Future<String?> archiveRun(String runId) async {
    if (_isTesting) return null;
    try {
      await _sink?.close();
      _sink = null;
      _initialized = false;

      if (_file != null && await _file!.exists()) {
        final dir = await getApplicationDocumentsDirectory();
        final targetPath = '${dir.path}/run_$runId.jsonl';
        await _file!.rename(targetPath);
        _file = null;
        return targetPath;
      }
      return null;
    } catch (e) {
      debugPrint('RunStorage archiveRun error: $e');
      return null;
    }
  }

  /// Append a completed walk record to local persistent storage.
  Future<void> saveWalkRecord(SavedWalkRecord record) async {
    if (_isTesting) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$completedWalksFilename');
      await file.writeAsString(
        '${jsonEncode(record.toJson())}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (e) {
      debugPrint('RunStorage saveWalkRecord error: $e');
    }
  }

  /// Load saved walk records, optionally filtered by community vs private visibility.
  Future<List<SavedWalkRecord>> loadWalkRecords({
    WalkVisibility? visibilityFilter,
  }) async {
    if (_isTesting) return [];
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$completedWalksFilename');
      if (!await file.exists()) return [];

      final lines = await file.readAsLines();
      final records = <SavedWalkRecord>[];
      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        try {
          final json = jsonDecode(trimmed) as Map<String, dynamic>;
          final record = SavedWalkRecord.fromJson(json);
          if (visibilityFilter == null ||
              record.visibility == visibilityFilter) {
            records.add(record);
          }
        } catch (_) {}
      }
      return records;
    } catch (e) {
      debugPrint('RunStorage loadWalkRecords error: $e');
      return [];
    }
  }

  /// Update the privacy visibility of an archived walk by ID.
  Future<void> updateWalkVisibility(
    String walkId,
    WalkVisibility visibility,
  ) async {
    if (_isTesting) return;
    try {
      final records = await loadWalkRecords();
      final idx = records.indexWhere((r) => r.id == walkId);
      if (idx == -1) return;

      records[idx] = records[idx].copyWith(visibility: visibility);
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$completedWalksFilename');
      final buffer = StringBuffer();
      for (final r in records) {
        buffer.writeln(jsonEncode(r.toJson()));
      }
      await file.writeAsString(buffer.toString(), flush: true);
    } catch (e) {
      debugPrint('RunStorage updateWalkVisibility error: $e');
    }
  }

  Future<void> dispose() async {
    await _sink?.close();
    _sink = null;
    _initialized = false;
  }
}
