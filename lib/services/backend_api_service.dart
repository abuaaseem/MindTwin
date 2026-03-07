import 'dart:convert';
import 'package:http/http.dart' as http;
import 'token_service.dart';

class BackendApiService {
  static const String _baseUrl =
      String.fromEnvironment('MINDTWIN_API_BASE_URL', defaultValue: '');
  
  late final TokenService _tokenService;
  
  BackendApiService() {
    _tokenService = TokenService();
  }

  bool get isConfigured => _baseUrl.isNotEmpty;

  /// Get headers with JWT token
  Future<Map<String, String>> _getHeaders() async {
    return _tokenService.getAuthHeaders();
  }

  Future<bool> sendSosAlert(Map<String, dynamic> payload) async {
    if (!isConfigured) return false;
    try {
      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse('$_baseUrl/alerts/sos'),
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
      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse('$_baseUrl/messages'),
        headers: headers,
        body: jsonEncode(payload),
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
      final headers = await _getHeaders();
      final response = await http.get(
        Uri.parse('$_baseUrl/messages?userA=$userA&userB=$userB'),
        headers: headers,
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is List) {
          return decoded.cast<Map<String, dynamic>>();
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
        Uri.parse('$_baseUrl/users/$userId/fcm-token'),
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
}
