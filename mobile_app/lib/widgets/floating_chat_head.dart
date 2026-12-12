import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../features/chat/chat_screen.dart';

/// Movable/draggable floating AI Coach chat head overlay.
///
/// Positioned inside a parent [Stack] over the app screens. Tapping opens
/// a [DraggableScrollableSheet] modal displaying the shared [CoachChatView].
class FloatingChatHead extends StatefulWidget {
  const FloatingChatHead({super.key});

  @override
  State<FloatingChatHead> createState() => _FloatingChatHeadState();
}

class _FloatingChatHeadState extends State<FloatingChatHead> {
  static const double _headSize = 56.0;

  Offset? _offset;
  bool _isModalOpen = false;

  void _openChatModal(BuildContext context) {
    if (_isModalOpen) return;
    _isModalOpen = true;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          expand: false,
          builder: (_, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                border: Border(
                  top: BorderSide(color: AppColors.border),
                ),
              ),
              child: CoachChatView(
                scrollController: scrollController,
                isModal: true,
                onClose: () => Navigator.of(sheetCtx).pop(),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      if (mounted) {
        _isModalOpen = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final padding = media.padding;

    final maxX = (media.size.width - _headSize - 12).clamp(12.0, double.infinity);
    final maxY = (media.size.height - _headSize - padding.bottom - 90)
        .clamp(padding.top + 12, double.infinity);

    final currentOffset = _offset ?? Offset(maxX, maxY - 24);

    return Positioned(
      left: currentOffset.dx.clamp(12.0, maxX),
      top: currentOffset.dy.clamp(padding.top + 12, maxY),
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            final next = currentOffset + details.delta;
            _offset = Offset(
              next.dx.clamp(12.0, maxX),
              next.dy.clamp(padding.top + 12, maxY),
            );
          });
        },
        onTap: () => _openChatModal(context),
        child: Tooltip(
          message: 'Ask AI Coach',
          child: Container(
            width: _headSize,
            height: _headSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.lime,
              border: Border.all(color: AppColors.background, width: 3),
              boxShadow: [
                BoxShadow(
                  color: AppColors.limeTint(0.4),
                  blurRadius: 18,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(
              Icons.auto_awesome_rounded,
              color: AppColors.onLime,
              size: 26,
            ),
          ),
        ),
      ),
    );
  }
}

