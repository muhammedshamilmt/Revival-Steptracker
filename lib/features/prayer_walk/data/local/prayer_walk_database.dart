import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/prayer_walk.dart';
import '../models/walk_segment.dart';
import '../models/walk_location.dart';

class PrayerWalkDatabase {
  static final PrayerWalkDatabase instance = PrayerWalkDatabase._init();
  static Database? _database;

  PrayerWalkDatabase._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('prayer_walks.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 1,
      onCreate: _createDB,
    );
  }

  Future<void> _createDB(Database db, int version) async {
    // 1. prayer_walks table
    await db.execute('''
      CREATE TABLE prayer_walks (
        id TEXT PRIMARY KEY,
        user_id TEXT,
        started_at TEXT NOT NULL,
        finished_at TEXT,
        total_steps INTEGER NOT NULL DEFAULT 0,
        distance_meters REAL NOT NULL DEFAULT 0.0,
        duration_seconds INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'active',
        platform TEXT NOT NULL,
        created_at TEXT NOT NULL,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 2. prayer_walk_segments table
    await db.execute('''
      CREATE TABLE prayer_walk_segments (
        id TEXT PRIMARY KEY,
        walk_id TEXT NOT NULL,
        segment_index INTEGER NOT NULL DEFAULT 0,
        started_at TEXT NOT NULL,
        finished_at TEXT,
        steps INTEGER NOT NULL DEFAULT 0,
        distance_meters REAL NOT NULL DEFAULT 0.0,
        FOREIGN KEY (walk_id) REFERENCES prayer_walks (id) ON DELETE CASCADE
      )
    ''');

    // 3. prayer_walk_locations table
    await db.execute('''
      CREATE TABLE prayer_walk_locations (
        id TEXT PRIMARY KEY,
        walk_id TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        altitude REAL,
        accuracy REAL,
        speed REAL,
        timestamp TEXT NOT NULL,
        FOREIGN KEY (walk_id) REFERENCES prayer_walks (id) ON DELETE CASCADE
      )
    ''');
  }

  // --- PrayerWalk CRUD ---
  Future<void> insertOrUpdateWalk(PrayerWalk walk) async {
    final db = await database;
    await db.insert(
      'prayer_walks',
      walk.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<PrayerWalk?> getWalk(String id) async {
    final db = await database;
    final maps = await db.query(
      'prayer_walks',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (maps.isNotEmpty) {
      return PrayerWalk.fromMap(maps.first);
    }
    return null;
  }

  Future<List<PrayerWalk>> getAllWalks() async {
    final db = await database;
    final result = await db.query('prayer_walks', orderBy: 'started_at DESC');
    return result.map((map) => PrayerWalk.fromMap(map)).toList();
  }

  Future<List<PrayerWalk>> getUnsyncedWalks() async {
    final db = await database;
    final result = await db.query('prayer_walks', where: 'is_synced = 0');
    return result.map((map) => PrayerWalk.fromMap(map)).toList();
  }

  Future<void> markWalkSynced(String id) async {
    final db = await database;
    await db.update(
      'prayer_walks',
      {'is_synced': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // --- Segments CRUD ---
  Future<void> insertSegment(WalkSegment segment) async {
    final db = await database;
    await db.insert(
      'prayer_walk_segments',
      segment.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<WalkSegment>> getSegmentsForWalk(String walkId) async {
    final db = await database;
    final result = await db.query(
      'prayer_walk_segments',
      where: 'walk_id = ?',
      whereArgs: [walkId],
      orderBy: 'segment_index ASC',
    );
    return result.map((map) => WalkSegment.fromMap(map)).toList();
  }

  // --- Locations CRUD ---
  Future<void> insertLocation(WalkLocation location) async {
    final db = await database;
    await db.insert(
      'prayer_walk_locations',
      location.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<WalkLocation>> getLocationsForWalk(String walkId) async {
    final db = await database;
    final result = await db.query(
      'prayer_walk_locations',
      where: 'walk_id = ?',
      whereArgs: [walkId],
      orderBy: 'timestamp ASC',
    );
    return result.map((map) => WalkLocation.fromMap(map)).toList();
  }

  Future<void> close() async {
    final db = await database;
    await db.close();
  }
}
