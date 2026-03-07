import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../core/theme/app_theme.dart';
import '../../models/daily_log.dart';
import '../../models/patient.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import 'stress_relief_games.dart';

class DailyCheckInScreen extends StatefulWidget {
  const DailyCheckInScreen({Key? key}) : super(key: key);

  @override
  State<DailyCheckInScreen> createState() => _DailyCheckInScreenState();
}

class _DailyCheckInScreenState extends State<DailyCheckInScreen> {
  late final AuthService _authService;
  late final DatabaseService _dbService;
  
  double _moodScore = 5.0;
  double _sleepHours = 7.0;
  double _anxietyLevel = 5.0;
  double _wellbeingScore = 50.0;
  String _notes = '';
  bool _isSubmitting = false;
  String? _successMessage;

  @override
  void initState() {
    super.initState();
    _authService = AuthService();
    _dbService = DatabaseService();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily Check-In'),
        backgroundColor: AppTheme.backgroundDark,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Success message
            if (_successMessage != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.safeGreen.withOpacity(0.2),
                  border: Border.all(color: AppTheme.safeGreen),
                  borderRadius: BorderRadius.circular(8),
                ),
                margin: const EdgeInsets.only(bottom: 24),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle, color: Color(0xFF22c55e)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _successMessage!,
                        style: const TextStyle(
                          color: Color(0xFF22c55e),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Header
            Center(
              child: Column(
                children: [
                  Text(
                    'How are you feeling today?',
                    style: Theme.of(context).textTheme.headlineMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your daily check-in helps track your mental health',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.6),
                      fontSize: 14,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),

            // Mood Score
            _buildScoreSection(
              title: 'How\'s your mood today?',
              emoji: '😊',
              value: _moodScore,
              onChanged: (val) => setState(() => _moodScore = val),
              min: 0,
              max: 10,
              label: _getMoodLabel(_moodScore),
            ),
            const SizedBox(height: 24),

            // Sleep Hours
            _buildScoreSection(
              title: 'How many hours did you sleep?',
              emoji: '😴',
              value: _sleepHours,
              onChanged: (val) => setState(() => _sleepHours = val),
              min: 0,
              max: 12,
              label: '${_sleepHours.toStringAsFixed(1)} hours',
            ),
            const SizedBox(height: 24),

            // Anxiety Level
            _buildScoreSection(
              title: 'What\'s your anxiety level?',
              emoji: '😰',
              value: _anxietyLevel,
              onChanged: (val) => setState(() => _anxietyLevel = val),
              min: 0,
              max: 10,
              label: _getAnxietyLabel(_anxietyLevel),
            ),
            const SizedBox(height: 24),

            // Overall Wellbeing
            _buildScoreSection(
              title: 'Overall wellbeing score',
              emoji: '✨',
              value: _wellbeingScore,
              onChanged: (val) => setState(() => _wellbeingScore = val),
              min: 0,
              max: 100,
              label: '${_wellbeingScore.toStringAsFixed(0)}/100',
            ),
            const SizedBox(height: 24),

            // Notes
            const Text(
              'Additional Notes',
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              onChanged: (val) => _notes = val,
              maxLines: 4,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Anything else you want to share?',
                hintStyle: TextStyle(color: Colors.white.withOpacity(0.4)),
                filled: true,
                fillColor: AppTheme.cardDark,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: AppTheme.primaryIndigo),
                ),
              ),
            ),
            const SizedBox(height: 32),

            // Submit Button
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed: _isSubmitting ? null : _submitCheckIn,
                child: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      )
                    : const Text(
                        'Save Check-in',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _buildScoreSection({
    required String title,
    required String emoji,
    required double value,
    required Function(double) onChanged,
    required double min,
    required double max,
    required String label,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              emoji,
              style: const TextStyle(fontSize: 20),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: AppTheme.cardDark,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withOpacity(0.1)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            children: [
              Slider(
                value: value,
                min: min,
                max: max,
                divisions: (max - min).toInt(),
                activeColor: AppTheme.primaryIndigo,
                inactiveColor: Colors.white.withOpacity(0.1),
                onChanged: onChanged,
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _getMoodLabel(double score) {
    if (score <= 2) return '😢 Very Poor';
    if (score <= 4) return '😞 Poor';
    if (score <= 6) return '😐 Okay';
    if (score <= 8) return '😊 Good';
    return '😄 Excellent';
  }

  String _getAnxietyLabel(double score) {
    if (score <= 2) return '😌 Relaxed';
    if (score <= 4) return '🧘 Calm';
    if (score <= 6) return '😐 Moderate';
    if (score <= 8) return '😟 Anxious';
    return '😰 Very Anxious';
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
      final userId = _authService.currentUserId;
      if (userId == null) {
        throw Exception('Not authenticated');
      }

      // Create daily log
      final log = DailyLog(
        id: const Uuid().v4(),
        patientId: userId,
        timestamp: DateTime.now(),
        moodScore: _moodScore,
        sleepHours: _sleepHours,
        energyLevel: _wellbeingScore / 10,
        anxietyLevel: _anxietyLevel,
        selfReportScore: _wellbeingScore,
        wellbeingScore: (_moodScore * 10 + _wellbeingScore) / 2,
        date: DateTime.now().toIso8601String().split('T')[0],
        notes: _notes,
      );

      // Save to database
      await _dbService.insertDailyLog(log);

      final riskPercentage = calculateRisk(log);
      final riskValue = (riskPercentage / 100).clamp(0.0, 1.0);
      final wellbeingValue = (1.0 - riskValue) * 100;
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

      if (mounted) {
        setState(() {
          _successMessage =
              '✅ Check-in saved successfully! Risk level: $riskPercentage%';
          _isSubmitting = false;
        });

        // Navigate to stress relief games screen
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => StressReliefGamesScreen(
                  riskPercentage: riskPercentage,
                ),
              ),
            );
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
