import 'package:http/http.dart' as http;
import 'dart:convert';

class ChatService {
  static const String _apiKey = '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';
  static const String _baseUrl = 'https://openrouter.io/api/v1/chat/completions';

  /// Send message to AI and get response
  Future<String> sendMessage({
    required String userMessage,
    required String conversationContext,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(_baseUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_apiKey',
          'HTTP-Referer': 'https://mindtwin.app',
          'X-Title': 'MindTwin',
        },
        body: jsonEncode({
          'model': 'gpt-3.5-turbo',
          'messages': [
            {
              'role': 'system',
              'content': 'You are a supportive mental health support assistant for the MindTwin platform. '
                  'You provide compassionate, evidence-based guidance to patients. '
                  'You work alongside licensed therapists. '
                  'Always encourage professional help when needed. '
                  'Previous context: $conversationContext'
            },
            {
              'role': 'user',
              'content': userMessage,
            }
          ],
          'max_tokens': 500,
          'temperature': 0.7,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['choices'][0]['message']['content'] ?? 'Unable to get response';
      } else {
        return 'I am having trouble connecting right now. Please continue chatting with your therapist.';
      }
    } catch (e) {
      return 'I am offline at the moment. Your messages are still saved locally.';
    }
  }

  /// Therapist-specific: Get patient assessment
  Future<String> getPatientAssessment({
    required String patientData,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(_baseUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_apiKey',
          'HTTP-Referer': 'https://mindtwin.app',
          'X-Title': 'MindTwin',
        },
        body: jsonEncode({
          'model': 'gpt-3.5-turbo',
          'messages': [
            {
              'role': 'system',
              'content': 'You are an AI clinical decision support system for therapists. '
                  'Analyze the patient data and provide evidence-based clinical insights. '
                  'Suggest personalized interventions. Be concise and actionable.'
            },
            {
              'role': 'user',
              'content': 'Analyze this patient: $patientData',
            }
          ],
          'max_tokens': 800,
          'temperature': 0.5,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['choices'][0]['message']['content'] ?? 'Unable to analyze';
      } else {
        return 'Error: ${response.statusCode}';
      }
    } catch (e) {
      return 'Connection error: $e';
    }
  }
}
