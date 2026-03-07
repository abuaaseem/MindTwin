import 'package:flutter/material.dart';
import 'dart:async';
import '../../widgets/risk_pulse_card.dart';
import '../../services/database_service.dart';
import '../../models/patient.dart';

class PatientsTab extends StatefulWidget {
  const PatientsTab({Key? key}) : super(key: key);

  @override
  State<PatientsTab> createState() => _PatientsTabState();
}

class _PatientsTabState extends State<PatientsTab> {
  final DatabaseService _dbService = DatabaseService();
  String _searchQuery = '';
  List<Patient> _patients = [];
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _loadPatients();
    _refreshTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _loadPatients();
    });
  }

  Future<void> _loadPatients() async {
    final patients = await _dbService.getAllPatients();
    if (!mounted) return;
    setState(() {
      _patients = patients;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Patients'),
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.all(24.0),
            child: TextField(
              onChanged: (value) {
                setState(() {
                  _searchQuery = value.toLowerCase();
                });
              },
              decoration: InputDecoration(
                hintText: 'Search patients...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          // Patient List
          Expanded(
            child: _buildPatientList(),
          ),
        ],
      ),
    );
  }

  Widget _buildPatientList() {
    var patients = List<Patient>.from(_patients);

    if (_searchQuery.isNotEmpty) {
      patients = patients
          .where((p) => p.name.toLowerCase().contains(_searchQuery))
          .toList();
    }

    patients.sort((a, b) => b.currentRiskScore.compareTo(a.currentRiskScore));

    if (patients.isEmpty) {
      return const Center(
        child: Text('No patients found.'),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      itemCount: patients.length,
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: RiskPulseCard(
            patient: patients[index],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }
}
