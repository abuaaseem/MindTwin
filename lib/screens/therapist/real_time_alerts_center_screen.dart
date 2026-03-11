import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import '../../core/theme/app_theme.dart';

class RealTimeAlertsCenterScreen extends StatefulWidget {
  const RealTimeAlertsCenterScreen({Key? key}) : super(key: key);

  @override
  State<RealTimeAlertsCenterScreen> createState() =>
      _RealTimeAlertsCenterScreenState();
}

class _RealTimeAlertsCenterScreenState extends State<RealTimeAlertsCenterScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  String? _filter = 'all';
  final Set<String> _notifiedCriticalIds = <String>{};
  bool _flashOn = true;
  Timer? _flashTimer;

  static const String _crisisCollection = 'crisis_events';
  static const String _anomalyCollection = 'anomalies';

  @override
  void initState() {
    super.initState();
    _flashTimer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (mounted) {
        setState(() {
          _flashOn = !_flashOn;
        });
      }
    });
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _crisisStream() {
    final therapistId = FirebaseAuth.instance.currentUser?.uid ?? '';
    return _firestore
        .collection('crisis_events')
        .where('therapistId', isEqualTo: therapistId)
        .orderBy('timestamp', descending: true)
        .limit(100)
        .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _anomalyStream() {
    final therapistId = FirebaseAuth.instance.currentUser?.uid ?? '';
    return _firestore
        .collection('anomalies')
        .where('therapistId', isEqualTo: therapistId)
        .orderBy('timestamp', descending: true)
        .limit(100)
        .snapshots();
  }

  List<_AlertItem> _mergeAlerts(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> crisisDocs,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> anomalyDocs,
  ) {
    final merged = <_AlertItem>[
      ...crisisDocs.map((doc) => _AlertItem(
            id: doc.id,
            collection: _crisisCollection,
            data: doc.data(),
            timestamp: doc.data()['timestamp'] as Timestamp?,
          )),
      ...anomalyDocs.map((doc) => _AlertItem(
            id: doc.id,
            collection: _anomalyCollection,
            data: doc.data(),
            timestamp: doc.data()['timestamp'] as Timestamp?,
          )),
    ];

    merged.sort((a, b) {
      final aMs = a.timestamp?.millisecondsSinceEpoch ?? 0;
      final bMs = b.timestamp?.millisecondsSinceEpoch ?? 0;
      return bMs.compareTo(aMs);
    });

    return merged;
  }

  List<_AlertItem> _applyFilter(List<_AlertItem> docs) {
    final visible = docs.where((d) => (d.data['dismissed'] as bool?) != true).toList();
    if (_filter == 'crisis') {
      return visible.where((d) => d.collection == _crisisCollection).toList();
    }
    if (_filter == 'anomaly') {
      return visible.where((d) => d.collection == _anomalyCollection).toList();
    }
    if (_filter == 'high') {
      return visible.where((d) => (d.data['severity'] ?? '') == 'high').toList();
    }
    if (_filter == 'medium') {
      return visible.where((d) => (d.data['severity'] ?? '') == 'medium').toList();
    }
    if (_filter == 'low') {
      return visible.where((d) => (d.data['severity'] ?? '') == 'low').toList();
    }
    return visible;
  }

  Future<void> _dismissAlert(String collection, String docId) async {
    await _firestore.collection(collection).doc(docId).update({
      'dismissed': true,
      'dismissedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _acknowledgeCrisis(String docId) async {
    await _firestore.collection('crisis_events').doc(docId).update({
      'acknowledged': true,
      'acknowledgedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _callPatientNow(Map<String, dynamic> event) async {
    if (!mounted) return;
    final patientName = (event['patientName'] ?? event['patientId'] ?? 'Patient').toString();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Calling $patientName now...'),
        backgroundColor: AppTheme.riskRed,
      ),
    );
  }

  Future<void> _sendSafetyMessage(Map<String, dynamic> event) async {
    final therapistId = FirebaseAuth.instance.currentUser?.uid ?? 'therapist';
    final patientId = (event['patientId'] ?? '').toString();
    if (patientId.isEmpty) return;
    await _firestore.collection('messages').add({
      'senderId': therapistId,
      'receiverId': patientId,
      'body': 'I am here with you right now. You are not alone. Let us connect and stay safe together.',
      'timestamp': FieldValue.serverTimestamp(),
      'status': 'sent',
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Safety message sent to patient.'),
        backgroundColor: AppTheme.primaryIndigo,
      ),
    );
  }

  void _notifyCriticalEvents(List<_AlertItem> docs) {
    for (final doc in docs) {
      if (doc.collection != _crisisCollection) continue;
      final data = doc.data;
      final isCritical = (data['severity'] ?? '').toString().toLowerCase() == 'critical';
      final acknowledged = (data['acknowledged'] as bool?) ?? false;
      if (isCritical && !acknowledged && !_notifiedCriticalIds.contains(doc.id)) {
        _notifiedCriticalIds.add(doc.id);
        SystemSound.play(SystemSoundType.alert);
      }
    }
  }

  String _timeAgo(Timestamp? ts) {
    if (ts == null) return 'just now';
    final diff = DateTime.now().difference(ts.toDate());
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} minutes ago';
    if (diff.inHours < 24) return '${diff.inHours} hours ago';
    return '${diff.inDays} days ago';
  }

  Color _severityColor(String severity) {
    switch (severity) {
      case 'high':
        return Colors.red;
      case 'medium':
        return Colors.amber;
      case 'low':
        return Colors.green;
      default:
        return Colors.blueGrey;
    }
  }

  String _severityEmoji(String severity) {
    switch (severity) {
      case 'high':
        return '🔴 HIGH';
      case 'medium':
        return '🟡 MEDIUM';
      case 'low':
        return '🟢 LOW';
      default:
        return 'ℹ️';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        backgroundColor: AppTheme.cardDark,
        elevation: 0,
        title: const Text('Real-Time ML Alerts'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _crisisStream(),
        builder: (context, crisisSnapshot) {
          if (crisisSnapshot.hasError) {
            return Center(
              child: Text(
                'Failed to load crisis alerts: ${crisisSnapshot.error}',
                style: const TextStyle(color: Colors.white70),
              ),
            );
          }
          if (!crisisSnapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryIndigo),
            );
          }

          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _anomalyStream(),
            builder: (context, anomalySnapshot) {
              if (anomalySnapshot.hasError) {
                return Center(
                  child: Text(
                    'Failed to load anomaly alerts: ${anomalySnapshot.error}',
                    style: const TextStyle(color: Colors.white70),
                  ),
                );
              }
              if (!anomalySnapshot.hasData) {
                return const Center(
                  child: CircularProgressIndicator(color: AppTheme.primaryIndigo),
                );
              }

              final merged = _mergeAlerts(
                crisisSnapshot.data!.docs,
                anomalySnapshot.data!.docs,
              );
              _notifyCriticalEvents(merged);

              final allDocs = merged
                  .where((d) => (d.data['dismissed'] as bool?) != true)
                  .toList();
              final docs = _applyFilter(allDocs);

              final highCount = allDocs.where((d) => (d.data['severity'] ?? '') == 'high').length;
              final mediumCount = allDocs.where((d) => (d.data['severity'] ?? '') == 'medium').length;
              final lowCount = allDocs.where((d) => (d.data['severity'] ?? '') == 'low').length;
              final crisisCount = allDocs.where((d) => d.collection == _crisisCollection).length;
              final anomalyCount = allDocs.where((d) => d.collection == _anomalyCollection).length;

              final criticalOpen = allDocs.where((d) {
                if (d.collection != _crisisCollection) return false;
                final data = d.data;
                return (data['severity'] ?? '').toString().toLowerCase() == 'critical' &&
                    ((data['acknowledged'] as bool?) ?? false) == false;
              }).toList();

              return Column(
                children: [
                  if (criticalOpen.isNotEmpty)
                    AnimatedOpacity(
                      opacity: _flashOn ? 1.0 : 0.35,
                      duration: const Duration(milliseconds: 260),
                      child: Container(
                        width: double.infinity,
                        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.2),
                          border: Border.all(color: Colors.red, width: 1.2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '🚨 CRISIS ALERT: ${(criticalOpen.first.data['patientName'] ?? 'Patient')} requires immediate follow-up ${_timeAgo(criticalOpen.first.timestamp)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  _buildStatsBar(total: allDocs.length, high: highCount, medium: mediumCount, low: lowCount),
                  _buildFilterBar(
                    total: allDocs.length,
                    high: highCount,
                    medium: mediumCount,
                    low: lowCount,
                    crisis: crisisCount,
                    anomaly: anomalyCount,
                  ),
                  Expanded(
                    child: docs.isEmpty
                        ? _buildEmptyState()
                        : ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: docs.length,
                            itemBuilder: (context, index) {
                              final item = docs[index];
                              return _buildAlertCard(item);
                            },
                          ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildStatsBar({required int total, required int high, required int medium, required int low}) {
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
                  'High',
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white.withValues(alpha: 0.5),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$high',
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
                  'Medium',
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white.withValues(alpha: 0.5),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$medium',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.amber,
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
                  'Low / Total',
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white.withValues(alpha: 0.5),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$low / $total',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar({
    required int total,
    required int high,
    required int medium,
    required int low,
    required int crisis,
    required int anomaly,
  }) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _buildFilterChip('all', 'All ($total)', Colors.indigo),
          const SizedBox(width: 8),
          _buildFilterChip('crisis', 'Crisis ($crisis)', Colors.deepOrange),
          const SizedBox(width: 8),
          _buildFilterChip('anomaly', 'Anomaly ($anomaly)', Colors.cyan),
          const SizedBox(width: 8),
          _buildFilterChip('high', 'High ($high)', Colors.red),
          const SizedBox(width: 8),
          _buildFilterChip('medium', 'Medium ($medium)', Colors.amber),
          const SizedBox(width: 8),
          _buildFilterChip('low', 'Low ($low)', Colors.green),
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
            _filter == 'all' ? Icons.check_circle_outline_rounded : Icons.filter_list_off_rounded,
            color: Colors.green,
            size: 48,
          ),
          const SizedBox(height: 16),
          Text(
            _filter == 'all' ? 'No ML alerts' : 'No alerts matching filter',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Real-time anomaly + crisis monitoring is active',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlertCard(_AlertItem item) {
    final alert = item.data;
    final isCrisis = item.collection == _crisisCollection;
    final severity = (alert['severity'] ?? 'medium').toString().toLowerCase();
    final type = isCrisis
        ? (alert['triggerLayer'] ?? 'keyword').toString()
        : (alert['anomalyType'] ?? 'combined').toString();
    final patientId = (alert['patientId'] ?? 'Unknown').toString();
    final patientName = (alert['patientName'] ?? patientId).toString();
    final description = isCrisis
        ? (alert['safetyPlan'] ?? alert['message'] ?? 'Crisis event detected').toString()
        : (alert['description'] ?? 'Anomaly detected').toString();
    final backendSource = (alert['source'] ?? (isCrisis ? 'nlp_multilayer' : 'isolation_forest')).toString();
    final confidence = (alert['confidence'] as num?)?.toDouble();
    final acknowledged = (alert['acknowledged'] as bool?) ?? false;
    final severityColor = _severityColor(severity);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: severityColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${isCrisis ? '🆘 CRISIS' : '📈 ANOMALY'} • ${_severityEmoji(severity)}: $patientName - ${_compactDescription(type, description)}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.75),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Patient ID: $patientId',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.55),
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Layer: $type',
                    style: const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ),
                Container(
                  height: 30,
                  width: 1,
                  color: Colors.white.withValues(alpha: 0.1),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      _timeAgo(item.timestamp),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.75),
                      ),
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
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Model: $backendSource',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 10,
                  ),
                ),
              ),
              if (confidence != null)
                Text(
                  'Confidence ${(confidence * 100).toStringAsFixed(0)}%',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (isCrisis) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _callPatientNow(alert),
                    icon: const Icon(Icons.call, size: 14),
                    label: const Text('Call Patient Now'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.riskRed,
                      side: const BorderSide(color: AppTheme.riskRed),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _sendSafetyMessage(alert),
                    icon: const Icon(Icons.message, size: 14),
                    label: const Text('Send Safety Message'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryIndigo.withValues(alpha: 0.2),
                      foregroundColor: AppTheme.primaryIndigo,
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _acknowledgeCrisis(item.id),
                    icon: const Icon(Icons.check_circle_outline, size: 14),
                    label: Text(acknowledged ? 'Acknowledged' : 'Acknowledge Crisis'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: acknowledged
                          ? AppTheme.safeGreen.withValues(alpha: 0.25)
                          : AppTheme.safeGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (severity == 'critical' && !acknowledged)
                        ? null
                        : () => _dismissAlert(item.collection, item.id),
                    icon: const Icon(Icons.close, size: 14),
                    label: const Text('Dismiss'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Recommendation: ${(alert['recommendation'] ?? 'Review patient status').toString()}',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.75),
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _dismissAlert(item.collection, item.id),
                    icon: const Icon(Icons.close, size: 14),
                    label: const Text('Dismiss Anomaly'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _compactDescription(String type, String description) {
    if (type == 'mood_drop' && description.isNotEmpty) return description;
    if (type == 'missed_checkin') return 'Missed 2+ check-ins';
    if (type == 'sleep_change') return 'Sleep pattern changed';
    if (type == 'sentiment_drop') return 'Sentiment dropped to critical';
    if (type == 'activity_drop') return 'Activity level dropped';
    return description;
  }
}

class _AlertItem {
  final String id;
  final String collection;
  final Map<String, dynamic> data;
  final Timestamp? timestamp;

  const _AlertItem({
    required this.id,
    required this.collection,
    required this.data,
    required this.timestamp,
  });
}
