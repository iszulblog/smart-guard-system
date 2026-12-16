import 'package:flutter/material.dart';
import 'models/guard_models.dart';
import 'screens/checkin_screen.dart';
import 'screens/login_screen.dart';
import 'services/api_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SGVSStandaloneApp());
}

class SGVSStandaloneApp extends StatelessWidget {
  const SGVSStandaloneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SGVS Pengawal',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF8FAFC),
        primaryColor: const Color(0xFF0284C7),
        colorScheme: const ColorScheme.light(
          primary: Color(0xFF0284C7),
          secondary: Color(0xFF059669),
          surface: Colors.white,
        ),
        useMaterial3: true,
      ),
      home: const _SessionGate(),
    );
  }
}

class _SessionGate extends StatefulWidget {
  const _SessionGate();

  @override
  State<_SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<_SessionGate> {
  late final Future<GuardSession?> _sessionFuture;

  @override
  void initState() {
    super.initState();
    _sessionFuture = ApiService.instance.getRememberedSession();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<GuardSession?>(
      future: _sessionFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            backgroundColor: Color(0xFFF8FAFC),
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final guard = snapshot.data;
        if (guard != null) {
          return CheckinScreen(guard: guard);
        }
        return const LoginScreen();
      },
    );
  }
}
