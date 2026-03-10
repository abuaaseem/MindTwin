import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_theme.dart';
import '../../services/chat_service.dart';
import '../../services/backend_api_service.dart';

class TherapistAIChatScreen extends StatefulWidget {
  final String therapistId;
  final String patientId;
  final String patientName;

  const TherapistAIChatScreen({
    Key? key,
    required this.therapistId,
    required this.patientId,
    required this.patientName,
  }) : super(key: key);

  @override
  State<TherapistAIChatScreen> createState() => _TherapistAIChatScreenState();
}

class _TherapistAIChatScreenState extends State<TherapistAIChatScreen> {
  late ChatService _chatService;
  final TextEditingController _messageController = TextEditingController();
  final List<ChatMessage> _messages = [];
  bool _isLoading = false;
  String? _errorMessage;
  Map<String, dynamic> _tokenStatus = {};

  @override
  void initState() {
    super.initState();
    _initializeChat();
  }

  Future<void> _initializeChat() async {
    _chatService = ChatService();
    
    try {
      final apiService = BackendApiService();
      final baseUrl = await apiService.autoDetectLanBackendUrl() ?? 'http://localhost:5000';
      
      await _chatService.initialize(
        baseUrl: baseUrl,
        userId: widget.therapistId,
        userRole: 'therapist',
      );

      // Load token status
      final status = await _chatService.getTokenStatus();
      setState(() {
        _tokenStatus = status;
      });

      // Load previous conversations
      await _loadConversationHistory();
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to initialize chat: $e';
      });
    }
  }

  Future<void> _loadConversationHistory() async {
    try {
      final conversations = await _chatService.getUserConversations();
      if (conversations.isNotEmpty) {
        final latestConv = conversations.first;
        final history = await _chatService.getConversationHistory(latestConv['conversation_id']);
        setState(() {
          _messages.clear();
          _messages.addAll(history);
          _chatService.setConversationId(latestConv['conversation_id']);
        });
      }
    } catch (e) {
      print('Error loading conversation history: $e');
    }
  }

  Future<void> _sendMessage() async {
    final messageText = _messageController.text.trim();
    if (messageText.isEmpty) return;

    // Add therapist message to UI
    setState(() {
      _messages.add(ChatMessage(
        id: DateTime.now().toString(),
        role: 'user',
        message: messageText,
        timestamp: DateTime.now(),
      ));
      _isLoading = true;
      _errorMessage = null;
    });

    _messageController.clear();

    try {
      final result = await _chatService.sendMessage(
        messageText,
        context: {
          'targetPatientId': widget.patientId,
          'targetPatientName': widget.patientName,
        },
      );

      if (result['success'] == true) {
        // Add AI response to UI
        setState(() {
          _messages.add(ChatMessage(
            id: DateTime.now().toString(),
            role: 'assistant',
            message: result['aiResponse'],
            timestamp: DateTime.now(),
          ));
          _tokenStatus['remaining'] = result['remainingBudget'];
        });
      } else {
        setState(() {
          _errorMessage = result['error'] ?? 'Failed to get response';
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Error: $e';
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        backgroundColor: AppTheme.cardDark,
        title: Text('Clinical Assistant - ${widget.patientName}'),
        elevation: 2,
        actions: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Center(
              child: Tooltip(
                message: 'Daily Token Budget',
                child: Text(
                  'Budget: ${((_tokenStatus['dailyUsed'] as int?) ?? 0)}/${_tokenStatus['dailyBudget'] ?? 10000}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Token status bar
          if (_tokenStatus.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: AppTheme.cardDark,
              child: Row(
                children: [
                  Icon(Icons.electric_bolt, size: 16, color: Colors.blue[700]),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ((_tokenStatus['dailyUsed'] as int?) ?? 0) / ((_tokenStatus['dailyBudget'] as int?) ?? 10000),
                        minHeight: 4,
                        backgroundColor: Colors.white24,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.blue[600]!),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${((_tokenStatus['percentageUsed'] as String?) ?? '0')}% used',
                    style: TextStyle(fontSize: 12, color: Colors.blue[200]),
                  ),
                ],
              ),
            ),

          // Error message
          if (_errorMessage != null)
            Container(
              padding: const EdgeInsets.all(12),
              color: AppTheme.riskRed.withValues(alpha: 0.2),
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: AppTheme.riskRed),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          
          // Chat messages
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.psychology, size: 64, color: Colors.grey[400]),
                        const SizedBox(height: 16),
                        Text(
                          'Clinical AI Assistant',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                color: Colors.white,
                              ),
                        ),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32.0),
                          child: Text(
                            'Ask questions about patient assessment, treatment planning, or clinical insights.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[_messages.length - 1 - index];
                      final isTherapist = message.role == 'user';

                      return Row(
                        mainAxisAlignment: isTherapist
                            ? MainAxisAlignment.end
                            : MainAxisAlignment.start,
                        children: [
                          if (!isTherapist)
                            Padding(
                              padding: const EdgeInsets.only(right: 8.0),
                              child: CircleAvatar(
                                backgroundColor: Colors.purple[100],
                                child: Icon(Icons.psychology, color: Colors.purple[700]),
                              ),
                            ),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              margin: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: isTherapist ? Colors.blue[600] : AppTheme.cardDark,
                                border: !isTherapist ? Border.all(color: Colors.white.withValues(alpha: 0.1)) : null,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: isTherapist
                                    ? CrossAxisAlignment.end
                                    : CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    message.message,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      height: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    DateFormat('HH:mm').format(message.timestamp),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isTherapist
                                          ? Colors.white70
                                          : Colors.white54,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (isTherapist)
                            Padding(
                              padding: const EdgeInsets.only(left: 8.0),
                              child: CircleAvatar(
                                backgroundColor: Colors.blue[300],
                                child: const Icon(Icons.person, color: Colors.white),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
          ),
          
          // Loading indicator
          if (_isLoading)
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: SizedBox(
                height: 40,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.purple[600]!),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Text('AI is analyzing...', style: TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
            ),
          
          // Input area
          Container(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 12,
              bottom: MediaQuery.of(context).viewInsets.bottom + 12,
            ),
            decoration: BoxDecoration(
              color: AppTheme.cardDark,
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Ask about treatment, assessment, or interventions...',
                      hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
                      fillColor: AppTheme.backgroundDark,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: const BorderSide(color: AppTheme.primaryIndigo, width: 1.5),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      prefixIcon: const Icon(Icons.search, color: Colors.white70),
                    ),
                    textCapitalization: TextCapitalization.sentences,
                    maxLines: 3,
                    minLines: 1,
                    onChanged: (value) {
                      setState(() {});
                    },
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),
                const SizedBox(width: 12),
                FloatingActionButton(
                  mini: true,
                  onPressed: _isLoading ? null : _sendMessage,
                  backgroundColor: Colors.purple[600],
                  disabledElevation: 0,
                  child: Icon(
                    Icons.send,
                    color: _isLoading ? Colors.grey : Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
