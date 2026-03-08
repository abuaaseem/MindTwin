import 'dart:convert';
import 'package:http/http.dart' as http;
import 'token_service.dart';

class BackendApiService {
  static const String _baseUrl =
      String.fromEnvironment('MINDTWIN_API_BASE_URL', defaultValue: '');
  static const String _clinicCode =
      String.fromEnvironment('MINDTWIN_CLINIC_CODE', defaultValue: 'DEMO_CLINIC_001');
  
  late final TokenService _tokenService;
  
  BackendApiService() {
    _tokenService = TokenService();
  }

  bool get isConfigured => _baseUrl.isNotEmpty;
  String get clinicCode => _clinicCode;

  /// Get headers with JWT token
  Future<Map<String, String>> _getHeaders() async {
    return _tokenService.getAuthHeaders();
  }

  Future<bool> sendSosAlert(Map<String, dynamic> payload) async {
    if (!isConfigured) return false;
    try {
      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse('$_baseUrl/api/alerts/sos'),
        headers: headers,
        body: jsonEncode(payload),
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<bool> sendMessage(Map<String, dynamic> payload) async {
    if (!isConfigured) return false;
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/sync/public/chat/send'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'clinicCode': _clinicCode,
          ...payload,
        }),
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> fetchConversation(
    String userA,
    String userB,
  ) async {
    if (!isConfigured) return const [];
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/sync/public/chat/messages?clinicCode=$_clinicCode&userA=$userA&userB=$userB'),
        headers: {'Content-Type': 'application/json'},
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['messages'] is List) {
          return (decoded['messages'] as List)
              .whereType<Map>()
              .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
              .cast<Map<String, dynamic>>()
              .toList();
        }
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  /// Register FCM token with backend
  Future<bool> registerFcmToken(String userId, String token) async {
    if (!isConfigured) return false;
    try {
      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse('$_baseUrl/api/users/$userId/fcm-token'),
        headers: headers,
        body: jsonEncode({'token': token}),
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  /// Sync patient data to backend
  Future<bool> syncPatientData(Map<String, dynamic> data) async {
    if (!isConfigured) return false;
    try {
      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse('$_baseUrl/api/sync/patient-data'),
        headers: headers,
        body: jsonEncode(data),
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      print('Sync error: $e');
      return false;
    }
  }

  /// Pull updates from backend
  Future<Map<String, dynamic>> pullUpdates(DateTime since) async {
    if (!isConfigured) return {};
    try {
      final headers = await _getHeaders();
      final response = await http.get(
        Uri.parse('$_baseUrl/api/sync/pull?since=${since.toIso8601String()}'),
        headers: headers,
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return {};
    } catch (e) {
      print('Pull error: $e');
      return {};
    }
  }

  /// Create crisis alert on backend
  Future<bool> createCrisisAlert(String patientId, Map<String, dynamic> alert) async {
    if (!isConfigured) return false;
    try {
      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse('$_baseUrl/api/patients/$patientId/alerts'),
        headers: headers,
        body: jsonEncode(alert),
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      print('Alert creation error: $e');
      return false;
    }
  }

  /// Add daily log to backend
  Future<bool> addDailyLog(String patientId, Map<String, dynamic> log) async {
    if (!isConfigured) return false;
    try {
      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse('$_baseUrl/api/patients/$patientId/daily-logs'),
        headers: headers,
        body: jsonEncode(log),
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      print('Log creation error: $e');
      return false;
    }
  }

  Future<bool> submitSharedCheckin(Map<String, dynamic> payload) async {
    if (!isConfigured) return false;
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/sync/public/checkin'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'clinicCode': _clinicCode,
          ...payload,
        }),
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      print('Shared check-in sync error: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> fetchSharedTherapistDashboard({int limit = 80}) async {
    if (!isConfigured) return {};
    try {
      final response = await http.get(
        Uri.parse(
          '$_baseUrl/api/sync/public/therapist-dashboard?clinicCode=$_clinicCode&limit=$limit',
        ),
        headers: {'Content-Type': 'application/json'},
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      }
      return {};
    } catch (e) {
      print('Therapist shared dashboard fetch error: $e');
      return {};
    }
  }

  Future<bool> bookSharedAppointment(Map<String, dynamic> payload) async {
    if (!isConfigured) return false;
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/sync/public/appointments/book'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'clinicCode': _clinicCode,
          ...payload,
        }),
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      print('Shared appointment booking error: $e');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> fetchSharedAppointments({String? patientExternalId}) async {
    if (!isConfigured) return const [];
    try {
      final uri = patientExternalId == null || patientExternalId.isEmpty
          ? Uri.parse('$_baseUrl/api/sync/public/appointments?clinicCode=$_clinicCode')
          : Uri.parse(
              '$_baseUrl/api/sync/public/appointments?clinicCode=$_clinicCode&patientExternalId=$patientExternalId',
            );

      final response = await http.get(
        uri,
        headers: {'Content-Type': 'application/json'},
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['appointments'] is List) {
          return (decoded['appointments'] as List)
              .whereType<Map>()
              .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
              .cast<Map<String, dynamic>>()
              .toList();
        }
      }
      return const [];
    } catch (e) {
      print('Shared appointments fetch error: $e');
      return const [];
    }
  }
}
