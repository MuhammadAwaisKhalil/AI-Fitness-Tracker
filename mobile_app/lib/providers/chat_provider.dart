import 'package:flutter/foundation.dart';

import '../services/api_service.dart';

/// Single message entry in the shared AI Coach conversation.
class CoachChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final bool isError;
  final bool isStreaming;

  const CoachChatMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.isError = false,
    this.isStreaming = false,
  });
}

/// Shared state management for the AI Fitness Coach conversation.
///
/// Preserves chat history, live token streaming, and typing status across both
/// the dedicated [ChatScreen] tab and the global [FloatingChatHead] modal sheet.
class ChatProvider extends ChangeNotifier {
  ChatProvider() {
    _addWelcome();
  }

  void _addWelcome() {
    _messages.add(
      CoachChatMessage(
        text:
            'Hello! I am FitCheck, your AI Fitness & Biomechanics Coach. Ask me about your workouts, nutrition, or recovery!',
        isUser: false,
        timestamp: DateTime.now(),
      ),
    );
  }

  /// Clears the conversation (used on log out so the next account starts fresh).
  void reset() {
    _messages.clear();
    _isTyping = false;
    _statusText = null;
    _lastError = null;
    _addWelcome();
    notifyListeners();
  }

  /// Re-sends the most recent user message after a failed reply, clearing any
  /// trailing error notice or partial interrupted coach draft.
  Future<void> retryLast() async {
    if (_isTyping || _messages.isEmpty || !_messages.last.isError) return;
    final lastUserIndex = _messages.lastIndexWhere((m) => m.isUser);
    if (lastUserIndex < 0) return;
    final prompt = _messages[lastUserIndex].text;
    _messages.removeRange(lastUserIndex, _messages.length);
    await sendMessage(prompt);
  }

  final List<CoachChatMessage> _messages = [];
  bool _isTyping = false;
  String? _statusText;
  String? _lastError;

  List<CoachChatMessage> get messages => List.unmodifiable(_messages);
  bool get isTyping => _isTyping;
  String? get statusText => _statusText;
  String? get lastError => _lastError;

  Future<void> sendMessage(String rawText) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty || _isTyping) return;

    _lastError = null;
    _statusText = null;
    _messages.add(
      CoachChatMessage(
        text: trimmed,
        isUser: true,
        timestamp: DateTime.now(),
      ),
    );

    final draftIndex = _messages.length;
    _messages.add(
      CoachChatMessage(
        text: '',
        isUser: false,
        timestamp: DateTime.now(),
        isStreaming: true,
      ),
    );
    _isTyping = true;
    notifyListeners();

    final buffer = StringBuffer();
    var receivedDone = false;

    try {
      await for (final event in ApiService.instance.streamChatMessage(trimmed)) {
        switch (event.type) {
          case ChatStreamEventType.status:
            _statusText = event.text;
            notifyListeners();
          case ChatStreamEventType.delta:
            buffer.write(event.text);
            _statusText = null;
            _messages[draftIndex] = CoachChatMessage(
              text: buffer.toString(),
              isUser: false,
              timestamp: _messages[draftIndex].timestamp,
              isStreaming: true,
            );
            notifyListeners();
          case ChatStreamEventType.done:
            receivedDone = true;
            final finalText =
                buffer.isNotEmpty ? buffer.toString() : event.text;
            _messages[draftIndex] = CoachChatMessage(
              text: finalText.isEmpty
                  ? 'I received your message, please try rephrasing.'
                  : finalText,
              isUser: false,
              timestamp: _messages[draftIndex].timestamp,
              isStreaming: false,
            );
        }
      }

      if (!receivedDone) {
        final partial = buffer.toString();
        if (partial.isNotEmpty) {
          _messages[draftIndex] = CoachChatMessage(
            text: partial,
            isUser: false,
            timestamp: _messages[draftIndex].timestamp,
            isStreaming: false,
          );
        } else {
          _messages.removeAt(draftIndex);
        }
      }
    } on ApiException catch (e) {
      _lastError = e.message;
      if (buffer.isEmpty) {
        _messages[draftIndex] = CoachChatMessage(
          text: 'Coach unavailable: ${e.message}',
          isUser: false,
          timestamp: DateTime.now(),
          isError: true,
        );
      } else {
        _messages[draftIndex] = CoachChatMessage(
          text: buffer.toString(),
          isUser: false,
          timestamp: _messages[draftIndex].timestamp,
        );
        _messages.add(
          CoachChatMessage(
            text: 'Stream interrupted: ${e.message}',
            isUser: false,
            timestamp: DateTime.now(),
            isError: true,
          ),
        );
      }
    } catch (e) {
      _lastError = e.toString();
      if (buffer.isEmpty) {
        _messages[draftIndex] = CoachChatMessage(
          text: 'Unable to reach AI Coach right now.',
          isUser: false,
          timestamp: DateTime.now(),
          isError: true,
        );
      } else {
        _messages[draftIndex] = CoachChatMessage(
          text: buffer.toString(),
          isUser: false,
          timestamp: _messages[draftIndex].timestamp,
        );
        _messages.add(
          CoachChatMessage(
            text: 'Connection interrupted before reply finished.',
            isUser: false,
            timestamp: DateTime.now(),
            isError: true,
          ),
        );
      }
    } finally {
      _isTyping = false;
      _statusText = null;
      notifyListeners();
    }
  }
}
