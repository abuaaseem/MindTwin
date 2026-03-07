import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'core/theme/app_theme.dart';
import 'screens/auth/role_selection_screen.dart';
import 'screens/auth/patient_auth_screen.dart';
import 'screens/auth/therapist_auth_screen.dart';
import 'screens/patient/patient_home_screen.dart';
import 'screens/therapist/therapist_dashboard_screen.dart';
import 'services/auth_service.dart';
import 'services/database_service.dart';
import 'services/notification_service.dart';
import 'services/fcm_service.dart';
import 'services/token_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize services
  final authService = AuthService();
  await authService.init();
  
  // Initialize database only for non-web platforms
  if (!kIsWeb) {
    try {
      final dbService = DatabaseService();
      await dbService.database;
    } catch (e) {
      print('Database initialization skipped: $e');
    }
  }

  // Initialize notification service (skip on web if not supported)
  try {
    await NotificationService.initialize();
  } catch (e) {
    print('Notification service not available: $e');
  }
  
  // Initialize token service for JWT auth
  final tokenService = TokenService();
  await tokenService.init();
  
  // Initialize FCM for push notifications (non-blocking, gracefully fails if not configured)
  if (!kIsWeb) {
    FCMService().initialize().catchError((e) {
      print('FCM not available: $e');
    });
  }
  
  runApp(const MindTwinApp());
}

class MindTwinApp extends StatelessWidget {
  const MindTwinApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MindTwin - AI Digital Twin Mental Health',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkMedicalTheme,
      routes: {
        '/': (context) => const AppEntryScreen(),
        '/auth': (context) => const RoleSelectionScreen(),
        '/patient-auth': (context) => const PatientAuthScreen(),
        '/therapist-auth': (context) => const TherapistAuthScreen(),
        '/patient': (context) => const PatientHomeScreen(),
        '/therapist': (context) => const TherapistDashboardScreen(),
      },
      home: const AppEntryScreen(),
    );
  }
}

class AppEntryScreen extends StatelessWidget {
  const AppEntryScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final authService = AuthService();
    if (!authService.isAuthenticated) {
      return const RoleSelectionScreen();
    }

    if (authService.currentRole == 'patient') {
      return const PatientHomeScreen();
    }

    return const TherapistDashboardScreen();
  }
}

