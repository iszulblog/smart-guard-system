import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../models/guard_models.dart';
import '../services/api_service.dart';
import '../utils/geo_and_watermark.dart';

class PatrolScreen extends StatefulWidget {
  final GuardSession guard;
  const PatrolScreen({super.key, required this.guard});

  @override
  State<PatrolScreen> createState() => _PatrolScreenState();
}

class _PatrolScreenState extends State<PatrolScreen> {
  List<PatrolCheckpoint> _checkpoints = [];
  int _activeIndex = 0;
  String? _runId;
  bool _loading = true;
  bool _submitting = false;

  StreamSubscription<Position>? _posSub;
  double? _lat;
  double? _lng;
  double _distanceToActive = 999.0;

  final Set<String> _checkedTasks = {};
  String? _photoBase64;
  final Set<int> _completedIndices = {};

  @override
  void initState() {
    super.initState();
    _initPatrol();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    super.dispose();
  }

  Future<void> _initPatrol() async {
    final cps = await ApiService.instance.fetchCheckpoints(widget.guard.activePostId);
    final runRes = await ApiService.instance.startPatrolRun(widget.guard.id, widget.guard.activePostId);

    try {
      final pos = await getCurrentGpsPosition();
      _onPosition(pos, cps);
      _posSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 2),
      ).listen((p) => _onPosition(p, _checkpoints));
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _checkpoints = cps;
      _runId = runRes.runId;
      _loading = false;
    });
  }

  void _onPosition(Position pos, List<PatrolCheckpoint> cps) {
    if (!mounted) return;
    double dist = 0;
    if (cps.isNotEmpty && _activeIndex < cps.length) {
      final cp = cps[_activeIndex];
      dist = calculateHaversineDistance(pos.latitude, pos.longitude, cp.latitude, cp.longitude);
    }
    setState(() {
      _lat = pos.latitude;
      _lng = pos.longitude;
      _distanceToActive = dist;
    });
  }

  Future<void> _takeProofPhoto(String cpName) async {
    final lat = _lat ?? widget.guard.postLat;
    final lng = _lng ?? widget.guard.postLng;
    final uri = await captureWatermarkedPhoto(
      guardId: widget.guard.id,
      label: cpName,
      lat: lat,
      lng: lng,
      frontCamera: false,
    );
    if (uri != null && mounted) {
      setState(() => _photoBase64 = uri);
    }
  }

  Future<void> _confirmCheckpoint() async {
    if (_checkpoints.isEmpty || _runId == null) return;
    final cp = _checkpoints[_activeIndex];

    setState(() => _submitting = true);
    final res = await ApiService.instance.verifyCheckpoint(
      runId: _runId!,
      checkpointId: cp.id,
      guardId: widget.guard.id,
      latitude: _lat ?? cp.latitude,
      longitude: _lng ?? cp.longitude,
      tasksCompleted: _checkedTasks.toList(),
      notes: 'Verified via Native Standalone App',
      photoBase64: _photoBase64,
    );

    if (!mounted) return;
    setState(() {
      _submitting = false;
      _completedIndices.add(_activeIndex);
      _checkedTasks.clear();
      _photoBase64 = null;
      if (_activeIndex + 1 < _checkpoints.length) {
        _activeIndex++;
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res.message), backgroundColor: const Color(0xFF059669)),
    );

    if (_completedIndices.length == _checkpoints.length) {
      await ApiService.instance.finishPatrolRun(_runId!, 'All waypoints completed.');
      if (!mounted) return;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Patrol Tour Completed!', style: TextStyle(fontWeight: FontWeight.bold)),
          content: Text('All ${_checkpoints.length} checkpoints verified successfully.'),
          actions: [
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.pop(context);
              },
              child: const Text('Return to Post Hub'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _openIncidentModal() async {
    if (_checkpoints.isEmpty || _runId == null) return;
    final cp = _checkpoints[_activeIndex];
    String severity = 'Major Damage';
    final noteCtrl = TextEditingController();
    String? incPhoto;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Report Incident / Hazard',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFFBE123C)),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: severity,
                decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Severity', isDense: true),
                items: ['Minor Hazard', 'Major Damage', 'Critical Emergency']
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) => setModalState(() => severity = v ?? severity),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Incident Description',
                  hintText: 'e.g. Broken padlock, water leak, open gate...',
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final pic = await captureWatermarkedPhoto(
                    guardId: widget.guard.id,
                    label: 'INCIDENT: ${cp.name}',
                    lat: _lat ?? cp.latitude,
                    lng: _lng ?? cp.longitude,
                  );
                  if (pic != null) setModalState(() => incPhoto = pic);
                },
                icon: Icon(incPhoto == null ? Icons.camera_alt_outlined : Icons.check_circle, color: const Color(0xFFBE123C)),
                label: Text(incPhoto == null ? 'Attach Incident Photo' : 'Incident Photo Attached'),
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFBE123C), foregroundColor: Colors.white),
                onPressed: () async {
                  await ApiService.instance.verifyCheckpoint(
                    runId: _runId!,
                    checkpointId: cp.id,
                    guardId: widget.guard.id,
                    latitude: _lat ?? cp.latitude,
                    longitude: _lng ?? cp.longitude,
                    tasksCompleted: const [],
                    notes: 'INCIDENT [$severity]: ${noteCtrl.text.trim()}',
                    photoBase64: incPhoto,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Incident alert dispatched!'), backgroundColor: Color(0xFFBE123C)),
                    );
                  }
                },
                child: const Text('Submit Incident Alert', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFFF8FAFC),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_checkpoints.isEmpty) {
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(title: const Text('Patrol Tour')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No patrol checkpoints configured for this post yet. Please ask Admin to add waypoints in /admin/posts.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
        ),
      );
    }

    final cp = _checkpoints[_activeIndex];
    final isInRange = _distanceToActive <= cp.radius;
    final allTasksChecked = cp.requiredTasks.isEmpty || _checkedTasks.length >= cp.requiredTasks.length;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0.5,
        title: Text(
          'Patrol (${_completedIndices.length}/${_checkpoints.length})',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Waypoint Stepper Pills
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _checkpoints.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final done = _completedIndices.contains(i);
                final active = i == _activeIndex;
                return ChoiceChip(
                  selected: active,
                  label: Text('${i + 1}. ${_checkpoints[i].name}', style: const TextStyle(fontSize: 11)),
                  avatar: done ? const Icon(Icons.check_circle, size: 16, color: Color(0xFF059669)) : null,
                  onSelected: (_) {
                    setState(() {
                      _activeIndex = i;
                      _checkedTasks.clear();
                      _photoBase64 = null;
                    });
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 14),

          // Active Waypoint Radar Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: isInRange ? const Color(0xFFA7F3D0) : const Color(0xFFE2E8F0), width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Checkpoint #${cp.sequence}: ${cp.name}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: isInRange ? const Color(0xFFECFDF5) : const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        isInRange ? 'IN RANGE (${_distanceToActive.round()}m)' : '${_distanceToActive.round()}m away',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: isInRange ? const Color(0xFF059669) : const Color(0xFFB45309),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Target Radius: ${cp.radius.round()}m | GPS: ${cp.latitude.toStringAsFixed(5)}, ${cp.longitude.toStringAsFixed(5)}',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Task Checklist
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'SOP INSPECTION CHECKLIST',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF475569)),
                ),
                const SizedBox(height: 8),
                if (cp.requiredTasks.isEmpty)
                  const Text('No specific tasks configured. Proceed with photo proof.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B)))
                else
                  ...cp.requiredTasks.map((task) {
                    final checked = _checkedTasks.contains(task);
                    return CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: checked,
                      activeColor: const Color(0xFF059669),
                      title: Text(task, style: const TextStyle(fontSize: 13, color: Color(0xFF1E293B))),
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            _checkedTasks.add(task);
                          } else {
                            _checkedTasks.remove(task);
                          }
                        });
                      },
                    );
                  }),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Photo Proof Button
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              onPressed: () => _takeProofPhoto(cp.name),
              style: OutlinedButton.styleFrom(
                backgroundColor: _photoBase64 != null ? const Color(0xFFECFDF5) : Colors.white,
                side: BorderSide(color: _photoBase64 != null ? const Color(0xFF059669) : const Color(0xFFCBD5E1)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: Icon(
                _photoBase64 != null ? Icons.check_circle_rounded : Icons.camera_alt_outlined,
                color: _photoBase64 != null ? const Color(0xFF059669) : const Color(0xFF0284C7),
              ),
              label: Text(
                _photoBase64 != null ? 'Watermarked Photo Proof Ready' : 'Take Photo Proof (Watermarked)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: _photoBase64 != null ? const Color(0xFF059669) : const Color(0xFF0F172A),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Confirm & Verify Button
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              onPressed: (_submitting || !allTasksChecked) ? null : _confirmCheckpoint,
              style: ElevatedButton.styleFrom(
                backgroundColor: isInRange ? const Color(0xFF059669) : const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              icon: _submitting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.verified_rounded),
              label: Text(
                _submitting ? 'Verifying...' : 'Confirm & Verify Checkpoint',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Incident Button
          TextButton.icon(
            onPressed: _openIncidentModal,
            icon: const Icon(Icons.warning_amber_rounded, color: Color(0xFFBE123C)),
            label: const Text(
              'Report Incident / Hazard at This Waypoint',
              style: TextStyle(color: Color(0xFFBE123C), fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
