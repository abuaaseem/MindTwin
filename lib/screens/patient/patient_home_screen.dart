import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../core/theme/app_theme.dart';
import 'daily_checkin_screen.dart';
import 'patient_appointments_screen.dart';
import 'voice_journal_screen.dart';
import 'my_twin_screen.dart';
import 'ethics_control_screen.dart';
import 'patient_ai_chat_screen.dart';
import '../../services/database_service.dart';
import '../../services/auth_service.dart';
import '../../services/backend_api_service.dart';
import '../../models/crisis_alert.dart';
import '../chat/chat_screen.dart';

class PatientHomeScreen extends StatefulWidget {
  const PatientHomeScreen({Key? key}) : super(key: key);

  @override
  State<PatientHomeScreen> createState() => _PatientHomeScreenState();
}

class _PatientHomeScreenState extends State<PatientHomeScreen> {
  late final DatabaseService _dbService;
  late final AuthService _authService;
  late final BackendApiService _backendApiService;
  int _currentIndex = 0;

  final List<Widget> _screens = const [
    DailyCheckInScreen(),
    PatientAppointmentsScreen(),
    VoiceJournalScreen(),
    MyTwinScreen(),
    EthicsControlScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _dbService = DatabaseService();
    _authService = AuthService();
    _backendApiService = BackendApiService();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.cardDark,
        title: const Text('Patient Care Portal'),
        actions: [
          IconButton(
            icon: const Icon(Icons.smart_toy),
            tooltip: 'AI Chatbot',
            onPressed: () {
              final currentUser = _authService.getCurrentUser();
              final patientId =
                  (currentUser?['id'] as String?) ?? 'patient_demo';
              final patientName =
                  (currentUser?['name'] as String?) ?? 'Patient';
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => PatientAIChatScreen(
                    patientId: patientId,
                    patientName: patientName,
                  ),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.chat),
            onPressed: () {
              final therapist = _authService.getFirstUserByRole('therapist');
              final therapistId = (therapist?['id'] as String?) ?? 'therapist_demo';
              final therapistName =
                  (therapist?['name'] as String?) ?? 'Therapist';
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => ChatScreen(
                    otherUserId: therapistId,
                    otherUserName: therapistName,
                    isTherapist: false,
                  ),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: _logout,
          ),
        ],
      ),
      body: _screens[_currentIndex],
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppTheme.cardDark,
          border: Border(
            top: BorderSide(
              color: Colors.white.withValues(alpha: 0.1),
              width: 1,
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
          backgroundColor: Colors.transparent,
          indicatorColor: AppTheme.primaryIndigo.withValues(alpha: 0.3),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.edit_note),
              label: 'Check-In',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_month),
              label: 'Book',
            ),
            NavigationDestination(
              icon: Icon(Icons.mic),
              label: 'Journal',
            ),
            NavigationDestination(
              icon: Icon(Icons.auto_graph),
              label: 'My Twin',
            ),
            NavigationDestination(
              icon: Icon(Icons.security),
              label: 'Privacy',
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showSOSconfirmation,
        backgroundColor: AppTheme.riskRed,
        child: const Icon(Icons.emergency, size: 28),
        tooltip: 'Emergency SOS',
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
    );
  }

  Future<void> _showSOSconfirmation() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.cardDark,
        title: const Text('🚨 Emergency SOS'),
        content: const Text(
          'This will immediately notify your therapist and emergency contacts. '
          'Are you sure you want to send an SOS?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.riskRed,
            ),
            child: const Text('Send SOS'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _triggerSOS();
    }
  }

  Future<void> _triggerSOS() async {
    try {
      final userId = _authService.currentUserId;
      if (userId != null) {
        final currentUser = _authService.getCurrentUser();
        final patientName = (currentUser?['name'] as String?) ?? 'Patient';
        final alert = CrisisAlert(
          id: const Uuid().v4(),
          patientId: userId,
          patientName: patientName,
          timestamp: DateTime.now(),
          severity: 'critical',
          reason: 'Patient initiated SOS',
          status: 'pending',
        );
        await _dbService.insertCrisisAlert(alert);

        await _backendApiService.sendSosAlert(alert.toJson());

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('🚨 SOS sent. Help is on the way.'),
              backgroundColor: AppTheme.riskRed,
              duration: Duration(seconds: 3),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error sending SOS: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Logout?'),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.riskRed,
            ),
            child: const Text('Logout'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _authService.logout();
      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil(
          '/auth',
          (route) => false,
        );
      }
    }
  }
}
