import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:async';
import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/app_theme.dart';
import '../../models/crisis_alert.dart';
import '../../models/daily_log.dart';
import '../../models/intervention.dart';
import '../../models/patient.dart';
import '../../services/auth_service.dart';
import '../../services/advanced_clinical_ai_service.dart';
import '../../services/backend_api_service.dart';
import '../../services/database_service.dart';
import '../../services/wearable_ble_service.dart';
import '../../services/universal_watch_health_service.dart';
import '../../services/ml_sentiment_service.dart';
import '../../services/ml_anomaly_service.dart';
import '../../services/ml_risk_service.dart';

class DailyCheckInScreen extends StatefulWidget {
  const DailyCheckInScreen({Key? key}) : super(key: key);

  @override
  State<DailyCheckInScreen> createState() => _DailyCheckInScreenState();
}

class _DailyCheckInScreenState extends State<DailyCheckInScreen> with SingleTickerProviderStateMixin {
  late final AuthService _authService;
  late final DatabaseService _dbService;
  late final AdvancedClinicalAIService _advancedAIService;
  late final BackendApiService _backendApiService;
  late final WearableBleService _wearableBleService;
  late final UniversalWatchHealthService _universalWatchHealthService;
  StreamSubscription<WearableConnectionState>? _wearableStateSubscription;
  StreamSubscription<WearableMetrics>? _wearableMetricsSubscription;
  Timer? _platformHealthSyncTimer;
  late AnimationController _pulseController;
  
  double _moodScore = 5.0;
  double _sleepHours = 7.0;
  double _anxietyLevel = 5.0;
  double _energyLevel = 5.0;
  double _heartRate = 50.0;
  double _activityLevel = 0.0;
  double _screenTimeHours = 0.0;
  int _footSteps = 0;
  String _notes = '';
  bool _isSubmitting = false;
  bool _wearableConnected = false;
  bool _hasSubmittedAssessment = false;
  bool _isWearableBusy = false;
  String _wearableStatusMessage = 'Watch not connected';
  bool _platformWatchSyncEnabled = false;
  DateTime? _lastPlatformHealthAt;
  WearableMetrics? _lastWearableMetrics;
  bool? _lastCloudSyncOk;
  String? _successMessage;
  String? _cloudSyncMessage;
  AdvancedClinicalAnalysis? _advancedAnalysis;
  SentimentResult? _latestNoteSentiment;
  AnomalyResult? _latestAnomaly;
  RiskPrediction? _latestRiskPrediction;
  DateTime? _latestMlUpdatedAt;
  
  // Real-time calculated metrics
  double get _calculatedRiskScore {
    final anxietyWeight = _anxietyLevel / 10.0;
    final moodWeight = (10.0 - _moodScore) / 10.0;
    final sleepWeight = _sleepHours < 6 ? (6 - _sleepHours) / 6 : 0.0;
    final energyWeight = (10.0 - _energyLevel) / 10.0;
    final activityWeight = (10.0 - _activityLevel) / 10.0;
    final screenWeight = (_screenTimeHours / 10.0).clamp(0.0, 1.0);
    final heartRateWeight = ((_heartRate - 60.0) / 70.0).clamp(0.0, 1.0);
    
    return ((anxietyWeight * 0.26 +
                moodWeight * 0.22 +
                sleepWeight * 0.17 +
                energyWeight * 0.12 +
                activityWeight * 0.10 +
                screenWeight * 0.08 +
                heartRateWeight * 0.05) *
            100)
        .clamp(0.0, 100.0);
  }
  
  double get _wellbeingScore {
    return (100.0 - _calculatedRiskScore).clamp(0.0, 100.0);
  }

  bool get _isClinicalWearableReady {
    if (_wearableConnected) {
      final metrics = _lastWearableMetrics;
      // Require at least live heart-rate stream; remaining metrics can use manual inputs.
      if (metrics != null && metrics.hasHeartRate) {
        final age = DateTime.now().difference(metrics.timestamp).inSeconds;
        if (age <= 60) return true;
      }
    }

    // Fallback: allow platform health sync (Apple Health / Health Connect)
    if (_platformWatchSyncEnabled && _lastPlatformHealthAt != null && _heartRate > 0) {
      final platformAge = DateTime.now().difference(_lastPlatformHealthAt!).inMinutes;
      return platformAge <= 120;
    }

    return false;
  }

