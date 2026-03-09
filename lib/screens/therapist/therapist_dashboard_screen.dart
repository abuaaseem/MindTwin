import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import 'dashboard_tab.dart';
import 'patients_tab.dart';
import 'simulator_tab.dart';
import 'federated_tab.dart';
import 'patient_management_screen.dart';
import 'message_inbox_screen.dart';
import 'delivery_timeline_screen.dart';
import 'treatment_response_dashboard.dart';
import 'clinical_alerts_dashboard.dart';
import 'engagement_monitoring_dashboard.dart';
import 'appointments_screen.dart';
import 'real_time_alerts_center_screen.dart';
import 'treatment_report_screen.dart';
import 'engagement_reminder_stats_screen.dart';

class TherapistDashboardScreen extends StatefulWidget {
  const TherapistDashboardScreen({Key? key}) : super(key: key);

  @override
  State<TherapistDashboardScreen> createState() => _TherapistDashboardScreenState();
}

class _TherapistDashboardScreenState extends State<TherapistDashboardScreen> {
  int _selectedIndex = 0;

  final List<Widget> _tabs = const [
    DashboardTab(),
    PatientsTab(),
    AppointmentsScreen(),
    SimulatorTab(),
    FederatedTab(),
  ];

  final List<NavigationRailDestination> _destinations = const [
    NavigationRailDestination(
      icon: Icon(Icons.dashboard),
      label: Text('Dashboard'),
    ),
    NavigationRailDestination(
      icon: Icon(Icons.people),
      label: Text('Patients'),
    ),
    NavigationRailDestination(
      icon: Icon(Icons.calendar_today),
      label: Text('Appointments'),
    ),
    NavigationRailDestination(
      icon: Icon(Icons.science),
      label: Text('Simulator'),
    ),
    NavigationRailDestination(
      icon: Icon(Icons.hub),
      label: Text('Network'),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.cardDark,
        title: const Text('Therapist Dashboard'),
        actions: [
          IconButton(
            icon: const Icon(Icons.trending_up),
            tooltip: 'Treatment Response Dashboard',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const TreatmentResponseDashboard(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.warning_rounded),
            tooltip: 'Clinical Alerts',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const ClinicalAlertsDashboard(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.people_outline),
            tooltip: 'Engagement Monitoring',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const EngagementMonitoringDashboard(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.timeline),
            tooltip: 'Delivery Timeline',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const DeliveryTimelineScreen(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.mail),
            tooltip: 'Message Inbox',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const MessageInboxScreen(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.person_add),
            tooltip: 'Manage Patients',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const PatientManagementScreen(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.notifications_active_rounded),
            tooltip: 'Real-Time Alerts',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const RealTimeAlertsCenterScreen(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.description_rounded),
            tooltip: 'Clinical Reports',
            onPressed: () => _showPatientsForReports(),
          ),
          IconButton(
            icon: const Icon(Icons.analytics_rounded),
            tooltip: 'Reminder Analytics',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const EngagementReminderStatsScreen(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: _logout,
          ),
        ],
      ),
      body: Row(
        children: [
          // Navigation Rail for Web/Desktop
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (index) {
              setState(() {
                _selectedIndex = index;
              });
            },
            backgroundColor: AppTheme.cardDark,
            indicatorColor: AppTheme.primaryIndigo.withOpacity(0.3),
            leading: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  Icon(
                    Icons.psychology,
                    size: 40,
                    color: AppTheme.primaryIndigo,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'MindTwin',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryIndigo,
                    ),
                  ),
                ],
              ),
            ),
            labelType: NavigationRailLabelType.all,
            destinations: _destinations,
          ),
          const VerticalDivider(thickness: 1, width: 1),
          // Main Content
          Expanded(
            child: _tabs[_selectedIndex],
          ),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    final authService = AuthService();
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
      await authService.logout();
      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil(
          '/auth',
          (route) => false,
        );
      }
    }
  }

  Future<void> _showPatientsForReports() async {
    final db = DatabaseService();
    final patients = await db.getAllPatients();
    if (!mounted) return;

    if (patients.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No patients found.')),
      );
      return;
    }

    final selected = await showDialog<dynamic>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.cardDark,
        title: const Text('Generate Report For'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: patients
                .map(
                  (patient) => ListTile(
                    title: Text(patient.name),
                    subtitle: Text('ID: ${patient.id}'),
                    onTap: () => Navigator.pop(context, patient),
                  ),
                )
                .toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (selected != null && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => TreatmentReportScreen(
            patientId: selected.id,
            patientName: selected.name,
          ),
        ),
      );
    }
  }
}
