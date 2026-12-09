import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/guard_models.dart';

class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'sgvs_standalone.db');
    _db = await openDatabase(
      fullPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE cached_guards (
            id TEXT PRIMARY KEY,
            pin TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE cached_checkpoints (
            id TEXT PRIMARY KEY,
            post_id TEXT NOT NULL,
            sequence INTEGER NOT NULL,
            payload_json TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE offline_queue (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            action_type TEXT NOT NULL,
            endpoint TEXT NOT NULL,
            method TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            created_at TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'PENDING'
          )
        ''');

        await db.execute('''
          CREATE TABLE local_history (
            id TEXT PRIMARY KEY,
            guard_id TEXT NOT NULL,
            post_name TEXT NOT NULL,
            type TEXT NOT NULL,
            timestamp TEXT NOT NULL,
            distance REAL NOT NULL,
            status TEXT NOT NULL,
            is_offline_pending INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    );
    return _db!;
  }

  // Cache Guard Credentials for Offline Login
  Future<void> cacheGuardSession(GuardSession guard, String pin) async {
    final db = await database;
    await db.insert(
      'cached_guards',
      {
        'id': guard.id.toUpperCase(),
        'pin': pin,
        'payload_json': jsonEncode(guard.toJson()),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<GuardSession?> getCachedGuardLogin(String guardId, String pin) async {
    final db = await database;
    final rows = await db.query(
      'cached_guards',
      where: 'UPPER(id) = ? AND pin = ?',
      whereArgs: [guardId.trim().toUpperCase(), pin.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final jsonMap = jsonDecode(rows.first['payload_json'] as String) as Map<String, dynamic>;
    return GuardSession.fromJson(jsonMap);
  }

  // Cache Patrol Checkpoints for Offline Patrols
  Future<void> cacheCheckpoints(String postId, List<PatrolCheckpoint> checkpoints) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('cached_checkpoints', where: 'post_id = ?', whereArgs: [postId]);
      for (final cp in checkpoints) {
        await txn.insert('cached_checkpoints', {
          'id': cp.id,
          'post_id': postId,
          'sequence': cp.sequence,
          'payload_json': jsonEncode(cp.toJson()),
        });
      }
    });
  }

  Future<List<PatrolCheckpoint>> getCachedCheckpoints(String postId) async {
    final db = await database;
    final rows = await db.query(
      'cached_checkpoints',
      where: 'post_id = ?',
      whereArgs: [postId],
      orderBy: 'sequence ASC',
    );
    return rows
        .map((r) => PatrolCheckpoint.fromJson(jsonDecode(r['payload_json'] as String) as Map<String, dynamic>))
        .toList();
  }

  // Offline Queue Operations
  Future<int> enqueueAction({
    required String actionType,
    required String endpoint,
    required String method,
    required Map<String, dynamic> payload,
  }) async {
    final db = await database;
    return db.insert('offline_queue', {
      'action_type': actionType,
      'endpoint': endpoint,
      'method': method,
      'payload_json': jsonEncode(payload),
      'created_at': DateTime.now().toIso8601String(),
      'status': 'PENDING',
    });
  }

  Future<List<Map<String, dynamic>>> getPendingQueue() async {
    final db = await database;
    return db.query('offline_queue', where: 'status = ?', whereArgs: ['PENDING'], orderBy: 'id ASC');
  }

  Future<int> getPendingCount() async {
    final db = await database;
    final res = await db.rawQuery("SELECT COUNT(*) as cnt FROM offline_queue WHERE status = 'PENDING'");
    return Sqflite.firstIntValue(res) ?? 0;
  }

  Future<void> markQueueSynced(int id) async {
    final db = await database;
    await db.update('offline_queue', {'status': 'SYNCED'}, where: 'id = ?', whereArgs: [id]);
  }

  // Local History
  Future<void> saveLocalHistory(AttendanceLogItem item) async {
    final db = await database;
    await db.insert(
      'local_history',
      {
        'id': item.id,
        'guard_id': item.guardId,
        'post_name': item.postName,
        'type': item.type,
        'timestamp': item.timestamp,
        'distance': item.distance,
        'status': item.status,
        'is_offline_pending': item.isOfflinePending ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<AttendanceLogItem>> getLocalHistory(String guardId) async {
    final db = await database;
    final rows = await db.query(
      'local_history',
      where: 'UPPER(guard_id) = ?',
      whereArgs: [guardId.toUpperCase()],
      orderBy: 'timestamp DESC',
      limit: 50,
    );
    return rows
        .map((r) => AttendanceLogItem(
              id: r['id'] as String,
              guardId: r['guard_id'] as String,
              postName: r['post_name'] as String,
              type: r['type'] as String,
              timestamp: r['timestamp'] as String,
              distance: (r['distance'] as num).toDouble(),
              status: r['status'] as String,
              isOfflinePending: (r['is_offline_pending'] as int) == 1,
            ))
        .toList();
  }
}
