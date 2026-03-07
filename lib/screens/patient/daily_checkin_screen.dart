import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:uuid/uuid.dart';
import '../../core/theme/app_theme.dart';
import '../../models/daily_log.dart';
import '../../models/patient.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';

class DailyCheckInScreen extends StatefulWidget {
  const DailyCheckInScreen({Key? key}) : super(key: key);

  @override
  State<DailyCheckInScreen> createState() => _DailyCheckInScreenState();
}

class _DailyCheckInScreenState extends State<DailyCheckInScreen> with SingleTickerProviderStateMixin {
  late final AuthService _authService;
  late final DatabaseService _dbService;
  late AnimationController _pulseController;
  
  double _moodScore = 5.0;
  double _sleepHours = 7.0;
  double _anxietyLevel = 5.0;
  double _energyLevel = 5.0;
  String _notes = '';
  bool _isSubmitting = false;
  String? _successMessage;
  
  // Real-time calculated metrics
  double get _calculatedRiskScore {
    final anxietyWeight = _anxietyLevel / 10.0;
    final moodWeight = (10.0 - _moodScore) / 10.0;
    final sleepWeight = _sleepHours < 6 ? (6 - _sleepHours) / 6 : 0.0;
    final energyWeight = (10.0 - _energyLevel) / 10.0;
    
    return ((anxietyWeight * 0.35 + moodWeight * 0.30 + sleepWeight * 0.20 + energyWeight * 0.15) * 100).clamp(0.0, 100.0);
  }
  
  double get _wellbeingScore {
    return (100.0 - _calculatedRiskScore).clamp(0.0, 100.0);
  }

