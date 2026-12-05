import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/ui_kit.dart';

/// Seamless post-login transition screen.
///
/// The app logo starts centered at full size, then smoothly flows and shrinks
/// via [Hero], [AnimatedAlign], and [TweenAnimationBuilder] to the top-left
/// corner while simultaneously fading in [child] (the main app UI).
class LoginTransitionScreen extends StatefulWidget {
  final Widget child;

  const LoginTransitionScreen({
    super.key,
    required this.child,
  });

  @override
  State<LoginTransitionScreen> createState() => _LoginTransitionScreenState();
}

class _LoginTransitionScreenState extends State<LoginTransitionScreen> {
  bool _animateToCorner = false;
  bool _showOverlayLogo = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future.delayed(const Duration(milliseconds: 120), () {
        if (!mounted) return;
        setState(() {
          _animateToCorner = true;
        });
      });

      Future.delayed(const Duration(milliseconds: 950), () {
        if (!mounted) return;
        setState(() {
          _showOverlayLogo = false;
        });
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Main app UI fading in simultaneously as the logo moves to corner.
          AnimatedOpacity(
            opacity: _animateToCorner ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            child: IgnorePointer(
              ignoring: !_animateToCorner,
              child: widget.child,
            ),
          ),

          // Centered -> Top-Left animated brand logo overlay.
          if (_showOverlayLogo)
            IgnorePointer(
              child: SafeArea(
                child: AnimatedOpacity(
                  opacity: _animateToCorner ? 0.0 : 1.0,
                  duration: const Duration(milliseconds: 450),
                  curve: const Interval(0.45, 1.0, curve: Curves.easeOut),
                  child: AnimatedAlign(
                    alignment: _animateToCorner
                        ? Alignment.topLeft
                        : Alignment.center,
                    duration: const Duration(milliseconds: 650),
                    curve: Curves.easeInOutCubic,
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          begin: 1.0,
                          end: _animateToCorner ? 0.45 : 1.0,
                        ),
                        duration: const Duration(milliseconds: 650),
                        curve: Curves.easeInOutCubic,
                        builder: (context, scale, logoChild) {
                          return Transform.scale(
                            scale: scale,
                            alignment: Alignment.topLeft,
                            child: logoChild,
                          );
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Hero(
                              tag: 'app_brand_logo',
                              child: BrandMark(size: 88, glow: true, animate: true),
                            ),
                            const SizedBox(height: 12),
                            AnimatedOpacity(
                              opacity: _animateToCorner ? 0.0 : 1.0,
                              duration: const Duration(milliseconds: 250),
                              child: const Text(
                                'AI FITNESS COACH',
                                style: TextStyle(
                                  color: AppColors.lime,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

