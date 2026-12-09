import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../models/guard_models.dart';
import '../services/api_service.dart';
import '../services/local_db.dart';
import '../utils/geo_and_watermark.dart';
import 'history_screen.dart';
import 'login_screen.dart';
import 'patrol_screen.dart';

class CheckinScreen extends StatefulWidget {
  final GuardSession guard;
  final bool startedOffline;

  const CheckinScreen({
    super.key,
    required this.guard,
    this.startedOffline = false,
  });

  @override
  State<CheckinScreen> createState() => _CheckinScreenState();
}

class _CheckinScreenState extends State<CheckinScreen> {
  StreamSubscription<Position>? _posSub;
  double? _lat;
  double? _lng;
  double _accuracy = 10.0;
  double _distance = 0.0;
  bool _isWithin = false;
  bool _isMocked = false;
  String? _gpsError;
  bool _isSubmitting = false;
  bool _isClockedIn = false;
  int _pendingSyncCount = 0;
  bool _isSyncing = false;
  String? _feedbackText;
  bool _feedbackIsWarning = false;

  @override
  void initState() {
    super.initState();
    _initGps();
    _refreshPendingCount();
    _autoSyncIfOnline();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    super.dispose();
  }

  Future<void> _refreshPendingCount() async {
    final cnt = await LocalDb.instance.getPendingCount();
    if (mounted) setState(() => _pendingSyncCount = cnt);
  }

  Future<void> _autoSyncIfOnline() async {
    final cnt = await LocalDb.instance.getPendingCount();
    if (cnt > 0) {
      await _syncNow(silent: true);
    }
  }