  String get _clinicalReadinessMessage {
    if (!_wearableConnected && !_platformWatchSyncEnabled) {
      return 'Connect wearable or enable phone health sync before prediction.';
    }

    if (!_wearableConnected && _platformWatchSyncEnabled) {
      if (_heartRate <= 0) {
        return 'Health sync active. Waiting for watch heart-rate data from phone health store.';
      }
      return 'Using phone health sync (Apple Health / Health Connect).';
    }

    final metrics = _lastWearableMetrics;
    if (metrics == null) {
      return 'Waiting for wearable data packet...';
    }

    final missing = <String>[];
    if (!metrics.hasHeartRate) missing.add('heart rate');
    if (!metrics.hasSleepQuality) missing.add('sleep quality (optional)');
    if (!metrics.hasActivityLevel) missing.add('activity (optional)');
    if (!metrics.hasScreenTime) missing.add('screen time (optional)');

    if (missing.isNotEmpty) {
      if (!metrics.hasHeartRate) {
        return 'Clinical mode blocked: missing heart rate from watch stream.';
      }
      return 'Connected. Using heart-rate stream with manual fallback for missing watch fields.';
    }

    final age = DateTime.now().difference(metrics.timestamp).inSeconds;
    if (age > 30) {
      return 'Wearable data stale. Waiting for fresh packet...';
    }

    return 'Clinical-grade wearable stream ready.';
  }

