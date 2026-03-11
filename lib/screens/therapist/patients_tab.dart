import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../widgets/risk_pulse_card.dart';
import '../../models/patient.dart';

class PatientsTab extends StatefulWidget {
  const PatientsTab({Key? key}) : super(key: key);

  @override
  State<PatientsTab> createState() => _PatientsTabState();
}

class _PatientsTabState extends State<PatientsTab> {
  String _searchQuery = '';

  @override
  Widget build(BuildContext context) {
    // Always read directly from FirebaseAuth — never from a cached service layer.
    final therapistUid = FirebaseAuth.instance.currentUser?.uid;

    if (therapistUid == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('My Patients')),
        body: const Center(
          child: Text(
            'Not signed in. Please log in as a therapist.',
            style: TextStyle(color: Colors.white70),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Patients'),
        // Show the therapist UID in a subtle subtitle so you can verify it.
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(20),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Your ID: $therapistUid',
              style: const TextStyle(fontSize: 10, color: Colors.white38),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Search bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              onChanged: (v) => setState(() => _searchQuery = v.toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Search patients...',
                prefixIcon: const Icon(Icons.search),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          // Real-time patient list via Firestore snapshot stream
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('users')
                  .where('role', isEqualTo: 'patient')
                  .where('therapistId', isEqualTo: therapistUid)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _buildErrorState(snapshot.error.toString(), therapistUid);
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final docs = snapshot.data?.docs ?? [];
                debugPrint(
                    '[PatientsTab] Stream: ${docs.length} patients for therapistUid=$therapistUid');

                // Build Patient models
                var patients = docs.map((doc) {
                  final data = doc.data();
                  final wellbeing =
                      (data['wellbeingScore'] as num?)?.toDouble() ?? 50.0;
                  final riskScore = (100.0 - wellbeing) / 100.0;
                  return Patient(
                    id: doc.id,
                    name: data['name'] as String? ?? 'Unknown',
                    email: data['email'] as String? ?? '',
                    age: (data['age'] as num?)?.toInt() ?? 0,
                    therapistId: data['therapistId'] as String?,
                    currentRiskScore: riskScore,
                    riskScore: riskScore,
                    wellbeingScore: wellbeing,
                    lastUpdated: DateTime.now().toIso8601String(),
                    createdAt: DateTime.now(),
                    lastCheckIn: DateTime.now(),
                  );
                }).toList();

                // Apply search filter
                if (_searchQuery.isNotEmpty) {
                  patients = patients
                      .where((p) =>
                          p.name.toLowerCase().contains(_searchQuery) ||
                          p.email.toLowerCase().contains(_searchQuery))
                      .toList();
                }

                // Sort highest risk first
                patients.sort(
                    (a, b) => b.currentRiskScore.compareTo(a.currentRiskScore));

                // Build a sentiment lookup map so the itemBuilder can add
                // emotion badges without extra per-patient Firestore queries.
                final sentimentMap = <String, Map<String, dynamic>>{};
                for (final doc in docs) {
                  final d = doc.data();
                  sentimentMap[doc.id] = {
                    'emotion': d['latestSentimentEmotion'] as String?,
                    'score':   (d['latestSentimentScore'] as num?)?.toInt(),
                    'crisis':  d['latestCrisisKeywords']  as bool? ?? false,
                    'label':   d['latestSentimentLabel']  as String?,
                  };
                }

                if (patients.isEmpty) {
                  return _buildEmptyState(therapistUid);
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  itemCount: patients.length,
                  itemBuilder: (context, index) {
                    final patient  = patients[index];
                    final sentiment = sentimentMap[patient.id] ?? {};
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RiskPulseCard(patient: patient),
                          _buildSentimentBadge(sentiment),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(String therapistUid) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.people_outline, size: 56, color: Colors.white38),
            const SizedBox(height: 16),
            const Text(
              'No patients assigned yet',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70),
            ),
            const SizedBox(height: 8),
            const Text(
              'Patients will appear here instantly once they\n'
              'register and select you as their therapist.\n'
              'No refresh needed — this updates automatically.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.white54),
            ),
            const SizedBox(height: 16),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.06),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                children: [
                  const Text('Share this with your patients:',
                      style: TextStyle(fontSize: 11, color: Colors.white38)),
                  const SizedBox(height: 4),
                  SelectableText(
                    therapistUid,
                    style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white60,
                        fontFamily: 'monospace'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Sentiment badge helpers ──────────────────────────────────────────────

  /// Returns a badge strip showing emotion, sentiment score, and crisis alert
  /// beneath each patient card. Returns [SizedBox.shrink] when no sentiment
  /// data has been collected for the patient yet.
  Widget _buildSentimentBadge(Map<String, dynamic> sentiment) {
    final emotion = sentiment['emotion'] as String?;
    final score   = sentiment['score']   as int?;
    final crisis  = sentiment['crisis']  as bool? ?? false;

    // Nothing to show yet
    if (emotion == null && !crisis) return const SizedBox.shrink();

    // Score-based colour: green > 60, yellow 40-60, red < 40
    Color scoreColor = Colors.grey;
    if (score != null) {
      if (score > 60)      scoreColor = const Color(0xFF22c55e);
      else if (score >= 40) scoreColor = const Color(0xFFf59e0b);
      else                  scoreColor = const Color(0xFFef4444);
    }
    final badgeColor = crisis ? const Color(0xFFef4444) : scoreColor;

    return Container(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color:  badgeColor.withOpacity(0.10),
        borderRadius: const BorderRadius.only(
          bottomLeft:  Radius.circular(12),
          bottomRight: Radius.circular(12),
        ),
        border: Border.all(color: badgeColor.withOpacity(0.30)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Left side: crisis warning OR emotion emoji + label
          if (crisis) ...[
            const Icon(Icons.warning_amber_rounded,
                color: Color(0xFFef4444), size: 15),
            const SizedBox(width: 5),
            const Text(
              '⚠️ Crisis Keywords Detected',
              style: TextStyle(
                color: Color(0xFFef4444),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ] else if (emotion != null) ...[
            Text(
              '${_emotionEmoji(emotion)} ${_capitalise(emotion)}',
              style: TextStyle(
                color: scoreColor,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          // Right side: numeric score chip
          if (score != null)
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: badgeColor.withOpacity(0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Score: $score',
                style: TextStyle(
                  color: badgeColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _emotionEmoji(String? emotion) {
    switch (emotion) {
      case 'happy':   return '😊';
      case 'sad':     return '😔';
      case 'anxious': return '😰';
      case 'angry':   return '😡';
      case 'hopeful': return '🌟';
      case 'fearful': return '😨';
      default:        return '💭';
    }
  }

  String _capitalise(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  Widget _buildErrorState(String error, String therapistUid) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: Colors.redAccent),
            const SizedBox(height: 12),
            const Text(
              'Failed to load patients',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.redAccent),
            ),
            const SizedBox(height: 8),
            Text(
              error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Text(
              'therapistUid: $therapistUid',
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

