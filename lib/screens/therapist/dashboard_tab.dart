import 'package:flutter/material.dart';
import 'dart:async';
import '../../core/theme/app_theme.dart';
import '../../services/advanced_clinical_ai_service.dart';
import '../../services/backend_api_service.dart';
import '../../services/database_service.dart';
import '../../services/ml_analysis_service.dart';
import '../../services/notification_service.dart';
import '../../models/crisis_alert.dart';
import '../chat/chat_screen.dart';

class DashboardTab extends StatefulWidget {
  const DashboardTab({Key? key}) : super(key: key);

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> {
  late final DatabaseService _dbService;
  late final MLAnalysisService _mlService;
  late final AdvancedClinicalAIService _advancedService;
  late final BackendApiService _backendApiService;
  late Timer _updateTimer;
  
  int _totalPatients = 0;
  int _highRiskCount = 0;
  int _monitorCount = 0;
  int _emergencyCount = 0;
  double _interventionSuccessRate = 0;
  Map<String, double> _wearableRiskSignals = const {};
  List<Map<String, dynamic>> _remoteEntries = const [];
  bool _remoteSyncEnabled = false;
  List<CrisisAlert> _recentAlerts = [];
  Map<String, dynamic> _patientAnalysis = {};
  final Set<String> _seenPendingAlertIds = <String>{};

  @override
  void initState() {
    super.initState();
    _dbService = DatabaseService();
    _mlService = MLAnalysisService();
    _advancedService = AdvancedClinicalAIService();
    _backendApiService = BackendApiService();
    _loadMetrics();
    _startRealtimeUpdates();
  }

  Future<void> _loadMetrics() async {
    try {
      final patients = await _dbService.getPatientCount();
      final highRisk = await _dbService.getHighRiskPatients();
      final sosAlerts = await _dbService.getAllCrisisAlerts();
      final interventionSuccessRate = await _advancedService.computeInterventionSuccessRate();
      final wearableRiskSignals = await _advancedService.summarizeWearableRiskSignals();
      final remote = await _backendApiService.fetchSharedTherapistDashboard(limit: 100);

      final pendingAlerts = sosAlerts.where((e) => e.status == 'pending').toList();
      final emergencyAlerts = pendingAlerts.where((a) => a.severity.toLowerCase() == 'critical').length;
      final monitorAlerts = pendingAlerts.where((a) => a.severity.toLowerCase() != 'critical').length;
      for (final alert in pendingAlerts) {
        if (!_seenPendingAlertIds.contains(alert.id)) {
          _seenPendingAlertIds.add(alert.id);
          await NotificationService.showSosAlert(
            patientName: alert.patientName,
            reason: alert.reason,
          );
        }
      }

      // Load ML analysis for high-risk patients
      final analysisMap = <String, dynamic>{};
      for (final patient in highRisk) {
        try {
          final analysis = await _mlService.analyzePatientHealth(patient.id);
          analysisMap[patient.id] = analysis;
        } catch (e) {
          debugPrint('Error analyzing patient ${patient.id}: $e');
        }
      }
      
      if (mounted) {
        final remoteSummary = (remote['summary'] is Map<String, dynamic>)
            ? remote['summary'] as Map<String, dynamic>
            : <String, dynamic>{};
        final remoteEntries = (remote['entries'] is List)
            ? (remote['entries'] as List)
                .whereType<Map>()
                .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
                .cast<Map<String, dynamic>>()
                .toList()
            : <Map<String, dynamic>>[];

        final remoteHigh = (remoteSummary['highRiskCount'] as num?)?.toInt() ?? 0;
        final remoteEmergency = (remoteSummary['emergencyCount'] as num?)?.toInt() ?? 0;
        final remoteMonitor = (remoteSummary['monitorCount'] as num?)?.toInt() ?? 0;
        final remotePatients = (remoteSummary['totalPatients'] as num?)?.toInt() ?? 0;

        setState(() {
          _totalPatients = remotePatients > 0 ? remotePatients : patients;
          _highRiskCount = remoteHigh > 0 ? remoteHigh : highRisk.length;
          _monitorCount = remoteMonitor > 0 ? remoteMonitor : monitorAlerts;
          _emergencyCount = remoteEmergency > 0 ? remoteEmergency : emergencyAlerts;
          _interventionSuccessRate = interventionSuccessRate;
          _wearableRiskSignals = wearableRiskSignals;
          _remoteEntries = remoteEntries.take(8).toList();
          _remoteSyncEnabled = _backendApiService.isConfigured;
          _recentAlerts = pendingAlerts.take(5).toList();
          _patientAnalysis = analysisMap;
        });
      }
    } catch (e) {
      debugPrint('Error loading metrics: $e');
    }
  }

  void _startRealtimeUpdates() {
    _updateTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _loadMetrics();
    });
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Therapist Intelligence Dashboard',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Crisis prediction, wearable trends, and intervention outcomes',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _remoteSyncEnabled
                    ? 'Cloud sync active (Clinic: ${_backendApiService.clinicCode})'
                    : 'Cloud sync disabled. Set MINDTWIN_API_BASE_URL and MINDTWIN_CLINIC_CODE.',
                style: TextStyle(
                  color: _remoteSyncEnabled ? AppTheme.safeGreen : AppTheme.warningAmber,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),

