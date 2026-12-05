import 'package:flutter/foundation.dart';

import '../services/api_service.dart';

/// Single message entry in the shared AI Coach conversation.
class CoachChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final bool isError;

  const CoachChatMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.isError = false,
  });
}

/// Shared state management for the AI Fitness Coach conversation.
///
/// Preserves chat history and typing status across both the dedicated
/// [ChatScreen] tab and the global [FloatingChatHead] modal sheet.
class ChatProvider extends ChangeNotifier {
  ChatProvider() {
    _addWelcome();
  }

  void _addWelcome() {
    _messages.add(
      CoachChatMessage(
        text:
            'Hello! I am your AI Fitness & Biomechanics Coach. Ask me about your workouts, nutrition, or recovery!',
        isUser: false,
        timestamp: DateTime.now(),
      ),
    );
  }

  /// Clears the conversation (used on log out so the next account starts fresh).
  void reset() {
    _messages.clear();
    _isTyping = false;
    _lastError = null;
    _addWelcome();
    notifyListeners();
  }

  /// Re-sends the most recent user message after a failed reply.
  Future<void> retryLast() async {
    if (_isTyping || _messages.isEmpty || !_messages.last.isError) return;
    final lastUser = _messages.lastWhere(
      (m) => m.isUser,
      orElse: () => _messages.first,
    );
    if (!lastUser.isUser) return;
    _messages.removeLast(); // the error notice
    _messages.remove(lastUser); // sendMessage adds it back
    await sendMessage(lastUser.text);
  }

  final List<CoachChatMessage> _messages = [];
  bool _isTyping = false;
  String? _lastError;

  List<CoachChatMessage> get messages => List.unmodifiable(_messages);
  bool get isTyping => _isTyping;
  String? get lastError => _lastError;

  Future<void> sendMessage(String rawText) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty || _isTyping) return;

    _lastError = null;
    _messages.add(
      CoachChatMessage(
        text: trimmed,
        isUser: true,
        timestamp: DateTime.now(),
      ),
    );
    _isTyping = true;
    notifyListeners();

    try {
      final reply = await ApiService.instance.sendChatMessage(trimmed);
      _messages.add(
        CoachChatMessage(
          text: reply.isEmpty
              ? 'I received your message, please try rephrasing.'
              : reply,
          isUser: false,
          timestamp: DateTime.now(),
        ),
      );
    } on ApiException catch (e) {
      _lastError = e.message;
      _messages.add(
        CoachChatMessage(
          text: 'Coach unavailable: ${e.message}',
          isUser: false,
          timestamp: DateTime.now(),
          isError: true,
        ),
      );
    } catch (e) {
      _lastError = e.toString();
      _messages.add(
        CoachChatMessage(
          text: 'Unable to reach AI Coach right now.',
          isUser: false,
          timestamp: DateTime.now(),
          isError: true,
        ),
      );
    } finally {
      _isTyping = false;
      notifyListeners();
    }
  }

  void clearError() {
    if (_lastError != null) {
      _lastError = null;
      notifyListeners();
    }
  }
}

