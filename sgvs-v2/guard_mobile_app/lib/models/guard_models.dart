import 'dart:convert';

class GuardSession {
  final String id;
  final String name;
  final String? phone;
  final String activePostId;
  final String postName;
  final double postLat;
  final double postLng;
  final double postRadius;
  final String shiftStart;
  final String shiftEnd;

  GuardSession({
    required this.id,
    required this.name,
    this.phone,
    required this.activePostId,
    required this.postName,
    required this.postLat,
    required this.postLng,
    required this.postRadius,
    required this.shiftStart,
    required this.shiftEnd,
  });

  factory GuardSession.fromJson(Map<String, dynamic> json) {
    return GuardSession(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      phone: json['phone']?.toString(),
      activePostId: (json['activePostId'] ?? '').toString(),
      postName: (json['postName'] ?? 'Assigned Post').toString(),
      postLat: double.tryParse((json['postLat'] ?? 0).toString()) ?? 0.0,
      postLng: double.tryParse((json['postLng'] ?? 0).toString()) ?? 0.0,
      postRadius: double.tryParse((json['postRadius'] ?? 35).toString()) ?? 35.0,
      shiftStart: (json['shiftStart'] ?? '08:00').toString(),
      shiftEnd: (json['shiftEnd'] ?? '20:00').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'activePostId': activePostId,
        'postName': postName,
        'postLat': postLat,
        'postLng': postLng,
        'postRadius': postRadius,
        'shiftStart': shiftStart,
        'shiftEnd': shiftEnd,
      };
}

class PatrolCheckpoint {
  final String id;
  final String postId;
  final String name;
  final double latitude;
  final double longitude;
  final double radius;
  final int sequence;
  final List<String> requiredTasks;

  PatrolCheckpoint({
    required this.id,
    required this.postId,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.radius,
    required this.sequence,
    required this.requiredTasks,
  });

  factory PatrolCheckpoint.fromJson(Map<String, dynamic> json) {
    List<String> tasks = [];
    final rawTasks = json['requiredTasks'];
    if (rawTasks is List) {
      tasks = rawTasks.map((e) => e.toString()).toList();
    } else if (rawTasks is String && rawTasks.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawTasks);
        if (decoded is List) {
          tasks = decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    }

    return PatrolCheckpoint(
      id: (json['id'] ?? '').toString(),
      postId: (json['postId'] ?? '').toString(),
      name: (json['name'] ?? 'Checkpoint').toString(),
      latitude: double.tryParse((json['latitude'] ?? 0).toString()) ?? 0.0,
      longitude: double.tryParse((json['longitude'] ?? 0).toString()) ?? 0.0,
      radius: double.tryParse((json['radius'] ?? 25).toString()) ?? 25.0,
      sequence: int.tryParse((json['sequence'] ?? 1).toString()) ?? 1,
      requiredTasks: tasks,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'postId': postId,
        'name': name,
        'latitude': latitude,
        'longitude': longitude,
        'radius': radius,
        'sequence': sequence,
        'requiredTasks': requiredTasks,
      };
}

class AttendanceLogItem {
  final String id;
  final String guardId;
  final String postName;
  final String type;
  final String timestamp;
  final double distance;
  final String status;
  final bool isOfflinePending;

  AttendanceLogItem({
    required this.id,
    required this.guardId,
    required this.postName,
    required this.type,
    required this.timestamp,
    required this.distance,
    required this.status,
    this.isOfflinePending = false,
  });

  factory AttendanceLogItem.fromJson(Map<String, dynamic> json) {
    return AttendanceLogItem(
      id: (json['id'] ?? '').toString(),
      guardId: (json['guardId'] ?? json['guard_id'] ?? '').toString(),
      postName: (json['postName'] ?? json['post_name'] ?? 'Post').toString(),
      type: (json['type'] ?? 'CLOCK_IN').toString(),
      timestamp: (json['timestamp'] ?? '').toString(),
      distance: double.tryParse((json['distance'] ?? 0).toString()) ?? 0.0,
      status: (json['status'] ?? 'ON_TIME').toString(),
      isOfflinePending: json['isOfflinePending'] == true,
    );
  }
}
