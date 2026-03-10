import 'package:flutter/material.dart';
import 'dart:async';
import '../../core/theme/app_theme.dart';
import '../../services/backend_api_service.dart';

class RealTimeAlertsCenterScreen extends StatefulWidget {
  const RealTimeAlertsCenterScreen({Key? key}) : super(key: key);

  @override
  State<RealTimeAlertsCenterScreen> createState() =>
      _RealTimeAlertsCenterScreenState();
}

class _RealTimeAlertsCenterScreenState extends State<RealTimeAlertsCenterScreen> {
  final BackendApiService _backendApiService = BackendApiService();

  List<dynamic> _alerts = [];
  bool _isLoading = false;
  bool _isPolling = false;
  Timer? _pollTimer;
  String? _filter = 'all'; // all, critical, high, medium, unacked

  @override
  void initState() {
    super.initState();
    _loadAlerts();
    _startPolling();
  }

  void _startPolling() {
    _isPolling = true;
    // Poll for new alerts every 30 seconds
    _pollTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        _loadAlerts();
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadAlerts() async {
    if (!mounted) return;

    try {
      final alerts = await _backendApiService.getClinicalAlerts('therapist_main');
      if (!mounted) return;

      setState(() {
        _alerts = alerts;
      });
    } catch (e) {
      print('Error loading alerts: $e');
    }
  }

  Future<void> _acknowledgeAlert(String alertId) async {
    try {
      await _backendApiService.acknowledgeAlert(alertId);
      await _loadAlerts();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  List<dynamic> _getFilteredAlerts() {
    if (_filter == 'critical') {
      return _alerts.where((a) => a['severity'] == 'critical').toList();
    } else if (_filter == 'high') {
      return _alerts.where((a) => a['severity'] == 'high').toList();
    } else if (_filter == 'medium') {
      return _alerts.where((a) => a['severity'] == 'medium').toList();
    } else if (_filter == 'unacked') {
      return _alerts.where((a) => a['acknowledged'] == 0).toList();
    }
    return _alerts;
  }

  int _getCriticalCount() =>
      _alerts.where((a) => a['severity'] == 'critical').length;
  int _getHighCount() =>
      _alerts.where((a) => a['severity'] == 'high').length;
  int _getUnackedCount() =>
      _alerts.where((a) => a['acknowledged'] == 0).length;

  @override
  Widget build(BuildContext context) {
    final filtered = _getFilteredAlerts();

    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        backgroundColor: AppTheme.cardDark,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.notifications_active_rounded,
                      color: Colors.red, size: 20),
                ),
                const SizedBox(width: 12),
                const Text('Real-Time Alerts',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Live clinical alerts from patient monitoring',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: Colors.white.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _getUnackedCount() > 0
                      ? Colors.red.withValues(alpha: 0.2)
                      : Colors.green.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${_getUnackedCount()} unacked',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _getUnackedCount() > 0 ? Colors.red : Colors.green,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildStatsBar(),
          _buildFilterBar(),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: Colors.indigo),
                  )
                : filtered.isEmpty
                    ? _buildEmptyState()
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final alert = filtered[index];
                          return _buildAlertCard(alert);
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsBar() {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Critical',
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white.withValues(alpha: 0.5),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_getCriticalCount()}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.red,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'High',
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white.withValues(alpha: 0.5),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_getHighCount()}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.orange,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Total',
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white.withValues(alpha: 0.5),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_alerts.length}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              _isPolling
                  ? Icons.loop_rounded
                  : Icons.refresh_rounded,
              color: Colors.indigo,
              size: 20,
            ),
            onPressed: _loadAlerts,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _buildFilterChip('all', 'All (${_alerts.length})', Colors.indigo),
          const SizedBox(width: 8),
          _buildFilterChip('critical', 'Critical (${_getCriticalCount()})', Colors.red),
          const SizedBox(width: 8),
          _buildFilterChip('high', 'High (${_getHighCount()})', Colors.orange),
          const SizedBox(width: 8),
          _buildFilterChip('unacked', 'Unacked (${_getUnackedCount()})', Colors.yellow[700]!),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String value, String label, Color color) {
    final isSelected = _filter == value;
    return GestureDetector(
      onTap: () => setState(() => _filter = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? color.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.05),
          border: Border.all(
            color: isSelected ? color : Colors.white.withValues(alpha: 0.1),
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected ? color : Colors.white.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            _filter == 'all'
                ? Icons.check_circle_outline_rounded
                : Icons.filter_list_off_rounded,
            color: Colors.green,
            size: 48,
          ),
          const SizedBox(height: 16),
          Text(
            _filter == 'all'
                ? 'No alerts'
                : 'No alerts matching filter',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Real-time monitoring is active',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlertCard(dynamic alert) {
    final severity = alert['severity'] ?? 'medium';
    final type = alert['alert_type'] ?? 'unknown';
    final triggeredValue = alert['triggered_value'] != null
        ? alert['triggered_value'].toString()
        : 'N/A';
    final threshold =
        alert['threshold'] != null ? alert['threshold'].toString() : 'N/A';
    final patientId = alert['patient_id'] ?? 'Unknown';
    final isAcknowledged = alert['acknowledged'] == 1;
    final createdAt = alert['created_at'] ?? '';

    Color severityColor;
    IconData severityIcon;
    switch (severity) {
      case 'critical':
        severityColor = Colors.red;
        severityIcon = Icons.warning_rounded;
        break;
      case 'high':
        severityColor = Colors.orange;
        severityIcon = Icons.notification_important_rounded;
        break;
      case 'medium':
        severityColor = Colors.yellow[700]!;
        severityIcon = Icons.info_rounded;
        break;
      default:
        severityColor = Colors.blue;
        severityIcon = Icons.check_circle_rounded;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: severityColor.withValues(alpha: 0.3)),
        boxShadow: [
          if (severity == 'critical')
            BoxShadow(
              color: Colors.red.withValues(alpha: 0.2),
              blurRadius: 8,
              spreadRadius: 0,
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: severityColor.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(severityIcon, color: severityColor, size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _getAlertTitle(type),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Patient ID: $patientId',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.5),
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isAcknowledged)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'NEW',
                    style: TextStyle(
                      fontSize: 8,
                      fontWeight: FontWeight.w700,
                      color: Colors.red,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Triggered Value',
                        style: TextStyle(
                          fontSize: 9,
                          color: Colors.white.withValues(alpha: 0.5),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        triggeredValue,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  height: 30,
                  width: 1,
                  color: Colors.white.withValues(alpha: 0.1),
                ),
                Expanded(
                  child: Center(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Threshold',
                          style: TextStyle(
                            fontSize: 9,
                            color: Colors.white.withValues(alpha: 0.5),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Exceeded by $threshold',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: severityColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  height: 30,
                  width: 1,
                  color: Colors.white.withValues(alpha: 0.1),
                ),
                Expanded(
                  child: Center(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Severity',
                          style: TextStyle(
                            fontSize: 9,
                            color: Colors.white.withValues(alpha: 0.5),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          severity.toUpperCase(),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: severityColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Alert: ${_getAlertDescription(type)}',
            style: TextStyle(
              fontSize: 10,
              color: Colors.white.withValues(alpha: 0.6),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                createdAt,
                style: TextStyle(
                  fontSize: 9,
                  color: Colors.white.withValues(alpha: 0.4),
                ),
              ),
              if (!isAcknowledged)
                ElevatedButton.icon(
                  onPressed: () =>
                      _acknowledgeAlert(alert['id'].toString()),
                  icon: const Icon(Icons.check_rounded, size: 14),
                  label: const Text('Acknowledge'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.indigo,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    '✓ Acknowledged',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Colors.green,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _getAlertTitle(String type) {
    final titles = {
      'low_mood': 'Low Mood Alert',
      'high_anxiety': 'High Anxiety Alert',
      'poor_sleep': 'Sleep Disturbance Alert',
      'elevated_hr': 'Elevated Heart Rate Alert',
      'severe_phq9': 'Severe Depression Alert',
      'missed_appointments': 'Engagement Drop Alert',
      'high_dropout_risk': 'Dropout Risk Alert',
    };
    return titles[type] ?? 'Clinical Alert';
  }

  String _getAlertDescription(String type) {
    final descriptions = {
      'low_mood': 'Patient reported mood below clinical threshold',
      'high_anxiety': 'Patient anxiety levels exceed normal range',
      'poor_sleep': 'Sleep duration or quality significantly impaired',
      'elevated_hr': 'Heart rate elevated above resting baseline',
      'severe_phq9': 'PHQ-9 score indicates severe depression',
      'missed_appointments': 'Patient missing scheduled check-ins',
      'high_dropout_risk': 'Dropout risk score exceeds safety threshold',
    };
    return descriptions[type] ?? 'Clinical threshold exceeded';
  }
}
