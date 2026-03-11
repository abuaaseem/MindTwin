import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:convert';
import 'package:fl_chart/fl_chart.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/app_theme.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/ml_analysis_service.dart' show MLAnalysisService, MentalHealthAnalysis;
import '../../services/ml_risk_service.dart';

class MyTwinScreen extends StatefulWidget {
  const MyTwinScreen({Key? key}) : super(key: key);

  @override
  State<MyTwinScreen> createState() => _MyTwinScreenState();
}

class _MyTwinScreenState extends State<MyTwinScreen> {
  late final DatabaseService _dbService;
  late final AuthService _authService;
  late final MLAnalysisService _mlService;
  late final MlRiskService _riskService;
  late Timer _updateTimer;
  
  // ML Analysis Results
  MentalHealthAnalysis? _analysis;
  RiskPrediction? _riskPrediction;
  bool _isLoading = false;
  
  @override
  void initState() {
    super.initState();
    _dbService = DatabaseService();
    _authService = AuthService();
    _mlService = MLAnalysisService();
    _riskService = MlRiskService();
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

      dynamic patient;
      try {
        patient = await _dbService.getPatient(userId);
      } catch (_) {
        patient = null;
      }

      var baseAnalysis = MentalHealthAnalysis(
        riskScore: 0.5,
        riskLevel: 'Moderate',
        trendSlope: 0.0,
        trendDirection: 'Stable',
        prediction: const [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
        anomalyDetected: false,
        anomalyDescription: 'No anomaly detected',
        patterns: const [],
        wellbeingIndex: 50,
        recommendation: 'Continue daily check-ins to improve model confidence.',
        detailedMetrics: const {'dataPoints': 0},
      );
      try {
        baseAnalysis = await _mlService.analyzePatientHealth(userId);
      } catch (_) {
        // Keep web-safe fallback analysis when local DB is unavailable.
      }

      RiskPrediction riskPrediction = RiskPrediction.neutral;
      try {
        riskPrediction = await _riskService.predictRisk(userId);
      } catch (_) {
        riskPrediction = RiskPrediction.neutral;
      }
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
          (baseAnalysis.detailedMetrics['dataPoints'] ?? 0) > 0 ||
          riskPrediction.keyFactors.isNotEmpty;

      if (!mounted) return;

      if (!hasSubmittedAssessment) {
        setState(() {
          _analysis = null;
          _riskPrediction = null;
          _isLoading = false;
        });
        return;
      }

        final snapshotRisk = (snapshot?['riskScore'] as num?)?.toDouble();
        final riskFromModel = (riskPrediction.riskScore / 100.0).clamp(0.0, 1.0);
        final syncedRiskScore = (patient?.currentRiskScore ??
          ((snapshotRisk ?? (riskFromModel * 100)) / 100.0))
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
        _riskPrediction = riskPrediction;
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
    switch (riskLevel.toLowerCase()) {
      case 'critical':
      case 'emergency':
        return AppTheme.riskRed;
      case 'high':
      case 'high risk':
        return Colors.orange;
      case 'moderate':
      case 'monitor':
        return Colors.amber;
      case 'low':
      case 'safe':
        return AppTheme.safeGreen;
      default:
        return Colors.white70;
    }
  }

  String _trendLabel(String trend) {
    switch (trend.toLowerCase()) {
      case 'improving':
        return '↑ Improving';
      case 'declining':
      case 'worsening':
        return '↓ Declining';
      default:
        return '→ Stable';
    }
  }

  Widget _buildRiskPredictionChart(List<int> values) {
    final safeValues = values.isEmpty ? const [50, 50, 50, 50, 50, 50, 50] : values;
    final points = <FlSpot>[];
    for (int i = 0; i < safeValues.length; i++) {
      points.add(FlSpot(i.toDouble(), safeValues[i].toDouble()));
    }

    return SizedBox(
      height: 170,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: 100,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: 25,
            getDrawingHorizontalLine: (_) => FlLine(
              color: Colors.white.withValues(alpha: 0.12),
              strokeWidth: 1,
            ),
          ),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 25,
                reservedSize: 32,
                getTitlesWidget: (value, _) => Text(
                  value.toInt().toString(),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 10,
                  ),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 1,
                getTitlesWidget: (value, _) => Text(
                  'D${value.toInt() + 1}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 10,
                  ),
                ),
              ),
            ),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(
            show: true,
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          lineBarsData: [
            LineChartBarData(
              isCurved: true,
              spots: points,
              color: AppTheme.primaryIndigo,
              barWidth: 3,
              dotData: FlDotData(show: true),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _updateTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final analysis = _analysis;
    final prediction = _riskPrediction;
    final riskScore100 = prediction?.riskScore.toDouble() ?? ((analysis?.riskScore ?? 0.5) * 100);
    final riskRatio = (riskScore100 / 100).clamp(0.0, 1.0);
    final riskLevelLabel = prediction?.riskLevel ?? analysis?.riskLevel ?? 'moderate';
    final trendText = _trendLabel(prediction?.trend ?? analysis?.trendDirection ?? 'stable');
    final keyFactors = prediction?.keyFactors ?? const <String>[];
    final predictionChartValues = prediction?.prediction7Days ??
        (analysis?.prediction.map((e) => (e * 100).clamp(0, 100).round()).toList() ?? const <int>[]);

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
                            riskValue: riskRatio,
                            wellbeing: 1.0 - riskRatio,
                          ),
                        ),
                        Column(
                          children: [
                            Text(
                              '${riskScore100.toStringAsFixed(0)}%',
                              style: const TextStyle(
                                fontSize: 48,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              riskLevelLabel.toUpperCase(),
                              style: TextStyle(
                                color: _getRiskColor(riskLevelLabel),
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
                          keyFactors.isNotEmpty
                              ? 'Your ${keyFactors.first} is affecting your mood score'
                              : analysis.recommendation,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15,
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Model: ${prediction?.source ?? 'local_fallback'} • Confidence ${((prediction?.confidence ?? 0.5) * 100).toStringAsFixed(0)}%',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 11,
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
                              trendText,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: prediction?.trend == 'improving'
                                    ? AppTheme.safeGreen
                                    : (prediction?.trend == 'declining'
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
                              '${(100 - riskScore100).toStringAsFixed(1)}%',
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
                  if (predictionChartValues.isNotEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '📊 7-Day Risk Prediction',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.cardDark,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: _buildRiskPredictionChart(predictionChartValues),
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
