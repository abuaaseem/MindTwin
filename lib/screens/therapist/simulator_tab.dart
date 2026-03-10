import 'package:flutter/material.dart';
import 'dart:async';
import 'package:uuid/uuid.dart';
import '../../core/theme/app_theme.dart';
import '../../models/daily_log.dart';
import '../../models/intervention.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';

class SimulatorTab extends StatefulWidget {
  const SimulatorTab({Key? key}) : super(key: key);

  @override
  State<SimulatorTab> createState() => _SimulatorTabState();
}

class _SimulatorTabState extends State<SimulatorTab> {
  late final DatabaseService _dbService;
  late final AuthService _authService;
  Timer? _refreshTimer;
  
  String? _selectedPatientId;
  double _currentRisk = 0.5;
  String? _selectedIntervention;
  String _patientSummary = 'No recent daily check-in yet.';
  List<double> _trajectoryData = [];
  List<Map<String, dynamic>> _patients = [];
  DateTime? _lastCheckinAt;

  @override
  void initState() {
    super.initState();
    _dbService = DatabaseService();
    _authService = AuthService();
    _loadPatients();
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _loadPatients();
    });
  }

  Future<void> _loadPatients() async {
    try {
      final allPatients = await _dbService.getAllPatients();
      final processed = <Map<String, dynamic>>[];

      for (final patient in allPatients) {
        final logs = await _dbService.getDailyLogs(patient.id);
        final computedRisk = _calculateRiskFromLogs(logs, patient.riskScore);
        final summary = _buildSummaryFromLogs(logs);
        final latestDate = logs.isNotEmpty ? logs.first.timestamp : null;

        processed.add({
          'id': patient.id,
          'name': patient.name,
          'riskScore': computedRisk,
          'summary': summary,
          'latestCheckin': latestDate,
        });
      }

      processed.sort(
        (a, b) => ((b['riskScore'] ?? 0.0) as double)
            .compareTo(((a['riskScore'] ?? 0.0) as double)),
      );

      if (mounted) {
        setState(() {
          _patients = processed;
          if (_patients.isNotEmpty) {
            _selectedPatientId ??= (_patients.first['id'] as String);
            final selected = _patients.firstWhere(
              (p) => p['id'] == _selectedPatientId,
              orElse: () => _patients.first,
            );
            _selectedPatientId = selected['id'] as String;
            _currentRisk = (selected['riskScore'] as double).clamp(0.0, 1.0);
            _patientSummary = (selected['summary'] as String?) ?? _patientSummary;
            _lastCheckinAt = selected['latestCheckin'] as DateTime?;
          }
        });

        if (_selectedIntervention != null) {
          _rebuildTrajectory();
        }
      }
    } catch (e) {
      print('Error loading patients: $e');
    }
  }

  double _calculateRiskFromLogs(List<DailyLog> logs, double fallbackRisk) {
    if (logs.isEmpty) return fallbackRisk.clamp(0.0, 1.0);
    final recentLogs = logs.take(7).toList();

    double total = 0.0;
    for (final log in recentLogs) {
      final anxietyNorm = (log.anxietyLevel / 10.0).clamp(0.0, 1.0);
      final moodInverse = (1.0 - (log.moodScore / 10.0)).clamp(0.0, 1.0);
      final sleepPenalty = ((7.5 - log.sleepHours).clamp(0.0, 4.0) / 4.0);
      total += (anxietyNorm * 0.45) + (moodInverse * 0.35) + (sleepPenalty * 0.20);
    }

    return (total / recentLogs.length).clamp(0.0, 1.0);
  }

  String _buildSummaryFromLogs(List<DailyLog> logs) {
    if (logs.isEmpty) return 'No daily check-in submitted yet.';
    final latest = logs.first;
    return 'Mood ${latest.moodScore.toStringAsFixed(1)}/10, '
        'Anxiety ${latest.anxietyLevel.toStringAsFixed(1)}/10, '
        'Sleep ${latest.sleepHours.toStringAsFixed(1)}h, '
        'Self-report ${latest.selfReportScore.toStringAsFixed(0)}/100';
  }

  double _riskReductionFor(String intervention) {
    switch (intervention) {
      case 'call':
        return 0.15;
      case 'sessions':
        return 0.50;
      case 'group':
        return 0.30;
      case 'psychiatrist':
        return 0.60;
      default:
        return 0.0;
    }
  }

  void _rebuildTrajectory() {
    if (_selectedIntervention == null) return;
    final reduction = _riskReductionFor(_selectedIntervention!);
    setState(() {
      _trajectoryData = List.generate(30, (day) {
        final naturalDailyDecay = day * 0.006;
        final baseline = (_currentRisk - naturalDailyDecay).clamp(0.0, 1.0);
        final interventionEffect = baseline * reduction;
        return (baseline - interventionEffect).clamp(0.0, 1.0);
      });
    });
  }

  Future<void> _runSimulation(String intervention) async {
    setState(() {
      _selectedIntervention = intervention;
    });
    _rebuildTrajectory();
    await _sendInterventionMessage(intervention);
  }

  Future<void> _sendInterventionMessage(String intervention) async {
    if (_selectedPatientId == null) return;
    final therapistId = _authService.currentUserId ?? 'therapist_system';

    final text = {
      'call':
          'Urgent request: your therapist wants to connect with you today. Please open chat now.',
      'sessions':
          'Care plan update: therapist recommends increasing session frequency this week.',
      'group':
          'Care plan update: therapist recommends adding group therapy support.',
      'psychiatrist':
          'Care plan update: therapist recommends psychiatrist review for additional support.',
    }[intervention] ?? 'Your therapist has updated your intervention plan.';

    final message =
        '$text\nCurrent assessed risk: ${(_currentRisk * 100).toStringAsFixed(0)}%\nLatest check-in: $_patientSummary';

    await _dbService.insertMessage(
      id: const Uuid().v4(),
      senderId: therapistId,
      receiverId: _selectedPatientId!,
      body: message,
      timestamp: DateTime.now().toIso8601String(),
      status: 'sent',
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Message sent to patient inbox'),
        backgroundColor: AppTheme.primaryIndigo,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Text(
            '🔬 Intervention Simulator',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Predict patient outcomes with different interventions',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.6),
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 28),

          // Patient Selector
          if (_patients.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.cardDark,
                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Select Patient',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white60,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButton<String>(
                    value: _selectedPatientId,
                    isExpanded: true,
                    dropdownColor: AppTheme.backgroundDark,
                    items: _patients.map((patient) {
                      return DropdownMenuItem<String>(
                        value: patient['id'],
                        child: Text(
                          '${patient['name'] ?? 'Patient'} (Risk: ${(((patient['riskScore'] ?? 0.0) as double) * 100).toStringAsFixed(0)}%)',
                          style: const TextStyle(color: Colors.white),
                        ),
                      );
                    }).toList(),
                    onChanged: (value) {
                      if (value != null) {
                        final patient = _patients.firstWhere(
                          (p) => p['id'] == value,
                        );
                        setState(() {
                          _selectedPatientId = value;
                          _currentRisk = ((patient['riskScore'] ?? 0.5) as double)
                              .clamp(0.0, 1.0);
                          _patientSummary =
                              (patient['summary'] as String?) ?? _patientSummary;
                          _lastCheckinAt = patient['latestCheckin'] as DateTime?;
                          _trajectoryData = [];
                          _selectedIntervention = null;
                        });
                      }
                    },
                  ),
                ],
              ),
            ),
          const SizedBox(height: 32),

          // Current Risk
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.cardDark,
              border: Border.all(
                color: _currentRisk > 0.7
                    ? AppTheme.riskRed.withValues(alpha: 0.5)
                    : (_currentRisk > 0.4
                        ? Colors.orange.withValues(alpha: 0.5)
                        : AppTheme.safeGreen.withValues(alpha: 0.5)),
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Current Risk',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${(_currentRisk * 100).toStringAsFixed(0)}%',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: _currentRisk > 0.7
                            ? AppTheme.riskRed
                            : (_currentRisk > 0.4
                                ? Colors.orange
                                : AppTheme.safeGreen),
                      ),
                    ),
                  ],
                ),
                Icon(
                  _currentRisk > 0.7
                      ? Icons.warning
                      : (_currentRisk > 0.4 ? Icons.info : Icons.check_circle),
                  size: 48,
                  color: _currentRisk > 0.7
                      ? AppTheme.riskRed.withValues(alpha: 0.5)
                      : (_currentRisk > 0.4
                          ? Colors.orange.withValues(alpha: 0.5)
                          : AppTheme.safeGreen.withValues(alpha: 0.5)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.cardDark,
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Latest Daily Check-In Context',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _patientSummary,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                if (_lastCheckinAt != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Last check-in: ${_lastCheckinAt!.toIso8601String().split('T').first}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 28),

          // Intervention Buttons
          Text(
            'Select Intervention',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildInterventionButton(
                'call',
                'Call Patient',
                Icons.phone,
                '15% reduction',
              ),
              _buildInterventionButton(
                'sessions',
                'Increase Sessions',
                Icons.calendar_today,
                '50% reduction',
              ),
              _buildInterventionButton(
                'group',
                'Group Therapy',
                Icons.groups,
                '30% reduction',
              ),
              _buildInterventionButton(
                'psychiatrist',
                'Psychiatrist',
                Icons.medical_services,
                '60% reduction',
              ),
            ],
          ),
          const SizedBox(height: 32),

          // 30-Day Trajectory
          if (_trajectoryData.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '30-Day Risk Trajectory',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.cardDark,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SizedBox(
                    height: 180,
                    child: CustomPaint(
                      size: Size(double.infinity, 180),
                      painter: TrajectoryChartPainter(
                        values: _trajectoryData,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.cardDark,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '📊 Projected Outcome',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Final Risk',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.6),
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                '${(_trajectoryData.last * 100).toStringAsFixed(0)}%',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.safeGreen,
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Reduction',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.6),
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                '${((_currentRisk - _trajectoryData.last) * 100).toStringAsFixed(0)}%',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.safeGreen,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: _implementIntervention,
                  icon: const Icon(Icons.check),
                  label: const Text('Implement Intervention'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.safeGreen,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildInterventionButton(
    String type,
    String label,
    IconData icon,
    String description,
  ) {
    final isSelected = _selectedIntervention == type;

    return InkWell(
      onTap: () => _runSimulation(type),
      child: Container(
        width: 160,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.cardDark,
          border: Border.all(
            color: isSelected
                ? AppTheme.primaryIndigo
                : Colors.white.withValues(alpha: 0.1),
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(12),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppTheme.primaryIndigo.withValues(alpha: 0.3),
                    blurRadius: 10,
                  ),
                ]
              : null,
        ),
        child: Column(
          children: [
            Icon(
              icon,
              size: 28,
              color: isSelected
                  ? AppTheme.primaryIndigo
                  : Colors.white.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: isSelected ? AppTheme.primaryIndigo : Colors.white,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              description,
              style: TextStyle(
                fontSize: 10,
                color: Colors.white.withValues(alpha: 0.5),
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _implementIntervention() async {
    if (_selectedIntervention == null || _selectedPatientId == null) return;

    try {
      final therapistId = _authService.currentUserId ?? 'therapist_system';
      final reduction = _riskReductionFor(_selectedIntervention!);
      final intervention = Intervention(
        id: const Uuid().v4(),
        patientId: _selectedPatientId!,
        therapistId: therapistId,
        type: _mapInterventionType(_selectedIntervention!),
        timestamp: DateTime.now(),
        projectedRiskReduction: reduction,
        description:
            'Intervention ${_selectedIntervention!} recommended at risk ${(_currentRisk * 100).toStringAsFixed(0)}%',
        isSimulated: false,
      );
      await _dbService.insertIntervention(intervention);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Intervention implemented successfully!'),
            backgroundColor: AppTheme.safeGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  InterventionType _mapInterventionType(String key) {
    switch (key) {
      case 'call':
        return InterventionType.callPatient;
      case 'sessions':
        return InterventionType.increaseSessions;
      case 'group':
        return InterventionType.groupTherapy;
      case 'psychiatrist':
        return InterventionType.psychiatristReferral;
      default:
        return InterventionType.doNothing;
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }
}

class TrajectoryChartPainter extends CustomPainter {
  final List<double> values;

  TrajectoryChartPainter({required this.values});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;

    final paint = Paint()
      ..color = AppTheme.safeGreen
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    final pointPaint = Paint()
      ..color = AppTheme.safeGreen
      ..style = PaintingStyle.fill;

    final width = size.width / (values.length - 1);
    final height = size.height;

    // Draw baseline
    canvas.drawLine(
      Offset(0, height * 0.3),
      Offset(size.width, height * 0.3),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.1)
        ..strokeWidth = 1,
    );

    // Draw line
    for (int i = 0; i < values.length - 1; i++) {
      final x1 = i * width;
      final y1 = height - (values[i] * height);
      final x2 = (i + 1) * width;
      final y2 = height - (values[i + 1] * height);

      canvas.drawLine(Offset(x1, y1), Offset(x2, y2), paint);
    }

    // Draw points
    for (int i = 0; i < values.length; i += 5) {
      final x = i * width;
      final y = height - (values[i] * height);
      canvas.drawCircle(Offset(x, y), 4, pointPaint);
    }
  }

  @override
  bool shouldRepaint(TrajectoryChartPainter oldDelegate) => true;
}
