# MindTwin - AI Digital Twin Mental Health System

![MindTwin Logo](https://img.shields.io/badge/MindTwin-AI%20Digital%20Twin-6366f1?style=for-the-badge&logo=psychology)

**High-fidelity, real-time medical SaaS ecosystem with a personalized digital twin for every patient.**

---

## 🚀 Quick Start

### Prerequisites
- ✅ Node.js 16+ installed
- ✅ Flutter 3.41+ installed
- ✅ Android SDK or iOS toolchain (for mobile builds)

### Start Backend (Auto-runs on VS Code Open)

**Option 1: Automatic (Recommended)**
- Open project in VS Code
- Backend starts automatically ✓

**Option 2: Manual Startup**
```bash
# Via VS Code: Ctrl+Shift+B → "Start MindTwin Backend"
# Or in terminal:
cd C:\mindtwin\backend && node index.js
```

**Option 3: Quick Scripts**
```bash
# Windows Batch
C:\mindtwin\start-backend.bat

# PowerShell
C:\mindtwin\start-backend.ps1
```

📖 **See [BACKEND_STARTUP.md](./BACKEND_STARTUP.md) for detailed guide**

---

### Test the App

**Web (Edge/Chrome) - Fastest**
```bash
flutter run -d edge
```

**Mobile (Android)**
```bash
# Build APK
flutter build apk --release

# Install on connected device
adb install build/app/outputs/flutter-apk/app-release.apk
```

**Windows Desktop**
```bash
flutter run -d windows
```

### Backend Configuration (for mobile on different PC)

1. Launch app → Settings ⚙️ → Backend Configuration
2. Enter your PC IP: `http://<YOUR_PC_IP>:5000`
3. Test connection → Save

---

## ✅ Project Status

### Phase 9 Complete: Therapist Real-Time UI & Backend Auto-Startup

**Therapist Real-Time Dashboards (NEW)**
- ✅ RealTimeAlertsCenterScreen - 30s polling, severity filtering, acknowledge functionality
- ✅ TreatmentReportScreen - 3 report types (comprehensive/progress/wearable), one-click download
- ✅ EngagementReminderStatsScreen - Analytics dashboard with metrics, distributions, recommendations

**Backend Auto-Startup (NEW)**
- ✅ Automatic backend start when VS Code opens
- ✅ Manual backend configuration for web users (Settings → Backend Configuration)
- ✅ Quick start scripts (start-backend.bat, start-backend.ps1)
- ✅ Backend health check endpoint

**Infrastructure**
- ✅ VS Code tasks configured for all operations
- ✅ APK build ready (54.4 MB, release optimized)
- ✅ All compilation errors fixed (0 errors)
- ✅ GitHub commits pushed

### Previously Completed (Phases 1-8)
- ✅ Authentication & role-based routing (patient/therapist)
- ✅ BLE/Wearable integration (mood, anxiety, sleep, HR, steps)
- ✅ Clinical assessments (PHQ-9 with score tracking)
- ✅ Hospital-grade database (6 clinical tables)
- ✅ Real-time services (NotificationService, EngagementReminderService, WearableDataService, PDFReportService)
- ✅ Therapist clinical dashboards (treatment response, clinical alerts, engagement monitoring, intervention recommendations)
- ✅ Patient wearable data tracking screen
- ✅ 15 real-time API endpoints
- ✅ 18 Flutter API methods
- ✅ Dark theme with medical color scheme

---

## 📁 New Files & Features (Phase 9)

### Therapist Real-Time Screens

**1. RealTimeAlertsCenterScreen** (`lib/screens/therapist/real_time_alerts_center_screen.dart`)
- Live clinical alert monitoring with 30-second auto-polling
- Severity-based filtering (All/Critical/High/Medium/Unacked)
- Alert acknowledgment functionality
- Statistics bar (critical count, high count, total count, unacked count)

**2. TreatmentReportScreen** (`lib/screens/therapist/treatment_report_screen.dart`)
- Hospital-grade PDF report generation (3 types)
- Comprehensive Treatment Report - PHQ-9 trajectory, risk factors, recommendations
- Progress Report - Quick patient summary
- Wearable Data Report - 30-day health metrics
- One-click download with success feedback

**3. EngagementReminderStatsScreen** (`lib/screens/therapist/engagement_reminder_stats_screen.dart`)
- Real-time engagement metrics dashboard
- Key metrics: total reminders, avg dropout risk, critical/high patient counts
- Risk distribution visualization with progress bars
- Smart recommendations based on system state

### Backend Configuration (Web Support)

**BackendConfigScreen** (`lib/screens/common/backend_config_screen.dart`)
- Manual backend URL entry for web users
- Auto-detection for mobile/desktop
- Connection testing before saving
- Examples: `http://192.168.1.100:5000`, `http://localhost:5000`, `https://api.mindtwin.app`

### Backend Auto-Startup

**.vscode/tasks.json** - Auto-runs on VS Code open
- `Start MindTwin Backend` - Automatic backend startup
- `Build Flutter APK` - Release APK generation
- `Run Flutter Web` - Web testing
- `Stop Backend` - Clean shutdown

**start-backend.bat** - Windows batch quick-start
**start-backend.ps1** - PowerShell quick-start

### Integration Points

**Patient Auth Screen Updates**
- Settings button (⚙️ icon) in AppBar
- Navigate to BackendConfigScreen for manual configuration

**Therapist Auth Screen Updates**
- Settings button for backend configuration
- Consistent UI across both auth flows

**Therapist Dashboard Updates**
- Alert button (notifications_active_rounded) → RealTimeAlertsCenterScreen
- Reports button (description_rounded) → TreatmentReportScreen with patient selector
- Analytics button (analytics_rounded) → EngagementReminderStatsScreen

**Patient Management Screen**
- Reports button on each patient card for quick access to TreatmentReportScreen

---

## 🎯 Core Objective

Build a comprehensive mental health prediction and intervention system leveraging:
- **AI Digital Twin Engine** - 5-signal behavioral analysis
- **Real-time Risk Scoring** - Predictive mental health monitoring
- **Intervention Simulator** - Evidence-based treatment planning
- **Federated Learning** - Privacy-preserving model training
- **HIPAA-Compliant Architecture** - Enterprise-grade security

---

## 🏗️ Architecture

### Clean Architecture Structure
```
lib/
├── core/
│   └── theme/
│       └── app_theme.dart          # Dark Medical Mode theme
├── models/
│   ├── patient.dart                # Patient data model
│   ├── daily_log.dart              # Daily check-in logs
│   ├── intervention.dart           # Intervention types & logic
│   └── crisis_alert.dart           # SOS alerts
├── services/
│   └── firebase_service.dart       # Real-time Firestore streams
├── widgets/
│   ├── risk_pulse_card.dart        # Animated risk display
│   └── common_widgets.dart         # Reusable components
├── screens/
│   ├── auth/
│   │   └── role_selector_screen.dart
│   ├── patient/
│   │   ├── patient_home_screen.dart
│   │   ├── daily_checkin_screen.dart   # 3 sliders: Mood, Sleep, Energy
│   │   ├── voice_journal_screen.dart   # Audio recording + tone analysis
│   │   ├── my_twin_screen.dart         # 7-day wellbeing chart
│   │   └── ethics_control_screen.dart  # HIPAA controls
│   └── therapist/
│       ├── therapist_dashboard_screen.dart
│       ├── dashboard_tab.dart          # Crisis alerts & overview
│       ├── patients_tab.dart           # Patient list
│       ├── simulator_tab.dart          # 🎯 CENTERPIECE: Intervention simulator
│       └── federated_tab.dart          # Network visualization
└── main.dart
```

---

## 🎨 Design System

### Dark Medical Mode Theme
- **Background**: `#0a0a0f`
- **Card**: `#111118`
- **Primary (Indigo)**: `#6366f1`
- **Risk Red**: `#ef4444`
- **Warning Amber**: `#f59e0b`
- **Safe Green**: `#22c55e`

### Styling
- **Glassmorphism** effects with gradient overlays
- **Material 3** design language
- **Animated transitions** for risk indicators
- **Pulse animations** for critical alerts

---

## 🧠 Digital Twin Engine

### 5-Signal Behavioral Analysis
The AI calculates a **Wellbeing Score** (0-1) by weighting:

1. **Voice Energy** (20%) - Audio tone & pitch analysis
2. **Text Sentiment** (20%) - NLP sentiment scoring
3. **Sleep** (20%) - Optimal range: 7-8 hours
4. **Self-Report** (30%) - Mood + Energy sliders
5. **Passive Behavior** (10%) - App engagement frequency

**Risk Score** = `1.0 - Wellbeing Score`

### Implementation
```dart
// Digital Twin Engine in firebase_service.dart
double calculateWellbeingScore(DailyLog log) {
  final voiceScore = log.voiceEnergy;
  final sentimentScore = (log.textSentiment + 1) / 2;
  final sleepScore = _calculateSleepScore(log.sleepHours);
  final selfReportScore = ((log.moodScore + log.energyLevel) / 2) / 10;
  final behaviorScore = _calculateBehaviorScore(log.appOpenCount);

  return (voiceScore * 0.20) +
         (sentimentScore * 0.20) +
         (sleepScore * 0.20) +
         (selfReportScore * 0.30) +
         (behaviorScore * 0.10);
}
```

---

## 🎯 Key Features

### Patient Mobile Experience
1. **Daily Check-In**
   - 3 sliders: Mood (0-10), Sleep (0-12h), Energy (0-10)
   - Real-time Firestore sync
   - Auto-calculated wellbeing score

2. **Voice Journal**
   - Audio recording with `record` package
   - Tone analysis via Claude API (placeholder)
   - History with energy/sentiment tags

3. **My Digital Twin**
   - 7-day fl_chart line graph
   - AI-generated insights
   - "AI got this wrong" feedback loop

4. **Ethics Control**
   - HIPAA-compliant data sharing toggle
   - Federated research opt-in
   - Data export/deletion rights

5. **SOS Button**
   - Animated red pulse button
   - Writes `crisis_alerts` to Firestore
   - Triggers therapist dashboard notification

### Therapist Command Center
1. **Dashboard**
   - Real-time crisis alerts (red pulse)
   - High-risk patient list
   - Stats: Total patients, High risk, Active interventions

2. **Patients Tab**
   - Searchable patient list
   - Sorted by risk score
   - RiskPulseCard components

3. **🏆 Intervention Simulator (CENTERPIECE)**
   - 30-day risk trajectory fl_chart
   - 5 intervention buttons:
     - Do Nothing (0% reduction)
     - Call Patient (15% reduction)
     - Increase Sessions (50% reduction)
     - Group Therapy (30% reduction)
     - Psychiatrist Referral (60% reduction)
   - Real-time chart update on selection
   - "Best Contact Window" based on patient response times
   - Clinical evidence constants

4. **Federated Network**
   - Animated clinic nodes visualization
   - Privacy preservation explanation
   - Network stats: Clinics, Patients, Model accuracy
   - HIPAA compliance badges

---

## 🔥 Firebase Collections

### Firestore Structure
```
patients/
  └── {patientId}
      ├── name
      ├── email
      ├── currentRiskScore
      ├── therapistId
      └── missedSessions

daily_logs/
  └── {logId}
      ├── patientId
      ├── timestamp
      ├── moodScore
      ├── sleepHours
      ├── energyLevel
      ├── voiceEnergy
      ├── textSentiment
      └── wellbeingScore

interventions/
  └── {interventionId}
      ├── patientId
      ├── therapistId
      ├── type
      ├── projectedRiskReduction
      └── isSimulated

crisis_alerts/
  └── {alertId}
      ├── patientId
      ├── timestamp
      ├── location
      └── acknowledged
```

---

## 🚀 Getting Started

### Prerequisites
- Flutter SDK 3.0+
- Firebase project with Firestore enabled
- Dart 3.0+

### Installation

1. **Clone the repository**
   ```bash
   git clone https://github.com/yourusername/mindtwin.git
   cd mindtwin
   ```

2. **Install dependencies**
   ```bash
   flutter pub get
   ```

3. **Configure Firebase**
   - Create a Firebase project at [console.firebase.google.com](https://console.firebase.google.com)
   - Enable Firestore Database
   - Download `google-services.json` (Android) and `GoogleService-Info.plist` (iOS)
   - Place them in respective platform folders

4. **Run the app**
   ```bash
   flutter run
   ```

### Demo Mode
The app includes a demo patient "James K." with:
- **Risk Score**: 91% (Critical)
- **Missed Sessions**: 3
- **Status**: Declining mood trend

---

## 📊 Intervention Simulation Logic

### Clinical Evidence Constants
```dart
static Map<InterventionType, double> get riskReductionConstants {
  return {
    InterventionType.doNothing: 0.0,
    InterventionType.callPatient: 0.15,       // 15% reduction
    InterventionType.increaseSessions: 0.50,   // 50% reduction
    InterventionType.groupTherapy: 0.30,       // 30% reduction
    InterventionType.psychiatristReferral: 0.60, // 60% reduction
  };
}
```

### Simulation Formula
```dart
List<Map<String, dynamic>> simulateIntervention(
  List<DailyLog> historicalLogs,
  InterventionType interventionType,
  double currentRisk,
) {
  final riskReduction = riskReductionConstants[interventionType] ?? 0.0;
  
  for (int i = 0; i < 30; i++) {
    final naturalDecay = currentRisk * (1 - (i * 0.005));
    final interventionRisk = naturalDecay * (1 - riskReduction);
    // Add to trajectory...
  }
}
```

---

## 🔐 Privacy & Ethics

### HIPAA Compliance
- ✅ Encrypted data transmission (TLS)
- ✅ Firestore security rules
- ✅ Patient consent management
- ✅ Right to data export/deletion
- ✅ Audit logging

### Federated Learning
- Data **never leaves** the clinic
- Only **model weights** are shared
- **Differential privacy** with noise injection
- **AES-256 encryption** for all updates

---

## 🎬 Key Screens

### Patient Flow
```
RoleSelector → PatientHome → [DailyCheckIn | VoiceJournal | MyTwin | Ethics]
                           ↓
                         SOS Button (crisis alert trigger)
```

### Therapist Flow
```
RoleSelector → TherapistDashboard → [Dashboard | Patients | Simulator | Network]
                                    ↓
                          Intervention Simulator (select & implement)
```

---

## 🛠️ Technologies

- **Flutter 3.0+** - Cross-platform UI framework
- **Firebase Firestore** - Real-time NoSQL database
- **fl_chart** - Beautiful animated charts
- **Material 3** - Latest Material Design
- **Provider** - State management
- **record** - Audio recording package

---

## 📈 Roadmap

- [ ] Voice analysis with ML model integration
- [ ] Claude API for text sentiment analysis
- [ ] GPS location tracking for crisis alerts
- [ ] Push notifications for therapists
- [ ] Web dashboard with Flutter Web
- [ ] Multi-language support
- [ ] Wearable device integration (sleep, heart rate)
- [ ] Group therapy scheduling system

---

## 📄 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

---

## 👥 Contributors

Built by a Senior Full-Stack Flutter Architect & Behavioral AI Lead.

---

## 📞 Support

For questions or support, please open an issue on GitHub or contact [support@mindtwin.ai](mailto:support@mindtwin.ai).

---

## ⚠️ Disclaimer

**This is a demonstration system.** MindTwin is not a substitute for professional medical advice, diagnosis, or treatment. Always seek the advice of qualified health providers with any questions regarding a medical condition. Never disregard professional medical advice or delay in seeking it because of something you have read in this application.

---

**Built with ❤️ for better mental health care**
