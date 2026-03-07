import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../core/theme/app_theme.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/backend_api_service.dart';
import '../../services/notification_service.dart';
import '../../services/chat_service.dart';

class ChatScreen extends StatefulWidget {
  final String otherUserId;
  final String otherUserName;
  final bool isTherapist;

  const ChatScreen({
    Key? key,
    required this.otherUserId,
    required this.otherUserName,
    required this.isTherapist,
  }) : super(key: key);

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final AuthService _authService = AuthService();
  final DatabaseService _dbService = DatabaseService();
  final BackendApiService _backendApiService = BackendApiService();
  final ChatService _chatService = ChatService();
  final List<Map<String, dynamic>> _messages = [];
  Timer? _pollTimer;
  String? _currentUserId;
  String? _lastIncomingMessageId;
  bool _isLoading = false;
  String _conversationContext = '';

  @override
  void initState() {
    super.initState();
    _currentUserId = _authService.currentUserId;
    _loadConversation();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _loadConversation();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.otherUserName),
        backgroundColor: AppTheme.cardDark,
      ),
      body: Column(
        children: [
          // Messages List
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Text(
                      'Start a conversation',
                      style: TextStyle(color: Colors.grey[400]),
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[_messages.length - 1 - index];
                      final isUser = message['senderId'] == _currentUserId;
                      return _buildMessageBubble(
                        (message['body'] ?? '').toString(),
                        isUser,
                        _formatMessageTime((message['timestamp'] ?? '').toString()),
                      );
                    },
                  ),
          ),
          // Input Field
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.cardDark,
              border: Border(
                top: BorderSide(color: Colors.grey[700]!),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    decoration: InputDecoration(
                      hintText: 'Type your message...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide(color: AppTheme.primaryIndigo),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                    enabled: !_isLoading,
                  ),
                ),
                const SizedBox(width: 12),
                FloatingActionButton(
                  mini: true,
                  backgroundColor: AppTheme.primaryIndigo,
                  onPressed: _isLoading ? null : _sendMessage,
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(String text, bool isUser, String timestamp) {
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isUser ? AppTheme.primaryIndigo : AppTheme.cardDark,
          borderRadius: BorderRadius.circular(16),
          border: isUser
              ? null
              : Border.all(color: Colors.grey[700]!),
        ),
        child: Column(
          crossAxisAlignment:
              isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: TextStyle(
                color: isUser ? Colors.white : Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              timestamp,
              style: TextStyle(
                fontSize: 12,
                color: isUser ? Colors.white70 : Colors.grey[500],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendMessage() async {
    final message = _messageController.text.trim();
    final senderId = _currentUserId;
    if (message.isEmpty || senderId == null) return;

    final messageId = const Uuid().v4();
    final timestampIso = DateTime.now().toIso8601String();

    setState(() {
      _isLoading = true;
    });

    _messageController.clear();

    try {
      // Always save to local database first
      await _dbService.insertMessage(
        id: messageId,
        senderId: senderId,
        receiverId: widget.otherUserId,
        body: message,
        timestamp: timestampIso,
        status: 'sent',
      );

      // Try to sync with backend, but don't fail if it's not available
      await _backendApiService.sendMessage({
        'id': messageId,
        'senderId': senderId,
        'receiverId': widget.otherUserId,
        'body': message,
        'timestamp': timestampIso,
        'status': 'sent',
      }).catchError((e) {
        print('Backend sync failed (continuing with local messaging): $e');
        return false;
      });

      // Only trigger AI fallback for explicit AI assistant conversations.
      final isAiConversation =
          widget.otherUserId == 'ai_assistant' ||
          widget.otherUserName.toLowerCase().contains('ai');
      if (!widget.isTherapist && isAiConversation) {
        try {
          final aiResponse = await _chatService.sendMessage(
            userMessage: message,
            conversationContext: _conversationContext,
          );
          
          final aiMessageId = const Uuid().v4();
          final aiTimestamp = DateTime.now().toIso8601String();
          
          await _dbService.insertMessage(
            id: aiMessageId,
            senderId: widget.otherUserId,
            receiverId: senderId,
            body: aiResponse,
            timestamp: aiTimestamp,
            status: 'sent',
          );
          
          _conversationContext += '\nPatient: $message\nAI: $aiResponse';
        } catch (e) {
          print('AI response error (using local messaging only): $e');
          // Fallback: just wait for therapist response via direct messaging
        }
      }

      await _loadConversation();

      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error sending message: $e')),
      );
    }
  }

  Future<void> _loadConversation() async {
    final userId = _currentUserId;
    if (userId == null) return;

    final local = await _dbService.getConversation(userId, widget.otherUserId);
    final remote = await _backendApiService.fetchConversation(userId, widget.otherUserId);

    for (final msg in remote) {
      await _dbService.insertMessage(
        id: (msg['id'] ?? const Uuid().v4()).toString(),
        senderId: (msg['senderId'] ?? '').toString(),
        receiverId: (msg['receiverId'] ?? '').toString(),
        body: (msg['body'] ?? '').toString(),
        timestamp: (msg['timestamp'] ?? DateTime.now().toIso8601String()).toString(),
        status: (msg['status'] ?? 'sent').toString(),
      );
    }

    final merged = remote.isNotEmpty
        ? await _dbService.getConversation(userId, widget.otherUserId)
        : local;

    await _dbService.markConversationAsRead(userId, widget.otherUserId);

    if (mounted) {
      setState(() {
        _messages
          ..clear()
          ..addAll(merged);
      });
    }

    final incoming = merged.where((m) => m['senderId'] == widget.otherUserId).toList();
    if (incoming.isNotEmpty) {
      final newestIncoming = incoming.last;
      final newestId = newestIncoming['id']?.toString();
      if (newestId != null && _lastIncomingMessageId != newestId) {
        _lastIncomingMessageId = newestId;
        await NotificationService.showNewMessage(
          senderName: widget.otherUserName,
          preview: (newestIncoming['body'] ?? '').toString(),
        );
      }
    }
  }

  String _getTimeString() {
    final now = DateTime.now();
    return '${now.hour}:${now.minute.toString().padLeft(2, '0')}';
  }

  String _formatMessageTime(String iso) {
    if (iso.isEmpty) return _getTimeString();
    try {
      final dt = DateTime.parse(iso);
      return '${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return _getTimeString();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _messageController.dispose();
    super.dispose();
  }
}