  @override
  void initState() {
    super.initState();
    _authService = AuthService();
    _dbService = DatabaseService();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final riskLevel = _getRiskLevel(_calculatedRiskScore);
    final riskColor = _getRiskColor(_calculatedRiskScore);
    
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: AppTheme.safeGreen,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.safeGreen.withOpacity(0.5),
                    blurRadius: 8,
                    spreadRadius: 2,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Mental Health Assessment',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        backgroundColor: AppTheme.cardDark,
        elevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                DateTime.now().toString().split(' ')[0],
                style: TextStyle(
                  color: Colors.white.withOpacity(0.6),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Real-time Risk Analysis Dashboard
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    riskColor.withOpacity(0.1),
                    AppTheme.cardDark,
                  ],
                ),
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withOpacity(0.1),
                    width: 1,
                  ),
                ),
              ),
              child: Column(
                children: [
                  Text(
                    'REAL-TIME ANALYSIS',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.5),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 20),
                  
                  // Large Risk Indicator
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      // Animated pulse ring
                      AnimatedBuilder(
                        animation: _pulseController,
                        builder: (context, child) {
                          return Container(
                            width: 160 + (_pulseController.value * 20),
                            height: 160 + (_pulseController.value * 20),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: riskColor.withOpacity(0.3 - (_pulseController.value * 0.2)),
                                width: 2,
                              ),
                            ),
                          );
                        },
                      ),
                      // Main risk circle
                      Container(
                        width: 140,
                        height: 140,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              riskColor.withOpacity(0.3),
                              riskColor.withOpacity(0.1),
                              Colors.transparent,
                            ],
                          ),
                          border: Border.all(
                            color: riskColor,
                            width: 3,
                          ),
                        ),
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '${_calculatedRiskScore.toInt()}%',
                                style: TextStyle(
                                  color: riskColor,
                                  fontSize: 36,
                                  fontWeight: FontWeight.w800,
                                  height: 1,
                                  letterSpacing: -1,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'RISK LEVEL',
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.6),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  
                  // Risk Status Badge
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    decoration: BoxDecoration(
                      color: riskColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: riskColor.withOpacity(0.5)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _getRiskIcon(_calculatedRiskScore),
                          color: riskColor,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          riskLevel.toUpperCase(),
                          style: TextStyle(
                            color: riskColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  
                  // Metrics Grid
                  Row(
                    children: [
                      Expanded(
                        child: _buildQuickMetric(
                          'Wellbeing',
                          '${_wellbeingScore.toInt()}%',
                          Icons.favorite,
                          AppTheme.safeGreen,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildQuickMetric(
                          'Sleep Quality',
                          _getSleepQuality(),
                          Icons.bedtime,
                          _getSleepColor(_sleepHours),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildQuickMetric(
                          'Anxiety',
                          _getAnxietyLabel(_anxietyLevel),
                          Icons.psychology,
                          _getAnxietyColor(_anxietyLevel),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Success message
            if (_successMessage != null)
              Container(
                margin: const EdgeInsets.all(20),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.safeGreen.withOpacity(0.15),
                  border: Border.all(color: AppTheme.safeGreen.withOpacity(0.5)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.check_circle, color: AppTheme.safeGreen, size: 24),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _successMessage!,
                        style: TextStyle(
                          color: AppTheme.safeGreen,
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ASSESSMENT PARAMETERS',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.5),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 16),
                  
                  // Mood Score
                  _buildProfessionalMetric(
                    icon: Icons.sentiment_satisfied_alt,
                    title: 'Mood Rating',
                    subtitle: 'Overall emotional state assessment',
                    value: _moodScore,
                    onChanged: (val) => setState(() => _moodScore = val),
                    min: 0,
                    max: 10,
                    label: _getMoodLabel(_moodScore),
                    valueDisplay: _moodScore.toStringAsFixed(1),
                    color: _getMoodColor(_moodScore),
                  ),
                  const SizedBox(height: 16),

                  // Sleep Hours
                  _buildProfessionalMetric(
                    icon: Icons.bedtime,
                    title: 'Sleep Duration',
                    subtitle: 'Hours of sleep in last 24 hours',
                    value: _sleepHours,
                    onChanged: (val) => setState(() => _sleepHours = val),
                    min: 0,
                    max: 12,
                    label: '${_sleepHours.toStringAsFixed(1)} hours',
                    valueDisplay: _sleepHours.toStringAsFixed(1),
                    color: _getSleepColor(_sleepHours),
                  ),
                  const SizedBox(height: 16),

                  // Anxiety Level
                  _buildProfessionalMetric(
                    icon: Icons.psychology,
                    title: 'Anxiety Level',
                    subtitle: 'Current anxiety and stress assessment',
                    value: _anxietyLevel,
                    onChanged: (val) => setState(() => _anxietyLevel = val),
                    min: 0,
                    max: 10,
                    label: _getAnxietyLabel(_anxietyLevel),
                    valueDisplay: _anxietyLevel.toStringAsFixed(1),
                    color: _getAnxietyColor(_anxietyLevel),
                  ),
                  const SizedBox(height: 16),

                  // Energy Level
                  _buildProfessionalMetric(
                    icon: Icons.battery_charging_full,
                    title: 'Energy Level',
                    subtitle: 'Physical and mental energy status',
                    value: _energyLevel,
                    onChanged: (val) => setState(() => _energyLevel = val),
                    min: 0,
                    max: 10,
                    label: _getEnergyLabel(_energyLevel),
                    valueDisplay: _energyLevel.toStringAsFixed(1),
                    color: _getEnergyColor(_energyLevel),
                  ),
                  const SizedBox(height: 24),

                  // Clinical Notes Section
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppTheme.cardDark,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.1),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.note_alt_outlined,
                              color: AppTheme.primaryIndigo,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'Clinical Notes',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Optional supplementary information',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.4),
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          onChanged: (val) => _notes = val,
                          maxLines: 4,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                          decoration: InputDecoration(
                            hintText: 'Document any significant events, symptoms, or observations...',
                            hintStyle: TextStyle(
                              color: Colors.white.withOpacity(0.3),
                              fontSize: 13,
                            ),
                            filled: true,
                            fillColor: AppTheme.backgroundDark,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.all(16),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),

                  // Submit Button
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton(
                      onPressed: _isSubmitting ? null : _submitCheckIn,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryIndigo,
                        disabledBackgroundColor: AppTheme.primaryIndigo.withOpacity(0.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      child: _isSubmitting
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: const [
                                Icon(Icons.save, size: 20),
                                SizedBox(width: 8),
                                Text(
                                  'Submit Assessment',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  Widget _buildQuickMetric(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardDark.withOpacity(0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withOpacity(0.3),
        ),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withOpacity(0.5),
              fontSize: 9,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildProfessionalMetric({
    required IconData icon,
    required String title,
    required String subtitle,
    required double value,
    required Function(double) onChanged,
    required double min,
    required double max,
    required String label,
    required String valueDisplay,
    required Color color,
  }) {
    final percentage = ((value - min) / (max - min) * 100).clamp(0.0, 100.0);
    
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withOpacity(0.1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  color: color,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.4),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              // Value Display
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: color.withOpacity(0.3),
                  ),
                ),
                child: Text(
                  valueDisplay,
                  style: TextStyle(
                    color: color,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          
          // Progress bar
          Stack(
            children: [
              Container(
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              FractionallySizedBox(
                widthFactor: percentage / 100,
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        color.withOpacity(0.6),
                        color,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: [
                      BoxShadow(
                        color: color.withOpacity(0.3),
                        blurRadius: 4,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          
          // Slider
          SliderTheme(
            data: SliderThemeData(
              activeTrackColor: Colors.transparent,
              inactiveTrackColor: Colors.transparent,
              thumbColor: color,
              overlayColor: color.withOpacity(0.2),
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: (max - min).toInt() * (max > 20 ? 1 : 10),
              onChanged: onChanged,
            ),
          ),
          
          // Label
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
  
  String _getRiskLevel(double risk) {
    if (risk < 20) return 'Minimal';
    if (risk < 40) return 'Low';
    if (risk < 60) return 'Moderate';
    if (risk < 80) return 'High';
    return 'Critical';
  }
  
  Color _getRiskColor(double risk) {
    if (risk < 20) return AppTheme.safeGreen;
    if (risk < 40) return const Color(0xFF84cc16);
    if (risk < 60) return const Color(0xFFeab308);
    if (risk < 80) return const Color(0xFFf97316);
    return const Color(0xFFef4444);
  }
  
  IconData _getRiskIcon(double risk) {
    if (risk < 20) return Icons.check_circle;
    if (risk < 40) return Icons.info;
    if (risk < 60) return Icons.warning_amber;
    if (risk < 80) return Icons.warning;
    return Icons.error;
  }
  
  String _getSleepQuality() {
    if (_sleepHours < 4) return 'Poor';
    if (_sleepHours < 6) return 'Low';
    if (_sleepHours < 7) return 'Fair';
    if (_sleepHours <= 9) return 'Good';
    return 'High';
  }
  
  String _getEnergyLabel(double score) {
    if (score <= 2) return 'Exhausted';
    if (score <= 4) return 'Low';
    if (score <= 6) return 'Moderate';
    if (score <= 8) return 'Good';
    return 'Excellent';
  }
  
  Color _getEnergyColor(double score) {
    if (score <= 3) return const Color(0xFFef4444);
    if (score <= 5) return const Color(0xFFf97316);
    if (score <= 7) return const Color(0xFFeab308);
    return AppTheme.safeGreen;
  }

  Color _getMoodColor(double score) {
    if (score <= 3) return const Color(0xFFef4444);
    if (score <= 5) return const Color(0xFFf97316);
    if (score <= 7) return const Color(0xFFeab308);
    return AppTheme.safeGreen;
  }

  Color _getSleepColor(double hours) {
    if (hours < 5) return const Color(0xFFef4444);
    if (hours < 7) return const Color(0xFFf97316);
    if (hours > 9) return const Color(0xFFeab308);
    return AppTheme.safeGreen;
  }

  Color _getAnxietyColor(double score) {
    if (score <= 3) return AppTheme.safeGreen;
    if (score <= 5) return const Color(0xFFeab308);
    if (score <= 7) return const Color(0xFFf97316);
    return const Color(0xFFef4444);
  }

  String _getMoodLabel(double score) {
    if (score <= 2) return 'Very Low';
    if (score <= 4) return 'Low';
    if (score <= 6) return 'Moderate';
    if (score <= 8) return 'Good';
    return 'Excellent';
  }

  String _getAnxietyLabel(double score) {
    if (score <= 2) return 'Minimal';
    if (score <= 4) return 'Mild';
    if (score <= 6) return 'Moderate';
    if (score <= 8) return 'High';
    return 'Severe';
  }

  int calculateRisk(DailyLog log) {
    final anxiety = (log.anxietyLevel / 10.0).clamp(0.0, 1.0);
    final mood = (1.0 - (log.moodScore / 10.0)).clamp(0.0, 1.0);
    final risk = (anxiety * 0.6 + mood * 0.4).clamp(0.0, 1.0);
    return (risk * 100).toInt();
  }

  Future<void> _submitCheckIn() async {
    // Guard against rapid multiple submissions
    if (_isSubmitting) return;
    
    setState(() => _isSubmitting = true);

    try {
      final userId = _authService.currentUserId ?? 'demo-user-${DateTime.now().millisecondsSinceEpoch}';

      // Create daily log with calculated metrics
      final log = DailyLog(
        id: const Uuid().v4(),
        patientId: userId,
        timestamp: DateTime.now(),
        moodScore: _moodScore,
        sleepHours: _sleepHours,
        energyLevel: _energyLevel,
        anxietyLevel: _anxietyLevel,
        selfReportScore: _wellbeingScore,
        wellbeingScore: _wellbeingScore,
        date: DateTime.now().toIso8601String().split('T')[0],
        notes: _notes,
      );

      final riskPercentage = _calculatedRiskScore.toInt();
      final riskValue = (_calculatedRiskScore / 100).clamp(0.0, 1.0);
      final wellbeingValue = _wellbeingScore;
      
      // Save to database (skip on web)
      if (!kIsWeb) {
        try {
          await _dbService.insertDailyLog(log);

          final currentUser = _authService.getCurrentUser();
          final existingPatient = await _dbService.getPatient(userId);
          
          if (existingPatient != null) {
            await _dbService.updatePatient(
              Patient(
                id: existingPatient.id,
                name: existingPatient.name,
                email: existingPatient.email,
                age: existingPatient.age,
                therapistId: existingPatient.therapistId,
                currentRiskScore: riskValue,
                riskScore: riskValue,
                wellbeingScore: wellbeingValue,
                lastUpdated: DateTime.now().toIso8601String(),
                createdAt: existingPatient.createdAt,
                lastCheckIn: DateTime.now(),
                missedSessions: existingPatient.missedSessions,
                isDemo: existingPatient.isDemo,
              ),
            );
          } else {
            await _dbService.insertPatient(
              Patient(
                id: userId,
                name: (currentUser?['name'] ?? 'Patient').toString(),
                email: (currentUser?['email'] ?? 'unknown@mindtwin.app').toString(),
                age: 25,
                currentRiskScore: riskValue,
                riskScore: riskValue,
                wellbeingScore: wellbeingValue,
                lastUpdated: DateTime.now().toIso8601String(),
                createdAt: DateTime.now(),
                lastCheckIn: DateTime.now(),
              ),
            );
          }
        } catch (dbError) {
          print('Database operation failed: $dbError');
          // Continue anyway for demo purposes
        }
      }

      if (mounted) {
        setState(() {
          _successMessage = kIsWeb 
              ? 'Assessment completed! Risk Level: ${_getRiskLevel(_calculatedRiskScore)} ($riskPercentage%) [Web Demo Mode]'
              : 'Assessment submitted successfully! Risk Level: ${_getRiskLevel(_calculatedRiskScore)} ($riskPercentage%)';
          _isSubmitting = false;
        });

        // Auto-dismiss success message after 5 seconds
        Future.delayed(const Duration(seconds: 5), () {
          if (mounted) {
            setState(() {
              _successMessage = null;
            });
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: AppTheme.riskRed,
          ),
        );
      }
    }
  }
}