          // Metrics Grid
          GridView(
            physics: const NeverScrollableScrollPhysics(),
            shrinkWrap: true,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              childAspectRatio: 0.9,
            ),
            children: [
              _buildMetricCard(
                'Total Patients',
                _totalPatients.toString(),
                Icons.groups_outlined,
                AppTheme.primaryIndigo,
              ),
              _buildMetricCard(
                'High Risk',
                _highRiskCount.toString(),
                Icons.warning_amber,
                _highRiskCount > 0 ? AppTheme.riskRed : AppTheme.safeGreen,
              ),
              _buildMetricCard(
                'Emergency',
                _emergencyCount.toString(),
                Icons.notification_important_outlined,
                _emergencyCount > 0 ? AppTheme.riskRed : AppTheme.safeGreen,
              ),
              _buildMetricCard(
                'Monitor',
                _monitorCount.toString(),
                Icons.monitor_heart,
                _monitorCount > 0 ? AppTheme.warningAmber : AppTheme.safeGreen,
              ),
            ],
          ),
          const SizedBox(height: 32),

          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.cardDark,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Clinical Analytics',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _buildMiniStat(
                        label: 'Intervention Success',
                        value: '${(_interventionSuccessRate * 100).toStringAsFixed(0)}%',
                        color: AppTheme.safeGreen,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildMiniStat(
                        label: 'Sleep Risk Signal',
                        value: '${(_wearableRiskSignals['sleepRisk'] ?? 0).toStringAsFixed(0)}',
                        color: AppTheme.warningAmber,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildMiniStat(
                        label: 'Activity Risk Signal',
                        value: '${(_wearableRiskSignals['activityRisk'] ?? 0).toStringAsFixed(0)}',
                        color: AppTheme.primaryIndigo,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          if (_remoteEntries.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.cardDark,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Live Patient Check-ins (Cloud)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  ..._remoteEntries.map((entry) {
                    final score = ((entry['risk_score'] as num?) ?? 0).toDouble();
                    final state = (entry['risk_state'] ?? 'Unknown').toString();
                    final mood = ((entry['mood_score'] as num?) ?? 0).toDouble();
                    final sleep = ((entry['sleep_hours'] as num?) ?? 0).toDouble();
                    final anxiety = ((entry['anxiety_level'] as num?) ?? 0).toDouble();
                    final energy = ((entry['energy_level'] as num?) ?? 0).toDouble();
                    final hr = ((entry['heart_rate'] as num?) ?? 0).toDouble();
                    final activity = ((entry['activity_level'] as num?) ?? 0).toDouble();
                    final screen = ((entry['screen_time_hours'] as num?) ?? 0).toDouble();
                    final wellbeing = ((entry['wellbeing_score'] as num?) ?? 0).toDouble();
                    final intervention = (entry['intervention_title'] ?? '').toString();
                    final notes = (entry['notes'] ?? '').toString();
                    final explainability = (entry['explainability'] is List)
                      ? (entry['explainability'] as List)
                        .whereType<Map>()
                        .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
                        .cast<Map<String, dynamic>>()
                        .toList()
                      : const <Map<String, dynamic>>[];
                    final topFactors = explainability
                      .take(3)
                      .map((f) => '${f['factor'] ?? 'factor'} ${((f['contributionPercent'] as num?) ?? 0).toStringAsFixed(0)}%')
                      .join(', ');
                    final color = score >= 90
                        ? AppTheme.riskRed
                        : (score >= 70 ? AppTheme.warningAmber : AppTheme.safeGreen);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: color.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  (entry['patient_name'] ?? 'Patient').toString(),
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              Text(
                                (entry['created_at'] ?? '').toString().split('T').first,
                                style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.55)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Risk ${score.toStringAsFixed(0)} - $state | Wellbeing ${wellbeing.toStringAsFixed(0)}%',
                            style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.82)),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Mood ${mood.toStringAsFixed(1)} | Sleep ${sleep.toStringAsFixed(1)}h | Anxiety ${anxiety.toStringAsFixed(1)} | Energy ${energy.toStringAsFixed(1)}',
                            style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.7)),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'HR ${hr.toStringAsFixed(0)} bpm | Activity ${activity.toStringAsFixed(1)} | Screen ${screen.toStringAsFixed(1)}h',
                            style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.7)),
                          ),
                          if (intervention.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Intervention: $intervention',
                              style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.78)),
                            ),
                          ],
                          if (topFactors.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Factors: $topFactors',
                              style: TextStyle(fontSize: 10, color: Colors.white.withValues(alpha: 0.62)),
                            ),
                          ],
                          if (notes.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Notes: $notes',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, color: Colors.white.withValues(alpha: 0.6)),
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          if (_remoteEntries.isNotEmpty) const SizedBox(height: 24),

          // ML-Powered High-Risk Patient Analysis
          if (_patientAnalysis.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Patient Analysis',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                ..._patientAnalysis.entries.map((entry) {
                  final analysis = entry.value;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.cardDark,
                      border: Border.all(
                        color: _getRiskBorderColor(analysis.riskLevel),
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(12),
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
                                Text(
                                  'Risk Level: ${analysis.riskLevel}',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: _getRiskTextColor(analysis.riskLevel),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Risk Score: ${(analysis.riskScore * 100).toStringAsFixed(1)}%',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'Trend: ${analysis.trendDirection}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: analysis.trendSlope < -0.02
                                        ? AppTheme.safeGreen
                                        : (analysis.trendSlope > 0.02
                                            ? AppTheme.riskRed
                                            : Colors.white70),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Wellbeing: ${analysis.wellbeingIndex.toStringAsFixed(1)}%',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryIndigo.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            analysis.recommendation,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (analysis.patterns.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Patterns:',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.7),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ...analysis.patterns.take(2).map((pattern) => Text(
                                '• $pattern',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.white70,
                                ),
                              )),
                        ],
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 32),
              ],
            ),

          // Active SOS Alerts
          if (_recentAlerts.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Active Crisis Alerts',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                ..._recentAlerts.map((alert) => Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.cardDark,
                    border: Border.all(
                      color: alert.status == 'pending'
                          ? AppTheme.riskRed.withValues(alpha: 0.5)
                          : Colors.white.withValues(alpha: 0.1),
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            alert.reason,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.riskRed,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.riskRed.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              alert.severity,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.riskRed,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Patient: ${alert.patientName} (${alert.patientId})',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Reported: ${alert.timestamp.toIso8601String().split('T')[0]}',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.5),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () async {
                                await _dbService.updateCrisisAlertStatus(
                                  alert.id,
                                  'resolved',
                                  acknowledgedBy: 'therapist',
                                );
                                await _loadMetrics();
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('✅ Alert marked as resolved'),
                                    backgroundColor: AppTheme.safeGreen,
                                  ),
                                );
                              },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                side: const BorderSide(
                                  color: AppTheme.safeGreen,
                                ),
                              ),
                              child: const Text(
                                'Resolve',
                                style: TextStyle(color: AppTheme.safeGreen),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => ChatScreen(
                                      otherUserId: alert.patientId,
                                      otherUserName: alert.patientName,
                                      isTherapist: true,
                                    ),
                                  ),
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primaryIndigo,
                                padding: const EdgeInsets.symmetric(vertical: 10),
                              ),
                              child: const Text('Contact'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                )).toList(),
              ],
            )
          else
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppTheme.cardDark,
                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.check_circle,
                    size: 48,
                    color: AppTheme.safeGreen.withValues(alpha: 0.5),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'All Clear',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.safeGreen,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'No active crisis alerts',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 32),

          // Quick Actions
          Text(
            'Quick Actions',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.person_add),
            label: const Text('Add New Patient'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryIndigo,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard(
    String label,
    String value,
    IconData icon,
    Color accentColor,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        border: Border.all(
          color: accentColor.withValues(alpha: 0.3),
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 30,
            color: accentColor,
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Colors.white.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: accentColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniStat({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11),
          ),
        ],
      ),
    );
  }

  Color _getRiskBorderColor(String riskLevel) {
    switch (riskLevel) {
      case 'Critical':
        return AppTheme.riskRed;
      case 'High':
        return Colors.orange;
      case 'Moderate':
        return Colors.amber;
      case 'Low':
        return AppTheme.safeGreen;
      default:
        return Colors.white30;
    }
  }

  Color _getRiskTextColor(String riskLevel) {
    switch (riskLevel) {
      case 'Critical':
        return AppTheme.riskRed;
      case 'High':
        return Colors.orange;
      case 'Moderate':
        return Colors.amber;
      case 'Low':
        return AppTheme.safeGreen;
      default:
        return Colors.white70;
    }
  }

  @override
  void dispose() {
    _updateTimer.cancel();
    super.dispose();
  }
}
