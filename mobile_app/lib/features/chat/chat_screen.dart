import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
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
    final chatProvider = context.watch<ChatProvider>();
    final messages = chatProvider.messages;

    if (messages.length != _lastRenderedCount) {
      _lastRenderedCount = messages.length;
      _scrollToBottom();
    }

    return Column(
      children: [
        if (widget.isModal) _ModalHeader(onClose: widget.onClose),

        // Quick prompt chips
        SizedBox(
          height: 50,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            itemCount: _quickPrompts.length,
            itemBuilder: (context, index) {
              final prompt = _quickPrompts[index];
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: chatProvider.isTyping
                      ? null
                      : () => _sendMessage(context, prompt),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.auto_awesome_rounded,
                            size: 13, color: AppColors.lime),
                        const SizedBox(width: 6),
                        Text(
                          prompt,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),

        // Message bubbles
        Expanded(
          child: ListView.builder(
            controller: _activeScrollController,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            itemCount: messages.length,
            itemBuilder: (context, index) {
              return _MessageBubble(message: messages[index]);
            },
          ),
        ),

        // Typing indicator
        if (chatProvider.isTyping)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Row(
              children: [
                _CoachAvatar(size: 26),
                SizedBox(width: 10),
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Text(
                  'Coach is thinking...',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),

        // Input bar
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          decoration: const BoxDecoration(
            color: AppColors.background,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14.5,
                    ),
                    textInputAction: TextInputAction.send,
                    decoration: InputDecoration(
                      hintText: 'Ask your AI coach...',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        borderSide: const BorderSide(color: AppColors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        borderSide: const BorderSide(color: AppColors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        borderSide:
                            const BorderSide(color: AppColors.lime, width: 1.5),
                      ),
                    ),
                    onSubmitted: (val) => _sendMessage(context, val),
                  ),
                ),
                const SizedBox(width: 10),
                Material(
                  color: chatProvider.isTyping
                      ? AppColors.surfaceHigh
                      : AppColors.lime,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: chatProvider.isTyping
                        ? null
                        : () => _sendMessage(context, _controller.text),
                    child: SizedBox(
                      width: 50,
                      height: 50,
                      child: Icon(
                        Icons.arrow_upward_rounded,
                        color: chatProvider.isTyping
                            ? AppColors.textMuted
                            : AppColors.onLime,
                      ),
                    ),
                  ),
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
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 20,
        title: const Row(
          children: [
            _CoachAvatar(size: 40),
            SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Coach',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Row(
                  children: [
                    _OnlineDot(),
                    SizedBox(width: 5),
                    Text(
                      'Knows your workouts & meals',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0,
                      ),
                    ),
                  ],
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

class _CoachAvatar extends StatelessWidget {
  final double size;
  const _CoachAvatar({required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: AppColors.lime,
        shape: BoxShape.circle,
      ),
      child: Icon(
        Icons.auto_awesome_rounded,
        color: AppColors.onLime,
        size: size * 0.52,
      ),
    );
  }
}

class _OnlineDot extends StatelessWidget {
  const _OnlineDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 7,
      decoration: const BoxDecoration(
        color: AppColors.lime,
        shape: BoxShape.circle,
      ),
    );
  }
}

class _ModalHeader extends StatelessWidget {
  final VoidCallback? onClose;

  const _ModalHeader({this.onClose});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 10),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: AppColors.border,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
          child: Row(
            children: [
              const _CoachAvatar(size: 34),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'AI Coach',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded,
                    color: AppColors.textSecondary),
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
    final Color bubbleColor = message.isUser
        ? AppColors.lime
        : message.isError
            ? AppColors.danger.withValues(alpha: 0.12)
            : AppColors.surface;

    final Color textColor = message.isUser
        ? AppColors.onLime
        : message.isError
            ? AppColors.danger
            : AppColors.textPrimary;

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
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(message.isUser ? 20 : 6),
            bottomRight: Radius.circular(message.isUser ? 6 : 20),
          ),
          border: message.isUser
              ? null
              : Border.all(
                  color: message.isError
                      ? AppColors.danger.withValues(alpha: 0.4)
                      : AppColors.border,
                ),
        ),
        // Coach replies arrive as Markdown; the user's own text and error
        // notices are shown exactly as written.
        child: message.isUser || message.isError
            ? Text(
                message.text,
                style: TextStyle(
                  color: textColor,
                  fontSize: 14,
                  height: 1.4,
                  fontWeight:
                      message.isUser ? FontWeight.w600 : FontWeight.w400,
                ),
              )
            : _CoachMarkdown(
                text: message.text,
                style: TextStyle(color: textColor, fontSize: 14, height: 1.4),
              ),
      ),
    );
  }
}

