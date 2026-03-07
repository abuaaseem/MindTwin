import 'package:flutter/material.dart';
import 'dart:async';
import '../../core/theme/app_theme.dart';
import '../../services/database_service.dart';import '../../services/ml_analysis_service.dart';import '../../services/notification_service.dart';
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
  late Timer _updateTimer;
  
  int _totalPatients = 0;
  int _highRiskCount = 0;
  int _sosAlertsCount = 0;
  List<CrisisAlert> _recentAlerts = [];
  Map<String, dynamic> _patientAnalysis = {};
  final Set<String> _seenPendingAlertIds = <String>{};

  @override
  void initState() {
    super.initState();
    _dbService = DatabaseService();
    _mlService = MLAnalysisService();
    _loadMetrics();
    _startRealtimeUpdates();
  }

  Future<void> _loadMetrics() async {
    try {
      final patients = await _dbService.getPatientCount();
      final highRisk = await _dbService.getHighRiskPatients();
      final sosAlerts = await _dbService.getAllCrisisAlerts();

      final pendingAlerts = sosAlerts.where((e) => e.status == 'pending').toList();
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
        setState(() {
          _totalPatients = patients;
          _highRiskCount = highRisk.length;
          _sosAlertsCount = pendingAlerts.length;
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
                '📊 Therapist Dashboard',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Real-time patient metrics and alerts',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.6),
                  fontSize: 14,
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
                '👥',
                'Total Patients',
                _totalPatients.toString(),
                AppTheme.primaryIndigo,
              ),
              _buildMetricCard(
                '⚠️',
                'High Risk',
                _highRiskCount.toString(),
                _highRiskCount > 0 ? AppTheme.riskRed : AppTheme.safeGreen,
              ),
              _buildMetricCard(
                '🚨',
                'SOS Alerts',
                _sosAlertsCount.toString(),
                _sosAlertsCount > 0 ? AppTheme.riskRed : AppTheme.safeGreen,
              ),
              _buildMetricCard(
                '✅',
                'Stable',
                '${(_totalPatients - _highRiskCount).clamp(0, _totalPatients)}',
                AppTheme.safeGreen,
              ),
            ],
          ),
          const SizedBox(height: 32),

          // ML-Powered High-Risk Patient Analysis
          if (_patientAnalysis.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '🤖 AI Patient Analysis',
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
                            color: AppTheme.primaryIndigo.withOpacity(0.1),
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
                              color: Colors.white.withOpacity(0.7),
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
                  '🚨 Active Crisis Alerts',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                ..._recentAlerts.map((alert) => Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.cardDark,
                    border: Border.all(
                      color: alert.status == 'pending'
                          ? AppTheme.riskRed.withOpacity(0.5)
                          : Colors.white.withOpacity(0.1),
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
                            '🚨 ${alert.reason}',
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
                              color: AppTheme.riskRed.withOpacity(0.2),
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
                          color: Colors.white.withOpacity(0.7),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Reported: ${alert.timestamp.toIso8601String().split('T')[0]}',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withOpacity(0.5),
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
                                if (!mounted) return;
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
                border: Border.all(color: Colors.white.withOpacity(0.1)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.check_circle,
                    size: 48,
                    color: AppTheme.safeGreen.withOpacity(0.5),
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
                      color: Colors.white.withOpacity(0.5),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 32),

          // Quick Actions
          Text(
            '⚡ Quick Actions',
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
    String emoji,
    String label,
    String value,
    Color accentColor,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        border: Border.all(
          color: accentColor.withOpacity(0.3),
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            emoji,
            style: const TextStyle(fontSize: 32),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Colors.white.withOpacity(0.6),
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
