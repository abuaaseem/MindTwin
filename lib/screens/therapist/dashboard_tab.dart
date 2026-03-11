import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import '../../core/theme/app_theme.dart';
import '../../services/advanced_clinical_ai_service.dart';
import '../../services/backend_api_service.dart';
import '../../services/database_service.dart';
import '../../services/ml_analysis_service.dart';
import '../../services/ml_risk_service.dart';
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
  late final MlRiskService _riskService;
  late final AdvancedClinicalAIService _advancedService;
  late final BackendApiService _backendApiService;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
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
  Map<String, RiskPrediction> _patientRiskPredictions = const {};
  final Set<String> _seenPendingAlertIds = <String>{};
  String? _firestoreError;
  StreamSubscription<QuerySnapshot>? _patientStreamSub;
  StreamSubscription<QuerySnapshot>? _logsStreamSub;

  @override
  void initState() {
    super.initState();
    _dbService = DatabaseService();
    _mlService = MLAnalysisService();
    _riskService = MlRiskService();
    _advancedService = AdvancedClinicalAIService();
    _backendApiService = BackendApiService();
    _setupFirestoreStreams();
    _loadMetrics();
    _startRealtimeUpdates();
  }

  void _setupFirestoreStreams() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      debugPrint('[DashboardTab] _setupFirestoreStreams: no current user');
      return;
    }
    debugPrint('[DashboardTab] Setting up Firestore streams for uid=$uid');

    // Stream 1: real-time patient count
    _patientStreamSub = _firestore
        .collection('users')
        .where('role', isEqualTo: 'patient')
        .where('therapistId', isEqualTo: uid)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      debugPrint('[DashboardTab] Patient stream: ${snap.docs.length} patients');
      setState(() {
        _totalPatients = snap.docs.length;
        _firestoreError = null;
      });
    }, onError: (e) {
      debugPrint('[DashboardTab] Patient stream error: $e');
      if (mounted) setState(() => _firestoreError = e.toString());
    });

    // Stream 2: real-time daily logs → risk counters + check-in cards
    _logsStreamSub = _firestore
        .collection('daily_logs')
        .where('therapistId', isEqualTo: uid)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      int highRisk = 0, emergency = 0, monitor = 0;
      final entries = <Map<String, dynamic>>[];
      final sortedDocs = snap.docs.map((d) => d.data()).toList()
        ..sort((a, b) {
          final ta = a['timestamp'];
          final tb = b['timestamp'];
          if (ta is Timestamp && tb is Timestamp) return tb.compareTo(ta);
          return 0;
        });
      for (final log in sortedDocs) {
        final wellbeing = (log['wellbeingScore'] as num?)?.toDouble() ?? 50.0;
        final riskScore = 100.0 - wellbeing;
        if (riskScore >= 80) {
          emergency++;
        } else if (riskScore >= 50) {
          highRisk++;
        } else if (riskScore >= 30) {
          monitor++;
        }
        if (entries.length < 8) {
          entries.add({
            'risk_score': riskScore,
            'risk_state': riskScore >= 80
                ? 'Emergency'
                : (riskScore >= 50 ? 'High Risk' : 'Stable'),
            'mood_score': log['moodScore'] ?? 0,
            'sleep_hours': log['sleepHours'] ?? 0,
            'anxiety_level': 5,
            'energy_level': log['energyLevel'] ?? 0,
            'heart_rate': 0,
            'activity_level': 0,
            'screen_time_hours': 0,
            'wellbeing_score': wellbeing,
            'intervention_title': '',
            'notes': log['patientId'] ?? '',
            'explainability': const [],
          });
        }
      }
      setState(() {
        _highRiskCount = highRisk;
        _emergencyCount = emergency;
        _monitorCount = monitor;
        _remoteEntries = entries;
      });
    }, onError: (e) {
      debugPrint('[DashboardTab] Logs stream error: $e');
    });
  }

  Future<void> _loadMetrics() async {
    try {
      // Streams already handle _totalPatients, _highRiskCount, _emergencyCount,
      // _monitorCount, _remoteEntries in real-time.
      // This periodic job handles local DB + backend API supplemental data.
      final highRisk = await _dbService.getHighRiskPatients();
      final sosAlerts = await _dbService.getAllCrisisAlerts();
      final interventionSuccessRate =
          await _advancedService.computeInterventionSuccessRate();
      final wearableRiskSignals =
          await _advancedService.summarizeWearableRiskSignals();
      final remote =
          await _backendApiService.fetchSharedTherapistDashboard(limit: 100);

      final pendingAlerts =
          sosAlerts.where((e) => e.status == 'pending').toList();
      for (final alert in pendingAlerts) {
        if (!_seenPendingAlertIds.contains(alert.id)) {
          _seenPendingAlertIds.add(alert.id);
          await NotificationService.showSosAlert(
            patientName: alert.patientName,
            reason: alert.reason,
          );
        }
      }

      final analysisMap = <String, dynamic>{};
      final predictionMap = <String, RiskPrediction>{};
      for (final patient in highRisk) {
        try {
          final analysis = await _mlService.analyzePatientHealth(patient.id);
          analysisMap[patient.id] = analysis;
        } catch (e) {
          debugPrint('Error analyzing patient ${patient.id}: $e');
        }
      }

      final patientIds = <String>{
        ...highRisk.map((p) => p.id),
        ..._remoteEntries
            .map((entry) => (entry['notes'] ?? '').toString())
            .where((id) => id.isNotEmpty),
      };

      for (final id in patientIds.take(12)) {
        try {
          final prediction = await _riskService.predictRisk(id);
          predictionMap[id] = prediction;
        } catch (e) {
          debugPrint('Error predicting 7-day risk for $id: $e');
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

        setState(() {
          // Use stream-provided counts as-is; only fill in from backend
          // if the Firestore streams haven't delivered data yet.
          if (_totalPatients == 0) {
            _totalPatients =
                (remoteSummary['totalPatients'] as num?)?.toInt() ??
                    highRisk.length;
          }
          if (_highRiskCount == 0) {
            _highRiskCount =
                (remoteSummary['highRiskCount'] as num?)?.toInt() ??
                    highRisk.length;
          }
          if (_remoteEntries.isEmpty && remoteEntries.isNotEmpty) {
            _remoteEntries = remoteEntries.take(8).toList();
          }
          _interventionSuccessRate = interventionSuccessRate;
          _wearableRiskSignals = wearableRiskSignals;
          _remoteSyncEnabled = _backendApiService.isConfigured;
          _recentAlerts = pendingAlerts.take(5).toList();
          _patientAnalysis = analysisMap;
          _patientRiskPredictions = predictionMap;
        });
      }
    } catch (e) {
      debugPrint('Error loading metrics: $e');
    }
  }

  void _startRealtimeUpdates() {
    // Use 30s instead of 3s to avoid hammering Firestore on every tick.
    _updateTimer = Timer.periodic(const Duration(seconds: 30), (_) {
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
          // Firestore error banner
          if (_firestoreError != null)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.orange.shade800,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Firestore sync error: $_firestoreError',
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white, size: 16),
                    onPressed: () => setState(() => _firestoreError = null),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ),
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

          if (_patientRiskPredictions.isNotEmpty)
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
                    '7-Day Patient Risk Forecast',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  ..._patientRiskPredictions.entries.map((entry) {
                    final patientId = entry.key;
                    final prediction = entry.value;
                    final day3 = prediction.prediction7Days.length >= 3
                        ? prediction.prediction7Days[2]
                        : prediction.riskScore;
                    final worsening = prediction.trend == 'declining';
                    final predictedHighIn3Days = day3 >= 65;
                    final cardColor = prediction.riskLevel == 'critical'
                        ? AppTheme.riskRed
                        : (prediction.riskLevel == 'high'
                            ? Colors.orange
                            : (prediction.riskLevel == 'moderate'
                                ? AppTheme.warningAmber
                                : AppTheme.safeGreen));

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cardColor.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: cardColor.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Patient ${patientId.substring(0, patientId.length > 8 ? 8 : patientId.length)}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                '${prediction.riskScore}% ${prediction.riskLevel.toUpperCase()}',
                                style: TextStyle(
                                  color: cardColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '7-day: ${prediction.prediction7Days.join('  ')}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.75),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Trend: ${prediction.trend}',
                            style: TextStyle(
                              fontSize: 11,
                              color: worsening ? AppTheme.riskRed : AppTheme.safeGreen,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Model: ${prediction.source} • Confidence ${(prediction.confidence * 100).toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontSize: 10,
                              color: Colors.white.withValues(alpha: 0.65),
                            ),
                          ),
                          if (worsening || predictedHighIn3Days) ...[
                            const SizedBox(height: 6),
                            Text(
                              '⚠️ Predicted High Risk in 3 days',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.riskRed,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          if (_patientRiskPredictions.isNotEmpty) const SizedBox(height: 24),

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
    _patientStreamSub?.cancel();
    _logsStreamSub?.cancel();
    super.dispose();
  }
}
