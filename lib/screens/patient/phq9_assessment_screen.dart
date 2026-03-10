import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_theme.dart';
import '../../services/backend_api_service.dart';
import '../../services/auth_service.dart';

class PHQ9AssessmentScreen extends StatefulWidget {
  const PHQ9AssessmentScreen({Key? key}) : super(key: key);

  @override
  State<PHQ9AssessmentScreen> createState() => _PHQ9AssessmentScreenState();
}

class _PHQ9AssessmentScreenState extends State<PHQ9AssessmentScreen> {
  final BackendApiService _backendApiService = BackendApiService();
  final AuthService _authService = AuthService();

  final List<String> _questions = [
    'Little interest or pleasure in doing things',
    'Feeling down, depressed, or hopeless',
    'Trouble falling or staying asleep, or sleeping too much',
    'Feeling tired or having little energy',
    'Poor appetite or overeating',
    'Feeling bad about yourself — or that you are a failure or have let your family down',
    'Trouble concentrating on things',
    'Moving or speaking so slowly that others have noticed, or the opposite — being so fidgety or restless',
    'Thoughts that you would be better off dead or of hurting yourself in some way',
  ];

  late List<int> _responses;
  List<Map<String, dynamic>> _assessmentHistory = [];
  bool _loading = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _responses = List.filled(9, 0);
    _loadAssessmentHistory();
  }

  Future<void> _loadAssessmentHistory() async {
    setState(() => _loading = true);
    try {
      final patientId = _authService.currentUserId ?? '';
      final history = await _backendApiService.getAssessmentHistory(patientId);
      if (!mounted) return;
      setState(() {
        _assessmentHistory = history;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _submitAssessment() async {
    final patientId = _authService.currentUserId ?? '';
    if (patientId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Patient ID not found')),
      );
      return;
    }

    setState(() => _submitting = true);

    try {
      final result = await _backendApiService.submitPHQ9Assessment(
        patientId: patientId,
        therapistId: 'therapist_main',
        responses: _responses,
        notes: null,
      );

      if (!mounted) return;

      if (result['success'] == true) {
        final assessment = result['assessment'] as Map<String, dynamic>?;
        final score = assessment?['score'];
        final severity = assessment?['severity'];

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Assessment submitted: Score $score ($severity)',
            ),
            backgroundColor: _getSeverityColor(severity).withValues(alpha: 0.8),
          ),
        );

        // Reload history
        await _loadAssessmentHistory();
        _resetForm();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to submit assessment')),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      setState(() => _submitting = false);
    }
  }

  void _resetForm() {
    setState(() {
      _responses = List.filled(9, 0);
    });
  }

  Color _getSeverityColor(dynamic severity) {
    final s = severity.toString().toLowerCase();
    if (s.contains('severe')) return const Color(0xFFD32F2F);
    if (s.contains('moderately_severe')) return const Color(0xFFF57C00);
    if (s.contains('moderate')) return const Color(0xFFFFA726);
    if (s.contains('mild')) return const Color(0xFFFFB74D);
    return AppTheme.safeGreen;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        backgroundColor: AppTheme.cardDark,
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.primaryIndigo.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.assessment_rounded,
                  color: AppTheme.primaryIndigo, size: 20),
            ),
            const SizedBox(width: 12),
            const Text('PHQ-9 Depression Screening',
                style: TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _loadAssessmentHistory,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildInstructions(),
                const SizedBox(height: 20),
                _buildQuestionnaire(),
                const SizedBox(height: 24),
                _buildSubmitButton(),
                const SizedBox(height: 32),
                if (_assessmentHistory.isNotEmpty) ...[
                  _buildHistorySection(),
                  const SizedBox(height: 16),
                ],
              ],
            ),
    );
  }

  Widget _buildInstructions() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Over the last 2 weeks, how often have you been bothered by any of the following problems?',
            style: TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Response Scale:\n0 = Not at all  •  1 = Several days  •  2 = More than half the days  •  3 = Nearly every day',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.6),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuestionnaire() {
    return Column(
      children: List.generate(_questions.length, (index) {
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.cardDark,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _responses[index] > 0
                  ? _getSeverityColor('moderate').withValues(alpha: 0.3)
                  : Colors.white.withValues(alpha: 0.1),
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${index + 1}. ${_questions[index]}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  ...[0, 1, 2, 3].map((val) {
                    return InkWell(
                      onTap: () {
                        setState(() => _responses[index] = val);
                      },
                      child: Container(
                        width: 50,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: _responses[index] == val
                              ? _getSeverityColor('moderate').withValues(alpha: 0.3)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _responses[index] == val
                                ? _getSeverityColor('moderate')
                                : Colors.white.withValues(alpha: 0.1),
                            width: _responses[index] == val ? 2 : 1,
                          ),
                        ),
                        child: Text(
                          val.toString(),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _responses[index] == val
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.5),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildSubmitButton() {
    final totalScore = _responses.reduce((a, b) => a + b);

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.primaryIndigo.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.primaryIndigo.withValues(alpha: 0.3)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Total Score:',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '$totalScore / 27',
                style: const TextStyle(
                  color: AppTheme.primaryIndigo,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: _submitting ? null : _submitAssessment,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryIndigo,
            disabledBackgroundColor: Colors.grey[700],
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: _submitting
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : const Icon(Icons.check_circle, size: 20),
          label: Text(
            _submitting ? 'Submitting...' : 'Submit Assessment',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
        ),
      ],
    );
  }

  Widget _buildHistorySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Assessment History',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        ..._assessmentHistory.reversed.map((assessment) {
          final score = assessment['score'] as int;
          final severity = assessment['severity'] ?? 'unknown';
          final date = DateTime.tryParse(assessment['assessment_date'] ?? '');
          final isBaseline = assessment['is_baseline'] == 1 || assessment['is_baseline'] == true;

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.cardDark,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _getSeverityColor(severity).withValues(alpha: 0.3),
                width: 1.5,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Score: $score',
                          style: TextStyle(
                            color: _getSeverityColor(severity),
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (isBaseline) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.blue.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'Baseline',
                              style: TextStyle(
                                color: Colors.blue,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      severity.replaceAll('_', ' ').toUpperCase(),
                      style: TextStyle(
                        color: _getSeverityColor(severity),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                if (date != null)
                  Text(
                    DateFormat('MMM dd, yyyy').format(date),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.5),
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          );
        }),
      ],
    );
  }
}
