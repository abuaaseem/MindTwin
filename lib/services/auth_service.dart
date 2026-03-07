import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../models/patient.dart';
import 'database_service.dart';
import 'token_service.dart';

class AuthService {
  static final AuthService _instance = AuthService._internal();
  
  factory AuthService() {
    return _instance;
  }
  
  AuthService._internal();
  
  late SharedPreferences _prefs;
  final DatabaseService _dbService = DatabaseService();
  String? _currentUserId;
  String? _currentRole;
  
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _currentUserId = _prefs.getString('current_user_id');
    _currentRole = _prefs.getString('current_role');
  }
  
  String? get currentUserId => _currentUserId;
  String? get currentRole => _currentRole;
  bool get isAuthenticated => _currentUserId != null;
  
  /// Signup with email and password
  Future<Map<String, dynamic>> signup({
    required String email,
    required String password,
    required String name,
    required String role, // 'patient' or 'therapist'
    List<String>? securityQuestions,
    List<String>? securityAnswers,
  }) async {
    try {
      // Check if user already exists
      final existingUser = _prefs.getString('user_$email');
      if (existingUser != null) {
        return {'success': false, 'message': 'User already exists'};
      }
      
      // Hash password
      final hashedPassword = sha256.convert(utf8.encode(password)).toString();
      final userId = DateTime.now().millisecondsSinceEpoch.toString();
      
      // Create user data
      final userData = {
        'id': userId,
        'email': email,
        'name': name,
        'role': role,
        'password': hashedPassword,
        'createdAt': DateTime.now().toIso8601String(),
        'lastLogin': DateTime.now().toIso8601String(),
        'securityQuestions': securityQuestions ?? [],
        'securityAnswers': securityAnswers?.map((a) => sha256.convert(utf8.encode(a.toLowerCase().trim())).toString()).toList() ?? [],
      };
      
      // Save user
      await _prefs.setString('user_$email', jsonEncode(userData));
      
      // Set as current user
      _currentUserId = userId;
      _currentRole = role;
      await _prefs.setString('current_user_id', _currentUserId!);
      await _prefs.setString('current_role', _currentRole!);
      
      // Generate JWT token
      final tokenService = TokenService();
      final token = await tokenService.generateToken(
        userId: userId,
        userRole: role,
        email: email,
      );

      if (role == 'patient') {
        await _ensurePatientProfile(
          userId: userId,
          email: email,
          name: name,
        );
      } else if (role == 'therapist') {
        // Initialize therapist access (no therapist table needed)
        // Therapists can access all patient data from local SQLite
      }
      
      return {
        'success': true,
        'userId': userId,
        'role': role,
        'token': token,
      };
    } catch (e) {
      return {'success': false, 'message': 'Signup error: $e'};
    }
  }
  
  /// Login with email and password
  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    try {
      final userJson = _prefs.getString('user_$email');
      if (userJson == null) {
        return {'success': false, 'message': 'User not found'};
      }
      
      final userData = jsonDecode(userJson) as Map<String, dynamic>;
      final hashedPassword = sha256.convert(utf8.encode(password)).toString();
      
      if (userData['password'] != hashedPassword) {
        return {'success': false, 'message': 'Invalid password'};
      }
      
      // Update last login
      userData['lastLogin'] = DateTime.now().toIso8601String();
      await _prefs.setString('user_$email', jsonEncode(userData));
      
      // Set as current user
      _currentUserId = userData['id'];
      _currentRole = userData['role'];
      await _prefs.setString('current_user_id', _currentUserId!);
      await _prefs.setString('current_role', _currentRole!);
      
      // Generate JWT token
      final tokenService = TokenService();
      final token = await tokenService.generateToken(
        userId: userData['id'] as String,
        userRole: userData['role'] as String,
        email: email,
      );

      if (userData['role'] == 'patient') {
        await _ensurePatientProfile(
          userId: userData['id'] as String,
          email: email,
          name: (userData['name'] ?? 'Patient').toString(),
        );
      } else if (userData['role'] == 'therapist') {
        // Therapist login - can access all patient data from local SQLite
      }
      
      return {
        'success': true,
        'userId': _currentUserId,
        'role': _currentRole,
        'name': userData['name'],
        'token': token,
      };
    } catch (e) {
      return {'success': false, 'message': 'Login error: $e'};
    }
  }
  
  /// Logout
  Future<void> logout() async {
    _currentUserId = null;
    _currentRole = null;
    await _prefs.remove('current_user_id');
    await _prefs.remove('current_role');
  }
  
  /// Get current user data
  Map<String, dynamic>? getCurrentUser() {
    if (_currentUserId == null) return null;
    
    // Search for user with this ID
    final keys = _prefs.getKeys();
    for (final key in keys) {
      if (key.startsWith('user_')) {
        final userJson = _prefs.getString(key);
        if (userJson != null) {
          final userData = jsonDecode(userJson) as Map<String, dynamic>;
          if (userData['id'] == _currentUserId) {
            return userData;
          }
        }
      }
    }
    return null;
  }

  List<Map<String, dynamic>> getUsersByRole(String role) {
    final users = <Map<String, dynamic>>[];
    final keys = _prefs.getKeys();
    for (final key in keys) {
      if (!key.startsWith('user_')) continue;
      final userJson = _prefs.getString(key);
      if (userJson == null) continue;
      final userData = jsonDecode(userJson) as Map<String, dynamic>;
      if (userData['role'] == role) {
        users.add(userData);
      }
    }
    return users;
  }

  Map<String, dynamic>? getFirstUserByRole(String role) {
    final users = getUsersByRole(role);
    return users.isNotEmpty ? users.first : null;
  }
  
  /// Delete account
  Future<bool> deleteAccount(String email) async {
    try {
      await _prefs.remove('user_$email');
      await logout();
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<void> _ensurePatientProfile({
    required String userId,
    required String email,
    required String name,
  }) async {
    // Browser demos use local auth state only; SQLite profile sync is skipped on web.
    if (kIsWeb) return;

    try {
      final existing = await _dbService.getPatient(userId);
      if (existing != null) return;

      final now = DateTime.now().toIso8601String();
      final patient = Patient(
        id: userId,
        name: name,
        email: email,
        age: 25,
        currentRiskScore: 0.0,
        riskScore: 0.0,
        wellbeingScore: 50.0,
        lastUpdated: now,
        createdAt: DateTime.now(),
        lastCheckIn: DateTime.now(),
        missedSessions: 0,
        isDemo: false,
      );

      await _dbService.insertPatient(patient);
    } catch (_) {
      // Keep auth flow responsive even if profile sync fails.
    }
  }

  /// Get security questions for password recovery
  Future<Map<String, dynamic>> getSecurityQuestions(String email) async {
    try {
      final userJson = _prefs.getString('user_$email');
      if (userJson == null) {
        return {'success': false, 'message': 'Email not found'};
      }

      final userData = jsonDecode(userJson) as Map<String, dynamic>;
      final questions = userData['securityQuestions'] as List<dynamic>?;

      if (questions == null || questions.isEmpty) {
        return {'success': false, 'message': 'No security questions set for this account'};
      }

      return {
        'success': true,
        'questions': questions,
      };
    } catch (e) {
      return {'success': false, 'message': 'Error retrieving questions: $e'};
    }
  }

  /// Verify security answers
  Future<Map<String, dynamic>> verifySecurityAnswers({
    required String email,
    required List<String> answers,
  }) async {
    try {
      final userJson = _prefs.getString('user_$email');
      if (userJson == null) {
        return {'success': false, 'message': 'User not found'};
      }

      final userData = jsonDecode(userJson) as Map<String, dynamic>;
      final storedAnswers = List<String>.from(userData['securityAnswers'] ?? []);

      if (storedAnswers.isEmpty) {
        return {'success': false, 'message': 'No security answers configured'};
      }

      // Hash provided answers and compare
      final hashedAnswers = answers.map((a) => sha256.convert(utf8.encode(a.toLowerCase().trim())).toString()).toList();

      bool allMatch = true;
      for (int i = 0; i < storedAnswers.length && i < hashedAnswers.length; i++) {
        if (storedAnswers[i] != hashedAnswers[i]) {
          allMatch = false;
          break;
        }
      }

      if (allMatch) {
        return {'success': true};
      } else {
        return {'success': false, 'message': 'Incorrect answers'};
      }
    } catch (e) {
      return {'success': false, 'message': 'Error verifying answers: $e'};
    }
  }

  /// Reset password after security verification
  Future<Map<String, dynamic>> resetPassword({
    required String email,
    required String newPassword,
  }) async {
    try {
      final userJson = _prefs.getString('user_$email');
      if (userJson == null) {
        return {'success': false, 'message': 'User not found'};
      }

      final userData = jsonDecode(userJson) as Map<String, dynamic>;
      final hashedPassword = sha256.convert(utf8.encode(newPassword)).toString();

      userData['password'] = hashedPassword;
      userData['lastLogin'] = DateTime.now().toIso8601String();

      await _prefs.setString('user_$email', jsonEncode(userData));

      return {'success': true, 'message': 'Password reset successfully'};
    } catch (e) {
      return {'success': false, 'message': 'Error resetting password: $e'};
    }
  }
}