  @override
  void initState() {
    super.initState();
    _authService = AuthService();
    _dbService = DatabaseService();
    _advancedAIService = AdvancedClinicalAIService();
    _backendApiService = BackendApiService();
    _wearableBleService = WearableBleService();
    _universalWatchHealthService = UniversalWatchHealthService();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _wearableStateSubscription = _wearableBleService.connectionStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _isWearableBusy =
            state == WearableConnectionState.scanning || state == WearableConnectionState.connecting;
        _wearableConnected = state == WearableConnectionState.connected;
        _wearableStatusMessage = state == WearableConnectionState.connected
            ? _clinicalReadinessMessage
            : _wearableStateLabel(state);
        if (!_wearableConnected) {
          _lastWearableMetrics = null;
        }
      });
    });

    _wearableMetricsSubscription = _wearableBleService.metricsStream.listen((metrics) {
      if (!mounted) return;
      setState(() {
        _lastWearableMetrics = metrics;
        _heartRate = metrics.heartRate;
        if (metrics.hasActivityLevel) {
          _activityLevel = metrics.activityLevel;
        }
        if (metrics.hasScreenTime) {
          _screenTimeHours = metrics.screenTimeHours;
        }
        if (metrics.hasSteps) {
          _footSteps = metrics.steps;
        }
        _wearableStatusMessage = _clinicalReadinessMessage;
      });
    });

    _startPlatformHealthSync();
  }

  @override
  void dispose() {
    _wearableStateSubscription?.cancel();
    _wearableMetricsSubscription?.cancel();
    _platformHealthSyncTimer?.cancel();
    _wearableBleService.disconnect();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _startPlatformHealthSync() async {
    _platformHealthSyncTimer?.cancel();

    final granted = await _universalWatchHealthService.requestReadPermissions();
    if (!mounted) return;

    setState(() {
      _platformWatchSyncEnabled = granted;
      if (granted && !_wearableConnected) {
        _wearableStatusMessage = 'Phone health sync enabled. You can use Apple Watch/Health Connect data.';
      }
    });

    if (!granted) return;

    await _syncFromPlatformHealth();
    _platformHealthSyncTimer = Timer.periodic(const Duration(seconds: 20), (_) async {
      await _syncFromPlatformHealth();
    });
  }

  Future<void> _handlePrimaryAssessmentAction() async {
    if (_isSubmitting) return;

    if (_isClinicalWearableReady) {
      await _submitCheckIn();
      return;
    }

    // First try enabling platform health sync so watches synced to phone are supported.
    if (!_platformWatchSyncEnabled) {
      await _startPlatformHealthSync();
      if (!mounted) return;
      if (_platformWatchSyncEnabled) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Health sync enabled. Pulling watch data from phone health store...'),
            backgroundColor: AppTheme.safeGreen,
          ),
        );
      }
    }

    // If still not ready, open BLE watch picker for direct connection.
    if (!_isClinicalWearableReady) {
      await _showDevicePicker();
    }

    if (!mounted) return;
    if (!_isClinicalWearableReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_clinicalReadinessMessage),
          backgroundColor: AppTheme.warningAmber,
        ),
      );
    }
  }

  Future<void> _syncFromPlatformHealth() async {
    if (!_platformWatchSyncEnabled) return;
    final snapshot = await _universalWatchHealthService.fetchLatest();
    if (!mounted || snapshot == null) return;

    // Keep BLE stream priority while connected with live metrics.
    final bleHasFreshHr = _wearableConnected &&
        (_lastWearableMetrics?.hasHeartRate ?? false) &&
        DateTime.now().difference(_lastWearableMetrics!.timestamp).inSeconds <= 60;

    setState(() {
      _lastPlatformHealthAt = snapshot.timestamp;
      if (!bleHasFreshHr) {
        _heartRate = snapshot.heartRate;
      }
      if (snapshot.steps > 0) {
        _footSteps = snapshot.steps;
        _activityLevel = snapshot.activityLevel;
      }
      if (snapshot.sleepHours > 0) {
        _sleepHours = snapshot.sleepHours.clamp(0.0, 12.0);
      }

      if (!_wearableConnected) {
        _wearableStatusMessage =
            'Connected via phone health sync (${snapshot.source})';
      }
    });
  }

  String _wearableStateLabel(WearableConnectionState state) {
    switch (state) {
      case WearableConnectionState.scanning:
        return 'Scanning for wearable...';
      case WearableConnectionState.connecting:
        return 'Connecting to wearable...';
      case WearableConnectionState.connected:
        return 'Connected: live watch data streaming';
      case WearableConnectionState.error:
        return 'Connection failed. Check Bluetooth and device permissions.';
      case WearableConnectionState.disconnected:
        return 'Watch not connected';
    }
  }

  Future<void> _toggleWearableConnection(bool connect) async {
    if (connect) {
      await _showDevicePicker();
      return;
    }

    await _wearableBleService.disconnect();
  }

  Future<void> _showDevicePicker() async {
    if (kIsWeb) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bluetooth watch connection is supported on Android/iOS app builds.'),
          backgroundColor: AppTheme.warningAmber,
        ),
      );
      return;
    }

    setState(() {
      _isWearableBusy = true;
      _wearableStatusMessage = 'Scanning for wearable...';
    });

    final devices = await _wearableBleService.scanForDevices(timeoutSeconds: 10);

    if (!mounted) return;

    setState(() {
      _isWearableBusy = false;
      _wearableStatusMessage = devices.isEmpty
          ? 'No BLE watch found nearby'
          : 'Select a device to connect';
    });

    if (devices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No watch found. Turn on watch Bluetooth and retry.'),
          backgroundColor: AppTheme.warningAmber,
        ),
      );
      return;
    }

    final selectedId = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppTheme.cardDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select Wearable Device',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 320,
                  child: ListView.separated(
                    itemCount: devices.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final d = devices[index];
                      return ListTile(
                        leading: const Icon(Icons.watch),
                        title: Text(d.name),
                        subtitle: Text('Signal: ${d.rssi} dBm'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.pop(context, d.id),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (selectedId == null) return;

    setState(() {
      _isWearableBusy = true;
      _wearableStatusMessage = 'Connecting to selected device...';
    });

    final ok = await _wearableBleService.connectToDevice(selectedId);

    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to connect selected watch. Please try again.'),
          backgroundColor: AppTheme.riskRed,
        ),
      );
    }
  }

  Future<void> _refreshAdvancedAnalysis() async {
    final userId = _authService.currentUserId ?? 'demo-user';
    final log = DailyLog(
      id: 'preview',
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

    final analysis = await _advancedAIService.analyze(
      patientId: userId,
      log: log,
      wearable: WearableSignalInput(
        heartRate: _heartRate,
        sleepQuality: _sleepHours.clamp(0.0, 10.0),
        activityLevel: _activityLevel,
        screenTimeHours: _screenTimeHours,
      ),
    );

    if (!mounted) return;
    setState(() {
      _advancedAnalysis = analysis;
    });
  }

  @override
  Widget build(BuildContext context) {
    final displayedRisk = _hasSubmittedAssessment
      ? (_advancedAnalysis?.crisisPrediction.riskScore100 ?? _calculatedRiskScore)
      : null;
    final riskLevel = _hasSubmittedAssessment
      ? (_advancedAnalysis?.crisisPrediction.state ?? _getRiskLevel(_calculatedRiskScore))
      : 'Pending Prediction';
    final riskColor = displayedRisk == null ? Colors.white54 : _getRiskColor(displayedRisk);
    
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
                    color: AppTheme.safeGreen.withValues(alpha: 0.5),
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
                  color: Colors.white.withValues(alpha: 0.6),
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
                    riskColor.withValues(alpha: 0.1),
                    AppTheme.cardDark,
                  ],
                ),
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.1),
                    width: 1,
                  ),
                ),
              ),
              child: Column(
                children: [
                  Text(
                    'REAL-TIME ANALYSIS',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.5),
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
                                color: riskColor.withValues(alpha: 0.3 - (_pulseController.value * 0.2)),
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
                              riskColor.withValues(alpha: 0.3),
                              riskColor.withValues(alpha: 0.1),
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
                                displayedRisk == null ? '--' : '${displayedRisk.toInt()}%',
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
                                  color: Colors.white.withValues(alpha: 0.6),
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
                      color: riskColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: riskColor.withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          displayedRisk == null ? Icons.pending : _getRiskIcon(displayedRisk),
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
                  const SizedBox(height: 16),
                  _buildMlPipelinePanel(),
                ],
              ),
            ),

            // Success message
            if (_successMessage != null)
              Container(
                margin: const EdgeInsets.all(20),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.safeGreen.withValues(alpha: 0.15),
                  border: Border.all(color: AppTheme.safeGreen.withValues(alpha: 0.5)),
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

            if (_cloudSyncMessage != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: (_lastCloudSyncOk == true
                          ? AppTheme.safeGreen
                          : AppTheme.warningAmber)
                      .withValues(alpha: 0.12),
                  border: Border.all(
                    color: (_lastCloudSyncOk == true
                            ? AppTheme.safeGreen
                            : AppTheme.warningAmber)
                        .withValues(alpha: 0.4),
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      _lastCloudSyncOk == true ? Icons.cloud_done : Icons.cloud_off,
                      color: _lastCloudSyncOk == true
                          ? AppTheme.safeGreen
                          : AppTheme.warningAmber,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _cloudSyncMessage!,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.85),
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
                      color: Colors.white.withValues(alpha: 0.5),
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
                    onChanged: (val) {
                      setState(() => _moodScore = val);
                      _refreshAdvancedAnalysis();
                    },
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
                    onChanged: (val) {
                      setState(() => _sleepHours = val);
                      _refreshAdvancedAnalysis();
                    },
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
                    onChanged: (val) {
                      setState(() => _anxietyLevel = val);
                      _refreshAdvancedAnalysis();
                    },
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
                    onChanged: (val) {
                      setState(() => _energyLevel = val);
                      _refreshAdvancedAnalysis();
                    },
                    min: 0,
                    max: 10,
                    label: _getEnergyLabel(_energyLevel),
                    valueDisplay: _energyLevel.toStringAsFixed(1),
                    color: _getEnergyColor(_energyLevel),
                  ),
                  const SizedBox(height: 24),

                  _buildSubmitAssessmentButton(),
                  const SizedBox(height: 16),

                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppTheme.cardDark,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.watch, color: AppTheme.accentCyan, size: 20),
                            const SizedBox(width: 8),
                            const Text(
                              'Wearable Sensor Feed',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                            ),
                            const Spacer(),
                            Switch(
                              value: _wearableConnected,
                              onChanged: _isWearableBusy ? null : _toggleWearableConnection,
                            ),
                          ],
                        ),
                        Text(
                          _wearableStatusMessage,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _isWearableBusy
                                ? null
                                : _showDevicePicker,
                            icon: _isWearableBusy
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.bluetooth_searching),
                            label: Text(
                              _wearableConnected ? 'Rescan Device' : 'Scan & Connect Watch',
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _buildProfessionalMetric(
                          icon: Icons.favorite,
                          title: 'Heart Rate (BPM)',
                          subtitle: 'Physiological stress marker from wearable stream',
                          value: _heartRate,
                          onChanged: (val) {
                            setState(() => _heartRate = val);
                          },
                          min: 50,
                          max: 140,
                          label: '${_heartRate.toInt()} bpm',
                          valueDisplay: _heartRate.toInt().toString(),
                          color: _heartRate >= 100 ? AppTheme.riskRed : AppTheme.safeGreen,
                          enabled: !(_wearableConnected && (_lastWearableMetrics?.hasHeartRate ?? false)),
                        ),
                        const SizedBox(height: 12),
                        _buildProfessionalMetric(
                          icon: Icons.directions_walk,
                          title: 'Total Foot Steps',
                          subtitle: 'Step count streamed from wearable device',
                          value: _footSteps.toDouble(),
                          onChanged: (val) {
                            setState(() => _footSteps = val.toInt());
                          },
                          min: 0,
                          max: 25000,
                          label: _footSteps < 5000
                              ? 'Low movement'
                              : (_footSteps < 10000 ? 'Moderate' : 'Great activity'),
                          valueDisplay: _footSteps.toString(),
                          color: _footSteps >= 10000 ? AppTheme.safeGreen : AppTheme.warningAmber,
                          enabled: !(_wearableConnected && (_lastWearableMetrics?.hasSteps ?? false)),
                        ),
                        const SizedBox(height: 12),
                        _buildProfessionalMetric(
                          icon: Icons.directions_walk,
                          title: 'Activity Level',
                          subtitle: 'Daily movement intensity from wearable signals',
                          value: _activityLevel,
                          onChanged: (val) {
                            setState(() => _activityLevel = val);
                          },
                          min: 0,
                          max: 10,
                          label: _activityLevel >= 7 ? 'Active' : (_activityLevel >= 4 ? 'Moderate' : 'Low activity'),
                          valueDisplay: _activityLevel.toStringAsFixed(1),
                          color: _activityLevel >= 6 ? AppTheme.safeGreen : AppTheme.warningAmber,
                          enabled: !(_wearableConnected && (_lastWearableMetrics?.hasActivityLevel ?? false)),
                        ),
                        const SizedBox(height: 12),
                        _buildProfessionalMetric(
                          icon: Icons.phone_iphone,
                          title: 'Screen Time',
                          subtitle: 'Estimated daily screen exposure',
                          value: _screenTimeHours,
                          onChanged: (val) {
                            setState(() => _screenTimeHours = val);
                          },
                          min: 0,
                          max: 12,
                          label: '${_screenTimeHours.toStringAsFixed(1)} hours',
                          valueDisplay: _screenTimeHours.toStringAsFixed(1),
                          color: _screenTimeHours > 7 ? AppTheme.riskRed : AppTheme.primaryIndigo,
                          enabled: !(_wearableConnected && (_lastWearableMetrics?.hasScreenTime ?? false)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_advancedAnalysis != null && _hasSubmittedAssessment)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppTheme.cardDark,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: _getRiskColor(_advancedAnalysis!.crisisPrediction.riskScore100).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Clinical Risk Intelligence',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'AI Risk Score: ${_advancedAnalysis!.crisisPrediction.riskScore100.toStringAsFixed(0)} - ${_advancedAnalysis!.crisisPrediction.state}',
                            style: TextStyle(
                              color: _getRiskColor(_advancedAnalysis!.crisisPrediction.riskScore100),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Recommended intervention: ${_advancedAnalysis!.interventionDecision.title}',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _advancedAnalysis!.interventionDecision.rationale,
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Explainable factors (SHAP-style)',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 8),
                          ..._advancedAnalysis!.explainability.take(3).map(
                                (factor) => Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          factor.factor,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.7),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${factor.contributionPercent.toStringAsFixed(0)}%',
                                        style: const TextStyle(
                                          color: AppTheme.warningAmber,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryIndigo.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'AI Companion',
                                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _advancedAnalysis!.companionResponse.message,
                                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'CBT exercise: ${_advancedAnalysis!.companionResponse.cbtExercise}',
                                  style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 24),

                  // Clinical Notes Section
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppTheme.cardDark,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.1),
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
                            color: Colors.white.withValues(alpha: 0.4),
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          onChanged: (val) {
                            _notes = val;
                          },
                          maxLines: 4,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                          decoration: InputDecoration(
                            hintText: 'Document any significant events, symptoms, or observations...',
                            hintStyle: TextStyle(
                              color: Colors.white.withValues(alpha: 0.3),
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
        color: AppTheme.cardDark.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withValues(alpha: 0.3),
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
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 9,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildMlPipelinePanel() {
    final sentiment = _latestNoteSentiment;
    final anomaly = _latestAnomaly;
    final risk = _latestRiskPrediction;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.psychology_alt, color: AppTheme.primaryIndigo, size: 18),
              const SizedBox(width: 8),
              const Text(
                'ML Pipeline Status',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              Text(
                _latestMlUpdatedAt == null
                    ? 'Pending run'
                    : 'Updated ${_latestMlUpdatedAt!.hour.toString().padLeft(2, '0')}:${_latestMlUpdatedAt!.minute.toString().padLeft(2, '0')}',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '1) Sentiment + NLP  2) Risk Forecast  3) Anomaly Detection',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 12),
          _buildMlRow(
            icon: Icons.chat_bubble_outline,
            title: 'Sentiment Analysis',
            value: sentiment == null
                ? 'Runs on submit from clinical notes'
                : '${sentiment.emotion.toUpperCase()} • Score ${sentiment.score} • ${sentiment.crisisKeywords ? 'crisis keywords' : 'no crisis keywords'}',
            accent: sentiment?.crisisKeywords == true ? AppTheme.riskRed : AppTheme.safeGreen,
          ),
          const SizedBox(height: 8),
          _buildMlRow(
            icon: Icons.trending_up,
            title: 'Risk Prediction (Next 7 Days)',
            value: risk == null
                ? 'Runs after check-in submission'
                : '${risk.riskScore}% ${risk.riskLevel.toUpperCase()} • model ${risk.source} • confidence ${(risk.confidence * 100).toStringAsFixed(0)}%',
            accent: risk == null
                ? AppTheme.warningAmber
                : _getRiskColor(risk.riskScore.toDouble()),
          ),
          if (risk != null) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: risk.prediction7Days
                  .take(7)
                  .toList()
                  .asMap()
                  .entries
                  .map(
                    (entry) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'D${entry.key + 1}: ${entry.value}%',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 8),
          _buildMlRow(
            icon: Icons.warning_amber_rounded,
            title: 'Anomaly Detection',
            value: anomaly == null
                ? 'Runs after check-in submission'
                : anomaly.anomalyDetected
                    ? '${anomaly.severity.toUpperCase()} ${anomaly.anomalyType} • ${anomaly.description}'
                    : 'No anomaly detected in your latest trend',
            accent: anomaly?.anomalyDetected == true ? AppTheme.warningAmber : AppTheme.safeGreen,
          ),
          const SizedBox(height: 8),
          Text(
            'NLP crisis monitoring remains active in Ally chat and alerts your therapist when needed.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.58),
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMlRow({
    required IconData icon,
    required String title,
    required String value,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: 0.78),
                    height: 1.35,
                  ),
                ),
              ],
            ),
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
    bool enabled = true,
  }) {
    final percentage = ((value - min) / (max - min) * 100).clamp(0.0, 100.0);
    
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.1),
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
                  color: color.withValues(alpha: 0.15),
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
                        color: Colors.white.withValues(alpha: 0.4),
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
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: color.withValues(alpha: 0.3),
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
                  color: Colors.white.withValues(alpha: 0.05),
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
                        color.withValues(alpha: 0.6),
                        color,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.3),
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
              overlayColor: color.withValues(alpha: 0.2),
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: (max - min).toInt() * (max > 20 ? 1 : 10),
              onChanged: enabled ? onChanged : null,
            ),
          ),
          
          // Label
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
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
    if (risk < 40) return 'Safe';
    if (risk < 70) return 'Monitor';
    if (risk < 90) return 'High Risk';
    return 'Emergency';
  }
  
  Color _getRiskColor(double risk) {
    if (risk < 40) return AppTheme.safeGreen;
    if (risk < 70) return const Color(0xFFeab308);
    if (risk < 90) return const Color(0xFFf97316);
    return const Color(0xFFef4444);
  }
  
  IconData _getRiskIcon(double risk) {
    if (risk < 40) return Icons.check_circle;
    if (risk < 70) return Icons.info;
    if (risk < 90) return Icons.warning;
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

    if (!_wearableConnected && !_platformWatchSyncEnabled) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Connect wearable device or enable phone health sync before submitting assessment.'),
            backgroundColor: AppTheme.warningAmber,
          ),
        );
      }
      return;
    }

    if (!_isClinicalWearableReady) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_clinicalReadinessMessage),
            backgroundColor: AppTheme.riskRed,
          ),
        );
      }
      return;
    }
    
    setState(() => _isSubmitting = true);

    try {
      final userId = _authService.currentUserId ?? 'demo-user-${DateTime.now().millisecondsSinceEpoch}';
      String resolvedTherapistIdForAnomaly = '';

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

      final wellbeingValue = _wellbeingScore;
      final advanced = await _advancedAIService.analyze(
        patientId: userId,
        log: log,
        wearable: WearableSignalInput(
          heartRate: _heartRate,
          sleepQuality: _sleepHours.clamp(0.0, 10.0),
          activityLevel: _activityLevel,
          screenTimeHours: _screenTimeHours,
        ),
      );

      final effectiveRisk = advanced.crisisPrediction.riskScore100.toInt();
      final effectiveRiskValue = (effectiveRisk / 100).clamp(0.0, 1.0);

      // ML sentiment analysis on clinical notes (non-blocking — awaited here
      // so the result is available for the Firestore write below)
      SentimentResult? noteSentiment;
      if (_notes.trim().isNotEmpty) {
        noteSentiment = await MlSentimentService().analyzeSentiment(
          _notes.trim(),
          patientId: userId,
        );
      }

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
                currentRiskScore: effectiveRiskValue,
                riskScore: effectiveRiskValue,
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
                currentRiskScore: effectiveRiskValue,
                riskScore: effectiveRiskValue,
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

      // Reinforcement-learning style feedback memory uses intervention outcomes over time.
      if (!kIsWeb) {
        try {
          await _dbService.insertIntervention(
            Intervention(
              id: const Uuid().v4(),
              patientId: userId,
              therapistId: 'system',
              type: advanced.interventionDecision.type,
              timestamp: DateTime.now(),
              projectedRiskReduction: (100 - advanced.crisisPrediction.riskScore100) / 100,
              description: advanced.interventionDecision.title,
            ),
          );

          if (advanced.crisisPrediction.triggerTherapistAlert) {
            final currentUser = _authService.getCurrentUser();
            final patientName = (currentUser?['name'] ?? 'Patient').toString();
            final alert = CrisisAlert(
              id: const Uuid().v4(),
              patientId: userId,
              patientName: patientName,
              timestamp: DateTime.now(),
              severity: advanced.crisisPrediction.state == 'Emergency' ? 'critical' : 'high',
              reason:
                  'Crisis prediction ${advanced.crisisPrediction.riskScore100.toStringAsFixed(0)} (${advanced.crisisPrediction.state})',
              status: 'pending',
              notes: advanced.explainability
                  .take(3)
                  .map((e) => '${e.factor} ${e.contributionPercent.toStringAsFixed(0)}%')
                  .join(', '),
            );
            await _dbService.insertCrisisAlert(alert);
            await _backendApiService.createCrisisAlert(userId, alert.toJson());
          }
        } catch (advancedSaveError) {
          print('Advanced save failed: $advancedSaveError');
        }
      }

      // Save to Firestore daily_logs collection so therapist can see real-time data
      try {
        final currentUser = _authService.getCurrentUser();
        final therapistId = currentUser?['therapistId'] as String?;
        // If therapistId not cached, fetch from Firestore
        String? resolvedTherapistId = therapistId;
        if (resolvedTherapistId == null) {
          final userDoc = await FirebaseFirestore.instance
              .collection('users')
              .doc(userId)
              .get();
          resolvedTherapistId = userDoc.data()?['therapistId'] as String?;
        }
        resolvedTherapistIdForAnomaly = resolvedTherapistId ?? '';
        await FirebaseFirestore.instance.collection('daily_logs').add({
          'patientId': userId,
          'therapistId': resolvedTherapistId ?? '',
          'moodScore': _moodScore,
          'sleepHours': _sleepHours,
          'energyLevel': _energyLevel,
          'timestamp': FieldValue.serverTimestamp(),
          'wellbeingScore': _wellbeingScore,
          // Sentiment fields — only present when notes were analysed
          if (noteSentiment != null) ...{
            'sentimentScore':   noteSentiment.score,
            'sentimentEmotion': noteSentiment.emotion,
            'sentimentLabel':   noteSentiment.sentiment,
            'crisisKeywords':   noteSentiment.crisisKeywords,
            'clinicalFlags':    noteSentiment.clinicalFlags,
          },
        });
        // Update the patient's user doc so the therapist dashboard shows
        // the latest sentiment badge without an extra Firestore query.
        if (noteSentiment != null) {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(userId)
              .update({
            'latestSentimentEmotion': noteSentiment.emotion,
            'latestSentimentScore':   noteSentiment.score,
            'latestCrisisKeywords':   noteSentiment.crisisKeywords,
            'latestSentimentLabel':   noteSentiment.sentiment,
          });
        }
      } catch (firestoreError) {
        debugPrint('Firestore daily_logs save failed: $firestoreError');
      }

      // Run anomaly detection after each submitted check-in.
      AnomalyResult anomalyResult = AnomalyResult.none;
      try {
        anomalyResult = await MlAnomalyService().detectAnomaly(userId);
        if (anomalyResult.anomalyDetected) {
          final currentUser = _authService.getCurrentUser();
          await FirebaseFirestore.instance.collection('anomalies').add({
            'patientId': userId,
            'patientName': (currentUser?['name'] ?? 'Patient').toString(),
            'therapistId': resolvedTherapistIdForAnomaly,
            'anomalyType': anomalyResult.anomalyType,
            'severity': anomalyResult.severity,
            'description': anomalyResult.description,
            'recommendation': anomalyResult.recommendation,
            'confidence': anomalyResult.confidence,
            'timestamp': FieldValue.serverTimestamp(),
            'dismissed': false,
          });
        }
      } catch (anomalyError) {
        debugPrint('Anomaly detection failed: $anomalyError');
      }

      RiskPrediction riskPrediction = RiskPrediction.neutral;
      try {
        riskPrediction = await MlRiskService().predictRisk(userId);
      } catch (riskError) {
        debugPrint('Risk prediction failed: $riskError');
      }

      await _backendApiService.addDailyLog(userId, {
        ...log.toJson(),
        'wearable': {
          'heartRate': _heartRate,
          'sleepQuality': _sleepHours,
          'activityLevel': _activityLevel,
          'screenTimeHours': _screenTimeHours,
          'steps': _footSteps,
        },
        'crisisPrediction': {
          'score': advanced.crisisPrediction.riskScore100,
          'state': advanced.crisisPrediction.state,
        },
        'explainability': advanced.explainability
            .map((factor) => {
                  'factor': factor.factor,
                  'contributionPercent': factor.contributionPercent,
                })
            .toList(),
      });

      final currentUser = _authService.getCurrentUser();
      final prefs = await SharedPreferences.getInstance();
      final hipaaSharing = prefs.getBool('privacy_${userId}_hipaa') ?? true;
      final federatedResearch = prefs.getBool('privacy_${userId}_federated') ?? false;
      final anonymousSharing = prefs.getBool('privacy_${userId}_anonymous') ?? true;
      final thirdPartyAnalytics = prefs.getBool('privacy_${userId}_analytics') ?? false;

      final assessmentSnapshot = {
        'riskScore': advanced.crisisPrediction.riskScore100,
        'riskState': advanced.crisisPrediction.state,
        'wellbeingScore': _wellbeingScore,
        'moodScore': _moodScore,
        'sleepHours': _sleepHours,
        'anxietyLevel': _anxietyLevel,
        'energyLevel': _energyLevel,
        'heartRate': _heartRate,
        'activityLevel': _activityLevel,
        'screenTimeHours': _screenTimeHours,
        'steps': _footSteps,
        'notes': _notes,
        'updatedAt': DateTime.now().toIso8601String(),
      };
      await prefs.setString(
        'last_assessment_$userId',
        jsonEncode(assessmentSnapshot),
      );

        final cloudSynced = hipaaSharing
          ? await _backendApiService.submitSharedCheckin({
            'patientExternalId': userId,
            'patientName': anonymousSharing
              ? 'Anonymous-${userId.substring(0, userId.length > 6 ? 6 : userId.length)}'
              : (currentUser?['name'] ?? 'Patient').toString(),
            'patientEmail': anonymousSharing
              ? ''
              : (currentUser?['email'] ?? '').toString(),
            'moodScore': _moodScore,
            'sleepHours': _sleepHours,
            'anxietyLevel': _anxietyLevel,
            'energyLevel': _energyLevel,
            'heartRate': _heartRate,
            'activityLevel': _activityLevel,
            'screenTimeHours': _screenTimeHours,
            'steps': _footSteps,
            'riskScore': advanced.crisisPrediction.riskScore100,
            'riskState': advanced.crisisPrediction.state,
            'wellbeingScore': _wellbeingScore,
            'notes': anonymousSharing ? '' : _notes,
            'interventionTitle': advanced.interventionDecision.title,
            'companionMessage': advanced.companionResponse.message,
            'explainability': federatedResearch
              ? advanced.explainability
                .map((f) => {
                  'factor': f.factor,
                  'contributionPercent': f.contributionPercent,
                  })
                .toList()
              : const [],
            'sourcePlatform': thirdPartyAnalytics
              ? (kIsWeb ? 'web' : 'mobile')
              : 'private_mode',
          })
          : false;

      if (mounted) {
        setState(() {
          _advancedAnalysis = advanced;
          _latestNoteSentiment = noteSentiment;
          _latestAnomaly = anomalyResult;
          _latestRiskPrediction = riskPrediction;
          _latestMlUpdatedAt = DateTime.now();
          _hasSubmittedAssessment = true;
          _successMessage = kIsWeb 
              ? 'Assessment completed! Clinical State: ${advanced.crisisPrediction.state} ($effectiveRisk%) [Web Demo Mode]'
              : 'Assessment submitted. Clinical State: ${advanced.crisisPrediction.state} ($effectiveRisk%)';
          _lastCloudSyncOk = cloudSynced;
          _cloudSyncMessage = cloudSynced
              ? 'Cloud sync successful: therapist dashboard can see this check-in (Clinic: ${_backendApiService.clinicCode}).'
              : (!hipaaSharing
                ? 'Cloud sync disabled by your Privacy settings (HIPAA-Compliant Sharing is OFF).'
                : _backendApiService.isConfigured
                  ? 'Cloud sync failed. Check backend/server availability.'
                : 'Cloud sync disabled. Set MINDTWIN_API_BASE_URL for cross-device therapist visibility.');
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
        // If ML analysis found crisis keywords in the notes, prompt the
        // patient to notify their therapist immediately.
        if (noteSentiment?.crisisKeywords == true && mounted) {
          await _showCrisisKeywordDialog(userId);
        }

        if (anomalyResult.anomalyDetected && anomalyResult.severity == 'high' && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('We noticed an unusual pattern in your wellbeing. Your therapist has been notified. 💙'),
              backgroundColor: AppTheme.warningAmber,
              duration: Duration(seconds: 6),
            ),
          );
        }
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

  /// Shows a crisis-intervention dialog when ML detects concerning keywords
  /// in the patient's clinical notes, and optionally creates a crisis alert.
  Future<void> _showCrisisKeywordDialog(String userId) async {
    if (!mounted) return;
    final alertTherapist = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardDark,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 26),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                "We're here for you",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: const Text(
          'I noticed something concerning in what you shared.\n\n'
          'Would you like me to alert your therapist? 🆘\n\n'
          "You're not alone — help is available.",
          style: TextStyle(fontSize: 14, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("No, I'm okay"),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.riskRed,
            ),
            icon: const Icon(Icons.emergency, size: 18),
            label: const Text('Alert My Therapist'),
          ),
        ],
      ),
    );

    if (alertTherapist == true && mounted) {
      try {
        final currentUser = _authService.getCurrentUser();
        final patientName = (currentUser?['name'] as String?) ?? 'Patient';
        final alert = CrisisAlert(
          id: const Uuid().v4(),
          patientId: userId,
          patientName: patientName,
          timestamp: DateTime.now(),
          severity: 'high',
          reason: 'Crisis keywords detected in patient clinical notes',
          status: 'pending',
        );
        await _dbService.insertCrisisAlert(alert);
        await _backendApiService.createCrisisAlert(userId, alert.toJson());
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  'Your therapist has been alerted. Help is on the way. 💙'),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 4),
            ),
          );
        }
      } catch (e) {
        debugPrint('Crisis alert from sentiment: $e');
      }
    }
  }

  Widget _buildSubmitAssessmentButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: _isSubmitting ? null : _handlePrimaryAssessmentAction,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.primaryIndigo,
          disabledBackgroundColor: AppTheme.primaryIndigo.withValues(alpha: 0.5),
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
                children: [
                  const Icon(Icons.save, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    _isClinicalWearableReady
                        ? 'Submit Assessment Parameters'
                        : (_wearableConnected || _platformWatchSyncEnabled)
                        ? (_isClinicalWearableReady
                            ? 'Submit Assessment Parameters'
                            : 'Tap To Connect Watch / Sync Health')
                        : 'Connect Watch / Enable Health Sync',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
