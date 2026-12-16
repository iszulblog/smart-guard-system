import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/guard_models.dart';
import 'local_db.dart';

class ApiService {
  ApiService._();
  static final ApiService instance = ApiService._();

  static const String defaultBaseUrl = 'https://smart-guard-system.vercel.app';
  static const String _prefBaseUrlKey = 'sgvs_api_base_url';
  static const String _prefSessionKey = 'sgvs_guard_session';

  Future<String> getBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefBaseUrlKey) ?? defaultBaseUrl;
  }

  Future<void> setBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final cleaned = url.trim().replaceAll(RegExp(r'/+$'), '');
    await prefs.setString(_prefBaseUrlKey, cleaned.isEmpty ? defaultBaseUrl : cleaned);
  }

  Future<void> saveRememberedSession(GuardSession? session) async {
    final prefs = await SharedPreferences.getInstance();
    if (session == null) {
      await prefs.remove(_prefSessionKey);
    } else {
      await prefs.setString(_prefSessionKey, jsonEncode(session.toJson()));
    }
  }

  Future<GuardSession?> getRememberedSession() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefSessionKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return GuardSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Login via API, fallback to local SQLite cache if offline
  Future<({bool success, String message, GuardSession? guard, bool offlineMode})> login({
    required String guardId,
    required String pin,
  }) async {
    final baseUrl = await getBaseUrl();
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/auth/guard-login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'guardId': guardId.trim(), 'pin': pin.trim()}),
          )
          .timeout(const Duration(seconds: 8));

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200 && data['success'] == true && data['guard'] != null) {
        final guard = GuardSession.fromJson(data['guard'] as Map<String, dynamic>);
        await LocalDb.instance.cacheGuardSession(guard, pin.trim());
        // Pre-fetch checkpoints in background for offline readiness
        fetchCheckpoints(guard.activePostId).catchError((_) => <PatrolCheckpoint>[]);
        return (success: true, message: 'Authenticated online.', guard: guard, offlineMode: false);
      }
      return (
        success: false,
        message: (data['message'] ?? 'Invalid Guard ID or PIN.').toString(),
        guard: null,
        offlineMode: false,
      );
    } catch (_) {
      // Offline fallback: check SQLite cache
      final cached = await LocalDb.instance.getCachedGuardLogin(guardId, pin);
      if (cached != null) {
        return (
          success: true,
          message: 'Signed in via Offline SQLite Cache.',
          guard: cached,
          offlineMode: true,
        );
      }
      return (
        success: false,
        message: 'Network unreachable and no cached credentials found for $guardId.',
        guard: null,
        offlineMode: true,
      );
    }
  }

  /// Submit Clock-In / Clock-Out, auto-queueing to SQLite if offline
  Future<({bool success, bool queuedOffline, String message, String status})> submitAttendance({
    required GuardSession guard,
    required String type,
    required double latitude,
    required double longitude,
    required double accuracy,
    required double distance,
    required bool isWithin,
    required bool isMockLocation,
    String? selfieBase64,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final payload = {
      'guardId': guard.id,
      'postId': guard.activePostId,
      'type': type,
      'latitude': latitude,
      'longitude': longitude,
      'accuracy': accuracy,
      'selfieBase64': selfieBase64,
      'isMockLocation': isMockLocation ? 1 : 0,
      'isOfflineSync': 0,
      'clientTimestamp': nowIso,
    };

    final computedStatus = isMockLocation || !isWithin ? 'FLAGGED_OUT_OF_BOUNDS' : 'ON_TIME';

    final baseUrl = await getBaseUrl();
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/attendance'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200 && data['success'] == true) {
        final serverStatus = (data['log']?['status'] ?? computedStatus).toString();
        await LocalDb.instance.saveLocalHistory(AttendanceLogItem(
          id: (data['log']?['id'] ?? 'LOG-${DateTime.now().millisecondsSinceEpoch}').toString(),
          guardId: guard.id,
          postName: guard.postName,
          type: type,
          timestamp: nowIso,
          distance: distance,
          status: serverStatus,
          isOfflinePending: false,
        ));
        return (
          success: true,
          queuedOffline: false,
          message: (data['message'] ?? '$type recorded online.').toString(),
          status: serverStatus,
        );
      }
      return (
        success: false,
        queuedOffline: false,
        message: (data['message'] ?? 'Submission failed.').toString(),
        status: computedStatus,
      );
    } catch (_) {
      // Save to Offline Queue
      payload['isOfflineSync'] = 1;
      await LocalDb.instance.enqueueAction(
        actionType: 'ATTENDANCE',
        endpoint: '/api/attendance',
        method: 'POST',
        payload: payload,
      );
      await LocalDb.instance.saveLocalHistory(AttendanceLogItem(
        id: 'OFFLINE-${DateTime.now().millisecondsSinceEpoch}',
        guardId: guard.id,
        postName: guard.postName,
        type: type,
        timestamp: nowIso,
        distance: distance,
        status: computedStatus,
        isOfflinePending: true,
      ));
      return (
        success: true,
        queuedOffline: true,
        message: 'No internet. $type saved to local SQLite and will sync automatically.',
        status: computedStatus,
      );
    }
  }

  /// Fetch checkpoints from API or SQLite cache
  Future<List<PatrolCheckpoint>> fetchCheckpoints(String postId) async {
    final baseUrl = await getBaseUrl();
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/patrol/checkpoints?postId=${Uri.encodeComponent(postId)}'))
          .timeout(const Duration(seconds: 8));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200 && data['success'] == true) {
        final list = (data['checkpoints'] as List<dynamic>? ?? [])
            .map((e) => PatrolCheckpoint.fromJson(e as Map<String, dynamic>))
            .toList()
          ..sort((a, b) => a.sequence.compareTo(b.sequence));
        await LocalDb.instance.cacheCheckpoints(postId, list);
        return list;
      }
    } catch (_) {}
    return LocalDb.instance.getCachedCheckpoints(postId);
  }

  /// Start a Patrol Run
  Future<({String runId, bool offline})> startPatrolRun(String guardId, String postId) async {
    final baseUrl = await getBaseUrl();
    final payload = {'guardId': guardId, 'postId': postId};
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/patrol/runs'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 8));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200 && data['success'] == true) {
        return (runId: data['runId'].toString(), offline: false);
      }
    } catch (_) {}

    final localRunId = 'RUN-LOCAL-${DateTime.now().millisecondsSinceEpoch}';
    await LocalDb.instance.enqueueAction(
      actionType: 'PATROL_START',
      endpoint: '/api/patrol/runs',
      method: 'POST',
      payload: payload,
    );
    return (runId: localRunId, offline: true);
  }

  /// Verify a single checkpoint (or report incident)
  Future<({bool success, bool queuedOffline, String message})> verifyCheckpoint({
    required String runId,
    required String checkpointId,
    required String guardId,
    required double latitude,
    required double longitude,
    required List<String> tasksCompleted,
    required String notes,
    String? photoBase64,
  }) async {
    final baseUrl = await getBaseUrl();
    final payload = {
      'runId': runId,
      'checkpointId': checkpointId,
      'guardId': guardId,
      'latitude': latitude,
      'longitude': longitude,
      'tasksCompleted': tasksCompleted,
      'notes': notes,
      'photoBase64': photoBase64,
    };

    if (!runId.startsWith('RUN-LOCAL-')) {
      try {
        final res = await http
            .post(
              Uri.parse('$baseUrl/api/patrol/verify'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 10));
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (res.statusCode == 200 && data['success'] == true) {
          return (
            success: true,
            queuedOffline: false,
            message: (data['message'] ?? 'Checkpoint verified.').toString(),
          );
        }
      } catch (_) {}
    }

    await LocalDb.instance.enqueueAction(
      actionType: 'PATROL_VERIFY',
      endpoint: '/api/patrol/verify',
      method: 'POST',
      payload: payload,
    );
    return (
      success: true,
      queuedOffline: true,
      message: 'Saved offline in SQLite. Will sync when online.',
    );
  }

  /// Finish a Patrol Run
  Future<bool> finishPatrolRun(String runId, String notes) async {
    final baseUrl = await getBaseUrl();
    final payload = {'runId': runId, 'notes': notes};
    if (!runId.startsWith('RUN-LOCAL-')) {
      try {
        final res = await http
            .patch(
              Uri.parse('$baseUrl/api/patrol/runs'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) return true;
      } catch (_) {}
    }
    await LocalDb.instance.enqueueAction(
      actionType: 'PATROL_FINISH',
      endpoint: '/api/patrol/runs',
      method: 'PATCH',
      payload: payload,
    );
    return false;
  }

  /// Fetch attendance history (API with local fallback)
  Future<List<AttendanceLogItem>> fetchHistory(String guardId) async {
    final localItems = await LocalDb.instance.getLocalHistory(guardId);
    final baseUrl = await getBaseUrl();
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/attendance?guardId=${Uri.encodeComponent(guardId)}&limit=30'))
          .timeout(const Duration(seconds: 8));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200 && data['success'] == true) {
        final remoteItems = (data['logs'] as List<dynamic>? ?? [])
            .map((e) => AttendanceLogItem.fromJson(e as Map<String, dynamic>))
            .toList();
        final pendingOnly = localItems.where((x) => x.isOfflinePending).toList();
        return [...pendingOnly, ...remoteItems];
      }
    } catch (_) {}
    return localItems;
  }

  /// Sync all pending items in offline_queue
  Future<({int synced, int failed})> syncOfflineQueue() async {
    final pending = await LocalDb.instance.getPendingQueue();
    if (pending.isEmpty) return (synced: 0, failed: 0);

    final baseUrl = await getBaseUrl();
    int synced = 0;
    int failed = 0;
    final Map<String, String> localRunIdMap = {};

    for (final row in pending) {
      final int rowId = row['id'] as int;
      final String actionType = row['action_type'] as String;
      final String endpoint = row['endpoint'] as String;
      final String method = row['method'] as String;
      final Map<String, dynamic> payload = jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;

      try {
        if (actionType == 'PATROL_START') {
          final res = await http
              .post(
                Uri.parse('$baseUrl$endpoint'),
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode(payload),
              )
              .timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            if (data['runId'] != null) {
              localRunIdMap['LATEST'] = data['runId'].toString();
            }
            await LocalDb.instance.markQueueSynced(rowId);
            synced++;
          } else {
            failed++;
          }
          continue;
        }

        if ((actionType == 'PATROL_VERIFY' || actionType == 'PATROL_FINISH') &&
            payload['runId'].toString().startsWith('RUN-LOCAL-') &&
            localRunIdMap.containsKey('LATEST')) {
          payload['runId'] = localRunIdMap['LATEST'];
        }

        final uri = Uri.parse('$baseUrl$endpoint');
        final res = method == 'PATCH'
            ? await http.patch(uri, headers: {'Content-Type': 'application/json'}, body: jsonEncode(payload)).timeout(const Duration(seconds: 10))
            : await http.post(uri, headers: {'Content-Type': 'application/json'}, body: jsonEncode(payload)).timeout(const Duration(seconds: 10));

        if (res.statusCode == 200) {
          await LocalDb.instance.markQueueSynced(rowId);
          synced++;
        } else {
          failed++;
        }
      } catch (_) {
        failed++;
      }
    }

    return (synced: synced, failed: failed);
  }
}