  Future<void> _syncNow({bool silent = false}) async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);
    final res = await ApiService.instance.syncOfflineQueue();
    await _refreshPendingCount();
    if (!mounted) return;
    setState(() {
      _isSyncing = false;
      if (!silent || res.synced > 0) {
        _feedbackText = res.synced > 0
            ? 'Synced ${res.synced} offline record(s) to SGVS Cloud.'
            : 'Sync failed. Still offline or server unreachable.';
        _feedbackIsWarning = res.synced == 0;
      }
    });
  }

  Future<void> _initGps() async {
    try {
      final pos = await getCurrentGpsPosition();
      _updatePosition(pos);

      _posSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 3,
        ),
      ).listen(_updatePosition, onError: (err) {
        if (mounted) setState(() => _gpsError = err.toString());
      });
    } catch (e) {
      if (mounted) setState(() => _gpsError = e.toString().replaceAll('Exception: ', ''));
    }
  }

  void _updatePosition(Position pos) {
    final dist = calculateHaversineDistance(
      pos.latitude,
      pos.longitude,
      widget.guard.postLat,
      widget.guard.postLng,
    );
    if (!mounted) return;
    setState(() {
      _lat = pos.latitude;
      _lng = pos.longitude;
      _accuracy = pos.accuracy;
      _distance = dist;
      _isWithin = dist <= widget.guard.postRadius;
      _isMocked = pos.isMocked;
      _gpsError = null;
    });
  }

  Future<void> _handleAttendance(String type) async {
    if (_lat == null || _lng == null) {
      setState(() {
        _feedbackText = 'Waiting for GPS lock. Please ensure GPS is turned on.';
        _feedbackIsWarning = true;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _feedbackText = null;
    });

    try {
      final photoUri = await captureWatermarkedPhoto(
        guardId: widget.guard.id,
        label: '${widget.guard.postName} ($type)',
        lat: _lat!,
        lng: _lng!,
        frontCamera: true,
      );

      if (photoUri == null) {
        if (mounted) {
          setState(() {
            _isSubmitting = false;
            _feedbackText = 'Selfie capture cancelled. Attendance not submitted.';
            _feedbackIsWarning = true;
          });
        }
        return;
      }

      final res = await ApiService.instance.submitAttendance(
        guard: widget.guard,
        type: type,
        latitude: _lat!,
        longitude: _lng!,
        accuracy: _accuracy,
        distance: _distance,
        isWithin: _isWithin,
        isMockLocation: _isMocked,
        selfieBase64: photoUri,
      );

      await _refreshPendingCount();
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _isClockedIn = type == 'CLOCK_IN';
        _feedbackText = res.message;
        _feedbackIsWarning = res.queuedOffline || res.status.contains('FLAGGED');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _feedbackText = 'Error: $e';
        _feedbackIsWarning = true;
      });
    }
  }

  Future<void> _logout() async {
    await ApiService.instance.saveRememberedSession(null);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final guard = widget.guard;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFE0F2FE),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFBAE6FD)),
              ),
              alignment: Alignment.center,
              child: Text(
                guard.id.length >= 3 ? guard.id.substring(guard.id.length - 3) : guard.id,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF0369A1)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    guard.name,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Post: ${guard.postName}',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => HistoryScreen(guard: guard)),
              );
            },
            icon: const Icon(Icons.history_rounded, color: Color(0xFF475569)),
            tooltip: 'Attendance History',
          ),
          IconButton(
            onPressed: _logout,
            icon: const Icon(Icons.logout_rounded, color: Color(0xFF94A3B8)),
            tooltip: 'Sign Out',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await _initGps();
          await _syncNow(silent: false);
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Offline Pending Sync Banner
            if (_pendingSyncCount > 0)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFCD34D)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off_rounded, color: Color(0xFFB45309), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '$_pendingSyncCount offline record(s) queued in SQLite.',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
                      ),
                    ),
                    TextButton(
                      onPressed: _isSyncing ? null : () => _syncNow(silent: false),
                      child: Text(_isSyncing ? 'Syncing...' : 'Sync Now'),
                    ),
                  ],
                ),
              ),

            // Feedback Banner
            if (_feedbackText != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _feedbackIsWarning ? const Color(0xFFFFFBEB) : const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _feedbackIsWarning ? const Color(0xFFFDE68A) : const Color(0xFFA7F3D0),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _feedbackIsWarning ? Icons.info_outline_rounded : Icons.check_circle_outline_rounded,
                      color: _feedbackIsWarning ? const Color(0xFFB45309) : const Color(0xFF059669),
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _feedbackText!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _feedbackIsWarning ? const Color(0xFF92400E) : const Color(0xFF065F46),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Mock GPS Warning
            if (_isMocked)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFECDD3)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.gpp_bad_rounded, color: Color(0xFFBE123C)),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Mock GPS / Location Spoofing Detected! Submissions will be flagged for supervisor audit.',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF9F1239)),
                      ),
                    ),
                  ],
                ),
              ),

            // Shift & GPS Geofence Radar Card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'SHIFT SCHEDULE',
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF94A3B8)),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${guard.shiftStart} - ${guard.shiftEnd}',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _lat == null
                              ? const Color(0xFFF1F5F9)
                              : _isWithin
                                  ? const Color(0xFFECFDF5)
                                  : const Color(0xFFFFF1F2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _lat == null
                                ? const Color(0xFFCBD5E1)
                                : _isWithin
                                    ? const Color(0xFFA7F3D0)
                                    : const Color(0xFFFECDD3),
                          ),
                        ),
                        child: Text(
                          _lat == null
                              ? 'LOCATING GPS...'
                              : _isWithin
                                  ? 'IN PERIMETER (${_distance.round()}m)'
                                  : 'OUT OF RANGE (${_distance.round()}m)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: _lat == null
                                ? const Color(0xFF64748B)
                                : _isWithin
                                    ? const Color(0xFF059669)
                                    : const Color(0xFFBE123C),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24, color: Color(0xFFF1F5F9)),
                  if (_gpsError != null)
                    Text(
                      _gpsError!,
                      style: const TextStyle(fontSize: 12, color: Color(0xFFBE123C), fontWeight: FontWeight.w600),
                    )
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _lat == null
                              ? 'Acquiring satellite fix...'
                              : 'GPS: ${_lat!.toStringAsFixed(5)}, ${_lng!.toStringAsFixed(5)}',
                          style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: Color(0xFF475569)),
                        ),
                        Text(
                          'Fence: ${guard.postRadius.round()}m',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Clock-In & Clock-Out Buttons
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 60,
                    child: ElevatedButton.icon(
                      onPressed: _isSubmitting ? null : () => _handleAttendance('CLOCK_IN'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isClockedIn ? const Color(0xFF94A3B8) : const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.camera_alt_outlined, size: 20),
                      label: const Text('CLOCK IN', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 60,
                    child: ElevatedButton.icon(
                      onPressed: _isSubmitting ? null : () => _handleAttendance('CLOCK_OUT'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 20),
                      label: const Text('CLOCK OUT', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Start Patrol Tour Card
            InkWell(
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => PatrolScreen(guard: guard)),
                );
                _refreshPendingCount();
              },
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0284C7), Color(0xFF2563EB)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(color: Color(0x330284C7), blurRadius: 14, offset: Offset(0, 6)),
                  ],
                ),
                child: const Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: Color(0x33FFFFFF),
                      child: Icon(Icons.explore_rounded, color: Colors.white, size: 28),
                    ),
                    SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'START PATROL TOUR',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Live GPS Waypoint Radar, SOP Checklist & Photo Proof',
                            style: TextStyle(color: Color(0xFFE0F2FE), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 18),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