// ── Markdown formatting for coach replies ────────────────────────────────────
//
// Gemini answers in Markdown. This renders the parts it actually uses (bold,
// italic, inline code, headings, bullet and numbered lists, dividers) without
// an extra package. Anything not recognised is shown as plain text.

final RegExp _headingLine = RegExp(r'^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$');
final RegExp _dividerLine = RegExp(r'^\s*([-*_])(\s*\1){2,}\s*$');
final RegExp _bulletLine = RegExp(r'^(\s*)[-*+•]\s+(.*)$');
final RegExp _numberedLine = RegExp(r'^(\s*)(\d+)[.)]\s+(.*)$');

/// Bold, underscore-bold, inline code, then single-star / underscore italic.
/// Underscore italic needs non-word characters around it so names like
/// `days_back` are left alone.
final RegExp _inlineMarkup = RegExp(
  r'\*\*(.+?)\*\*'
  r'|__(.+?)__'
  r'|`([^`]+)`'
  r'|(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])'
  r'|(?<![\w_])_(?!\s)(.+?)(?<!\s)_(?![\w_])',
);

class _CoachMarkdown extends StatelessWidget {
  final String text;
  final TextStyle style;

  const _CoachMarkdown({required this.text, required this.style});

  @override
  Widget build(BuildContext context) {
    final blocks = <Widget>[];
    var pendingGap = false;

    void add(Widget w, {double gapBefore = 6}) {
      if (blocks.isNotEmpty) {
        blocks.add(SizedBox(height: pendingGap ? gapBefore + 4 : gapBefore));
      }
      blocks.add(w);
      pendingGap = false;
    }

    for (final rawLine in text.trim().split('\n')) {
      final line = rawLine.trimRight();
      if (line.trim().isEmpty) {
        pendingGap = true;
        continue;
      }

      if (_dividerLine.hasMatch(line)) {
        add(const Divider(height: 8, color: AppColors.border));
        continue;
      }

      final heading = _headingLine.firstMatch(line);
      if (heading != null) {
        final level = heading.group(1)!.length;
        add(
          Text.rich(
            _inline(
              heading.group(2)!,
              style.copyWith(
                fontSize: level == 1 ? 17 : (level == 2 ? 16 : 15),
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          gapBefore: 10,
        );
        continue;
      }

      final bullet = _bulletLine.firstMatch(line);
      if (bullet != null) {
        add(
          _listItem(
            indent: bullet.group(1)!.length,
            marker: Padding(
              padding: EdgeInsets.only(top: (style.fontSize ?? 14) * 0.5),
              child: Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: AppColors.lime,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            body: bullet.group(2)!,
          ),
          gapBefore: 4,
        );
        continue;
      }

      final numbered = _numberedLine.firstMatch(line);
      if (numbered != null) {
        add(
          _listItem(
            indent: numbered.group(1)!.length,
            marker: Text(
              '${numbered.group(2)}.',
              style: style.copyWith(
                color: AppColors.lime,
                fontWeight: FontWeight.w800,
              ),
            ),
            body: numbered.group(3)!,
          ),
          gapBefore: 4,
        );
        continue;
      }

      add(Text.rich(_inline(line.trim(), style)));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: blocks,
    );
  }

  Widget _listItem({
    required int indent,
    required Widget marker,
    required String body,
  }) {
    // Two leading spaces per nesting level, capped so deep lists stay readable.
    final level = (indent ~/ 2).clamp(0, 3);
    return Padding(
      padding: EdgeInsets.only(left: level * 14.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 20, child: marker),
          Expanded(child: Text.rich(_inline(body, style))),
        ],
      ),
    );
  }

  /// Turns inline Markdown in [source] into styled spans.
  static TextSpan _inline(String source, TextStyle base) {
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in _inlineMarkup.allMatches(source)) {
      if (m.start > last) {
        spans.add(TextSpan(text: source.substring(last, m.start)));
      }
      final bold = m.group(1) ?? m.group(2);
      final code = m.group(3);
      final italic = m.group(4) ?? m.group(5);
      if (bold != null) {
        // Bold text may itself contain italic or code.
        spans.add(_inline(
          bold,
          base.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ));
      } else if (code != null) {
        spans.add(TextSpan(
          text: ' $code ',
          style: base.copyWith(
            color: AppColors.lime,
            backgroundColor: AppColors.surfaceHigh,
            fontFamily: 'monospace',
            fontSize: (base.fontSize ?? 14) - 1,
          ),
        ));
      } else if (italic != null) {
        spans.add(_inline(italic, base.copyWith(fontStyle: FontStyle.italic)));
      }
      last = m.end;
    }
    if (last < source.length) {
      spans.add(TextSpan(text: source.substring(last)));
    }
    return TextSpan(style: base, children: spans);
  }
}
