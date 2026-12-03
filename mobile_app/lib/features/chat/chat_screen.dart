import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/chat_provider.dart';

/// Shared conversational AI Fitness Coach widget.
///
/// Rendered both as the dedicated [ChatScreen] tab and inside the
/// [FloatingChatHead] modal [DraggableScrollableSheet], backed by [ChatProvider]
/// so conversation history stays synced everywhere.
class CoachChatView extends StatefulWidget {
  final ScrollController? scrollController;
  final bool isModal;
  final VoidCallback? onClose;

  const CoachChatView({
    super.key,
    this.scrollController,
    this.isModal = false,
    this.onClose,
  });

  @override
  State<CoachChatView> createState() => _CoachChatViewState();
}

class _CoachChatViewState extends State<CoachChatView> {
  final TextEditingController _controller = TextEditingController();
  late final ScrollController _internalScrollController;
  int _lastRenderedCount = 0;

  static const List<String> _quickPrompts = [
    'How do I fix my squat depth?',
    'Best protein intake for muscle gain?',
    'How did my workouts go this week?',
    'What should I eat post-workout?',
  ];

  ScrollController get _activeScrollController =>
      widget.scrollController ?? _internalScrollController;

  @override
  void initState() {
    super.initState();
    _internalScrollController = ScrollController();
  }

  @override
  void dispose() {
    _controller.dispose();
    _internalScrollController.dispose();
    super.dispose();
  }

  void _sendMessage(BuildContext context, String text) {
    if (text.trim().isEmpty) return;
    _controller.clear();
    context.read<ChatProvider>().sendMessage(text);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_activeScrollController.hasClients) {
        _activeScrollController.animateTo(
          _activeScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final chatProvider = context.watch<ChatProvider>();
    final messages = chatProvider.messages;

    if (messages.length != _lastRenderedCount) {
      _lastRenderedCount = messages.length;
      _scrollToBottom();
    }

    return Column(
      children: [
        if (widget.isModal) _ModalHeader(onClose: widget.onClose),

        // Quick Prompt Chips
        SizedBox(
          height: 48,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            itemCount: _quickPrompts.length,
            itemBuilder: (context, index) {
              final prompt = _quickPrompts[index];
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(
                  backgroundColor: colorScheme.surface,
                  side: BorderSide(color: theme.dividerColor),
                  label: Text(
                    prompt,
                    style: textTheme.labelSmall?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                  onPressed: () => _sendMessage(context, prompt),
                ),
              );
            },
          ),
        ),

        Divider(height: 1, color: theme.dividerColor),

        // Scrolling Message Bubbles
        Expanded(
          child: ListView.builder(
            controller: _activeScrollController,
            padding: const EdgeInsets.all(16),
            itemCount: messages.length,
            itemBuilder: (context, index) {
              return _MessageBubble(message: messages[index]);
            },
          ),
        ),

        // Typing Indicator
        if (chatProvider.isTyping)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Coach is thinking...',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurface.withOpacity(0.6),
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          ),

        // Bottom Input Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            border: Border(top: BorderSide(color: theme.dividerColor)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurface,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Ask your AI Fitness Coach...',
                      hintStyle: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurface.withOpacity(0.45),
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                    ),
                    onSubmitted: (val) => _sendMessage(context, val),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.send_rounded,
                    color: chatProvider.isTyping
                        ? colorScheme.onSurface.withOpacity(0.3)
                        : colorScheme.primary,
                  ),
                  onPressed: chatProvider.isTyping
                      ? null
                      : () => _sendMessage(context, _controller.text),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Dedicated main AI Coach Chat tab screen.
class ChatScreen extends StatelessWidget {
  const ChatScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        elevation: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: colorScheme.primary,
              child: Icon(
                Icons.psychology,
                color: colorScheme.onPrimary,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Fitness Coach',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                ),
                Text(
                  'Context-Aware Coaching & Tools',
                  style: textTheme.labelSmall?.copyWith(
                    color: colorScheme.secondary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: const CoachChatView(),
    );
  }
}

class _ModalHeader extends StatelessWidget {
  final VoidCallback? onClose;

  const _ModalHeader({this.onClose});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: colorScheme.onSurface.withOpacity(0.25),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: colorScheme.primary,
                child: Icon(
                  Icons.psychology,
                  color: colorScheme.onPrimary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'AI Fitness Coach',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.close, color: colorScheme.onSurface),
                onPressed: onClose ?? () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final CoachChatMessage message;

  const _MessageBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    final Color bubbleColor = message.isUser
        ? colorScheme.primary
        : message.isError
            ? colorScheme.errorContainer
            : colorScheme.surface;

    final Color textColor = message.isUser
        ? colorScheme.onPrimary
        : message.isError
            ? colorScheme.onErrorContainer
            : colorScheme.onSurface;

    return Align(
      alignment: message.isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(message.isUser ? 16 : 4),
            bottomRight: Radius.circular(message.isUser ? 4 : 16),
          ),
          border: Border.all(
            color: message.isUser ? Colors.transparent : theme.dividerColor,
          ),
        ),
        child: Text(
          message.text,
          style: textTheme.bodyMedium?.copyWith(
            color: textColor,
            height: 1.35,
          ),
        ),
      ),
    );
  }
}
