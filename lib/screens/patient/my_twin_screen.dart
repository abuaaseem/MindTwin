import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/app_theme.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/ml_analysis_service.dart' show MLAnalysisService, MentalHealthAnalysis;

class MyTwinScreen extends StatefulWidget {
  const MyTwinScreen({Key? key}) : super(key: key);

  @override
  State<MyTwinScreen> createState() => _MyTwinScreenState();
}

class _MyTwinScreenState extends State<MyTwinScreen> {
  late final DatabaseService _dbService;
  late final AuthService _authService;
  late final MLAnalysisService _mlService;
  late Timer _updateTimer;
  
  // ML Analysis Results
  MentalHealthAnalysis? _analysis;
  bool _isLoading = false;
  
  @override
  void initState() {
    super.initState();
    _dbService = DatabaseService();
    _authService = AuthService();
    _mlService = MLAnalysisService();
    _isLoading = true;
    _refreshAnalysis();
    _startRealtimeUpdates();
  }

  void _startRealtimeUpdates() {
    _updateTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      await _refreshAnalysis();
    });
  }

  Future<void> _refreshAnalysis() async {
    try {
      final userId = _authService.currentUserId;
      if (userId == null) return;

      final patient = await _dbService.getPatient(userId);
      final baseAnalysis = await _mlService.analyzePatientHealth(userId);
      final prefs = await SharedPreferences.getInstance();
      final rawSnapshot = prefs.getString('last_assessment_$userId');

      Map<String, dynamic>? snapshot;
      if (rawSnapshot != null && rawSnapshot.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawSnapshot);
          if (decoded is Map<String, dynamic>) {
            snapshot = decoded;
          }
        } catch (_) {
          snapshot = null;
        }
      }

      final hasSubmittedAssessment =
          patient != null ||
          snapshot != null ||
          (baseAnalysis.detailedMetrics['dataPoints'] ?? 0) > 0;

      if (!mounted) return;

      if (!hasSubmittedAssessment) {
        setState(() {
          _analysis = null;
          _isLoading = false;
        });
        return;
      }

        final snapshotRisk = (snapshot?['riskScore'] as num?)?.toDouble();
        final syncedRiskScore = (patient?.currentRiskScore ??
            ((snapshotRisk ?? (baseAnalysis.riskScore * 100)) / 100.0))
          .clamp(0.0, 1.0);

      setState(() {
        _analysis = MentalHealthAnalysis(
          riskScore: syncedRiskScore,
          riskLevel: _classifyRiskLevel(syncedRiskScore),
          trendSlope: baseAnalysis.trendSlope,
          trendDirection: baseAnalysis.trendDirection,
          prediction: baseAnalysis.prediction,
          anomalyDetected: baseAnalysis.anomalyDetected,
          anomalyDescription: baseAnalysis.anomalyDescription,
          patterns: baseAnalysis.patterns,
          wellbeingIndex: (1.0 - syncedRiskScore) * 100,
          recommendation: baseAnalysis.recommendation,
          detailedMetrics: baseAnalysis.detailedMetrics,
        );
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error updating ML analysis: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  String _classifyRiskLevel(double score) {
    if (score < 0.4) return 'Safe';
    if (score < 0.7) return 'Monitor';
    if (score < 0.9) return 'High Risk';
    return 'Emergency';
  }

  Color _getRiskColor(String riskLevel) {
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

  @override
  Widget build(BuildContext context) {
    final analysis = _analysis;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Digital Twin'),
        backgroundColor: AppTheme.backgroundDark,
        elevation: 0,
      ),
      body: _isLoading
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(
                    color: AppTheme.primaryIndigo,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Loading AI Analysis...',
                    style: TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            )
          : analysis == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.insights_outlined, size: 40, color: Colors.white54),
                        SizedBox(height: 12),
                        Text(
                          'No submitted assessment yet.',
                          style: TextStyle(color: Colors.white70, fontSize: 16),
                          textAlign: TextAlign.center,
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Complete and submit Mental Health Assessment first to generate Digital Twin insights.',
                          style: TextStyle(color: Colors.white54, fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header
                  Center(
                    child: Column(
                      children: [
                        Text(
                          '🤖 Digital Twin',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'AI-powered mental health analysis',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.6),
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 40),

                  // Risk Gauge with ML Score
                  Center(
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(200, 200),
                          painter: RiskGaugePainter(
                            riskValue: analysis.riskScore,
                            wellbeing: analysis.wellbeingIndex / 100.0,
                          ),
                        ),
                        Column(
                          children: [
                            Text(
                              '${(analysis.riskScore * 100).toStringAsFixed(0)}%',
                              style: const TextStyle(
                                fontSize: 48,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              analysis.riskLevel,
                              style: TextStyle(
                                color: _getRiskColor(analysis.riskLevel),
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ML Recommendation Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppTheme.primaryIndigo.withValues(alpha: 0.2),
                          AppTheme.primaryIndigo.withValues(alpha: 0.1),
                        ],
                      ),
                      border: Border.all(
                        color: AppTheme.primaryIndigo.withValues(alpha: 0.3),
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          '💡 AI Recommendation',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          analysis.recommendation,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15,
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Trend Direction
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.cardDark,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.1),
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
                              '📈 Trend',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.7),
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              analysis.trendDirection,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: analysis.trendSlope < -0.02
                                    ? AppTheme.safeGreen
                                    : (analysis.trendSlope > 0.02
                                        ? AppTheme.riskRed
                                        : Colors.white70),
                              ),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '😊 Wellbeing',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.7),
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${analysis.wellbeingIndex.toStringAsFixed(1)}%',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Detected Patterns
                  if (analysis.patterns.isNotEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Detected Patterns',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        ...analysis.patterns.take(3).map((pattern) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppTheme.cardDark,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.1),
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  pattern,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            )),
                        const SizedBox(height: 24),
                      ],
                    ),

                  // 7-Day Prediction
                  if (analysis.prediction.isNotEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '📊 7-Day Risk Prediction',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 16),
                        Container(
                          height: 120,
                          decoration: BoxDecoration(
                            color: AppTheme.cardDark,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: CustomPaint(
                            painter: PredictionChartPainter(
                              values: analysis.prediction,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),

                  // Detailed Metrics
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.cardDark,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.1),
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Detailed Metrics',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 16),
                        _buildMetricRow(
                          'Anxiety Avg',
                          '${((analysis.detailedMetrics['anxietyAverage'] ?? 0.5) * 10).toStringAsFixed(1)}/10',
                        ),
                        _buildMetricRow(
                          'Mood Avg',
                          '${((analysis.detailedMetrics['moodAverage'] ?? 0.5) * 10).toStringAsFixed(1)}/10',
                        ),
                        _buildMetricRow(
                          'Sleep Avg',
                          '${((analysis.detailedMetrics['sleepAverage'] ?? 0.5) * 10).toStringAsFixed(1)}/10',
                        ),
                        _buildMetricRow(
                          'Data Points',
                          '${analysis.detailedMetrics['dataPoints']} days',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  Widget _buildMetricRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 14,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

// Custom Painters
class RiskGaugePainter extends CustomPainter {
  final double riskValue;
  final double wellbeing;

  RiskGaugePainter({
    required this.riskValue,
    required this.wellbeing,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 20;

    // Background circle
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.05)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Risk color arc
    final paint = Paint()
      ..color = riskValue > 0.7
          ? AppTheme.riskRed
          : (riskValue > 0.4 ? Colors.orange : AppTheme.safeGreen)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -3.14159,
      riskValue * 3.14159,
      false,
      paint,
    );

    // Outer ring
    canvas.drawCircle(
      center,
      radius + 12,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(RiskGaugePainter oldDelegate) {
    return oldDelegate.riskValue != riskValue;
  }
}

class PredictionChartPainter extends CustomPainter {
  final List<double> values;

  PredictionChartPainter({required this.values});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    final paint = Paint()
      ..color = AppTheme.primaryIndigo
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    final pointPaint = Paint()
      ..color = AppTheme.primaryIndigo
      ..style = PaintingStyle.fill;

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.1)
      ..strokeWidth = 0.5;

    // Draw grid lines
    for (int i = 0; i <= 4; i++) {
      final y = (size.height / 4) * i;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        gridPaint,
      );
    }

    // Convert values to canvas points
    final points = <Offset>[];
    if (values.isNotEmpty) {
      for (int i = 0; i < values.length; i++) {
        final x = (size.width / (values.length - 1)) * i;
        final y = size.height - (values[i] * size.height);
        points.add(Offset(x, y));
      }

      // Draw line
      for (int i = 0; i < points.length - 1; i++) {
        canvas.drawLine(points[i], points[i + 1], paint);
      }

      // Draw points
      for (final point in points) {
        canvas.drawCircle(point, 4, pointPaint);
      }
    }
  }

  @override
  bool shouldRepaint(PredictionChartPainter oldDelegate) {
    return true;
  }
}
