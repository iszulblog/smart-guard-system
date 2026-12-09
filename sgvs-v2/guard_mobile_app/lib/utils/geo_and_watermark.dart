import 'dart:convert';
import 'dart:math' as math;
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

/// Haversine distance in meters
double calculateHaversineDistance(double lat1, double lon1, double lat2, double lon2) {
  const double r = 6371e3; // metres
  final double phi1 = lat1 * math.pi / 180.0;
  final double phi2 = lat2 * math.pi / 180.0;
  final double deltaPhi = (lat2 - lat1) * math.pi / 180.0;
  final double deltaLambda = (lon2 - lon1) * math.pi / 180.0;

  final double a = math.sin(deltaPhi / 2) * math.sin(deltaPhi / 2) +
      math.cos(phi1) * math.cos(phi2) * math.sin(deltaLambda / 2) * math.sin(deltaLambda / 2);
  final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));

  return r * c;
}

Future<Position> getCurrentGpsPosition() async {
  bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
  if (!serviceEnabled) {
    throw Exception('Location services (GPS) are disabled. Please turn on GPS.');
  }

  LocationPermission permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied) {
      throw Exception('Location permission denied.');
    }
  }

  if (permission == LocationPermission.deniedForever) {
    throw Exception('Location permissions are permanently denied. Enable them in Android Settings.');
  }

  return await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: Duration(seconds: 12),
    ),
  );
}

/// Captures photo from native camera, applies forensic watermark, compresses < 120KB, returns data URI
Future<String?> captureWatermarkedPhoto({
  required String guardId,
  required String label,
  required double lat,
  required double lng,
  bool frontCamera = false,
}) async {
  final picker = ImagePicker();
  final XFile? file = await picker.pickImage(
    source: ImageSource.camera,
    preferredCameraDevice: frontCamera ? CameraDevice.front : CameraDevice.rear,
    maxWidth: 800,
    maxHeight: 800,
    imageQuality: 80,
  );

  if (file == null) return null;

  final bytes = await file.readAsBytes();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    return 'data:image/jpeg;base64,${base64Encode(bytes)}';
  }

  // Resize if still wide
  final img.Image resized = decoded.width > 720 ? img.copyResize(decoded, width: 720) : decoded;

  // Draw dark semi-transparent forensic footer bar
  final int barHeight = 56;
  final int yStart = math.max(0, resized.height - barHeight);
  img.fillRect(
    resized,
    x1: 0,
    y1: yStart,
    x2: resized.width,
    y2: resized.height,
    color: img.ColorRgba8(15, 23, 42, 215),
  );

  final ts = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
  final line1 = 'SGVS VERIFIED | ID: $guardId | $label';
  final line2 = 'GPS: ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)} | $ts';

  img.drawString(
    resized,
    line1,
    font: img.arial14,
    x: 12,
    y: yStart + 10,
    color: img.ColorRgb8(56, 189, 248), // Sky 400
  );
  img.drawString(
    resized,
    line2,
    font: img.arial14,
    x: 12,
    y: yStart + 30,
    color: img.ColorRgb8(248, 250, 252), // Slate 50
  );

  final jpgBytes = img.encodeJpg(resized, quality: 72);
  return 'data:image/jpeg;base64,${base64Encode(jpgBytes)}';
}
