import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/ui_kit.dart';
import '../services/auth_service.dart';

// ──────────────────────────────────────────────────────────────────────────────
// AuthScreen
// ──────────────────────────────────────────────────────────────────────────────

/// Full-screen Login / Sign-Up screen.
///
/// Styled with the shared lime-on-graphite theme ([AppColors], [AppTheme]).
///
/// Auth logic is intentionally thin: button presses are delegated to
/// [AuthService], which communicates directly with the FastAPI backend.
class AuthScreen extends StatefulWidget {
  const AuthScreen({Key? key}) : super(key: key);

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with SingleTickerProviderStateMixin {
  // ── State ─────────────────────────────────────────────────────────────────
  bool _isLoginMode = true; // Toggle between Log In / Sign Up
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  late final AnimationController _fadeCtrl;
  late final Animation<double> _fadeAnim;

  // ── Lifecycle ─────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  void _toggleMode() {
    setState(() {
      _isLoginMode = !_isLoginMode;
      _errorMessage = null;
      _formKey.currentState?.reset();
    });
  }

  void _setError(String msg) {
    setState(() {
      _isLoading = false;
      _errorMessage = msg;
    });
  }

  /// Navigates to [LoginTransitionScreen] after a successful auth result.
  /// We use pushReplacementNamed so the user cannot "back" into Auth.
  void _onSuccess() {
    if (!mounted) return;
    Navigator.of(context).pushReplacementNamed('/transition');
  }

  // ── Auth Actions ──────────────────────────────────────────────────────────

  Future<void> _submitLocalAuth() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    HapticFeedback.lightImpact();

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = _isLoginMode
        ? await AuthService.instance.logIn(
            email: _emailCtrl.text.trim(),
            password: _passwordCtrl.text,
          )
        : await AuthService.instance.signUp(
            email: _emailCtrl.text.trim(),
            password: _passwordCtrl.text,
          );

    if (result.success) {
      // Lets the platform offer to save these credentials.
      TextInput.finishAutofillContext();
      _onSuccess();
    } else {
      HapticFeedback.heavyImpact();
      _setError(result.error ?? 'Authentication failed.');
    }
  }

  Future<void> _continueWithGoogle() async {
    HapticFeedback.lightImpact();
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await AuthService.instance.continueWithGoogle();

    if (result.success) {
      _onSuccess();
    } else {
      _setError(result.error ?? 'Google sign-in failed.');
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Abstract lime backdrop in place of photography.
          const Positioned.fill(
            child: LimeGlowBackdrop(center: Alignment(0.95, -0.85), streaks: false),
          ),
          Positioned(
            right: -40,
            top: 70,
            child: Transform.rotate(
              angle: -0.5,
              child: Icon(
                Icons.fitness_center_rounded,
                size: 220,
                color: AppColors.lime.withValues(alpha: 0.06),
              ),
            ),
          ),
          SafeArea(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Brand ───────────────────────────────────────────────
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: BrandLockup(),
                    ),

                    const SizedBox(height: 44),

                    // ── Hero headline ───────────────────────────────────────
                    const Text(
                      'Train Smarter.',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 38,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.2,
                        height: 1.05,
                      ),
                    ),
                    const Text(
                      'Move Better.',
                      style: TextStyle(
                        color: AppColors.lime,
                        fontSize: 38,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.2,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Real-time form tracking, smart nutrition and an AI coach '
                      'that knows your progress.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 15,
                        height: 1.45,
                      ),
                    ),

                    const SizedBox(height: 32),

                    // ── Mode header ─────────────────────────────────────────
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, if (current != null) current],
                      ),
                      child: Text(
                        _isLoginMode ? 'Welcome back' : 'Create your account',
                        key: ValueKey(_isLoginMode),
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // ── Google Button ───────────────────────────────────────
                    _GoogleButton(
                      isLoading: _isLoading,
                      onTap: _continueWithGoogle,
                    ),

                    const SizedBox(height: 18),

                    // ── Divider ─────────────────────────────────────────────
                    _OrDivider(),

                    const SizedBox(height: 18),

                // ── Local Account Form ────────────────────────────────────
                AutofillGroup(
                  child: Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      _InputField(
                        controller: _emailCtrl,
                        label: 'Email',
                        icon: Icons.email_outlined,
                        enabled: !_isLoading,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return 'Required';
                          final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
                          if (!emailRegex.hasMatch(v.trim())) return 'Enter a valid email';
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      _InputField(
                        controller: _passwordCtrl,
                        label: 'Password',
                        icon: Icons.lock_outline_rounded,
                        obscure: _obscurePassword,
                        enabled: !_isLoading,
                        autofillHints: [
                          _isLoginMode
                              ? AutofillHints.password
                              : AutofillHints.newPassword,
                        ],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _submitLocalAuth(),
                        validator: (v) => (v == null || v.length < 6)
                            ? 'Min 6 characters'
                            : null,
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword
                              ? 'Show password'
                              : 'Hide password',
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            color: AppColors.textSecondary,
                            size: 20,
                          ),
                          onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword),
                        ),
                      ),
                    ],
                  ),
                ),
                ),

                const SizedBox(height: 10),

                // ── Error Banner ──────────────────────────────────────────
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: _errorMessage != null
                      ? _ErrorBanner(message: _errorMessage!)
                      : const SizedBox.shrink(),
                ),

                const SizedBox(height: 18),

                // ── Primary Submit Button ─────────────────────────────────
                PrimaryButton(
                  label: _isLoginMode ? 'Log In' : 'Get Started',
                  trailingIcon: Icons.arrow_forward_rounded,
                  isLoading: _isLoading,
                  onPressed: _submitLocalAuth,
                ),

                const SizedBox(height: 22),

                // ── Mode Toggle Link ──────────────────────────────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _isLoginMode
                          ? "Don't have an account? "
                          : 'Already a member? ',
                      style: const TextStyle(
                          color: AppColors.textSecondary, fontSize: 14),
                    ),
                    GestureDetector(
                      onTap: _isLoading ? null : _toggleMode,
                      child: Text(
                        _isLoginMode ? 'Sign up' : 'Log in',
                        style: const TextStyle(
                          color: AppColors.lime,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // ── Security note ─────────────────────────────────────────
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_outline_rounded,
                        size: 13, color: AppColors.textMuted),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Your session is stored securely on this device',
                        style:
                            TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// Sub-Widgets (private, scoped to this file)
// ──────────────────────────────────────────────────────────────────────────────

class _GoogleButton extends StatelessWidget {
  final bool isLoading;
  final VoidCallback onTap;

  const _GoogleButton({required this.isLoading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: isLoading ? null : onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: AppColors.surface,
        disabledForegroundColor: AppColors.textMuted,
      ),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Google "G" drawn as text, so no image asset is needed.
          Text(
            'G',
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 19,
              color: Color(0xFF4285F4),
            ),
          ),
          SizedBox(width: 10),
          Flexible(
            child: Text(
              'Continue with Google',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        Expanded(child: Divider(color: AppColors.border, height: 1)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            'or use email',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(child: Divider(color: AppColors.border, height: 1)),
      ],
    );
  }
}

class _InputField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscure;
  final bool enabled;
  final String? Function(String?)? validator;
  final Widget? suffixIcon;
  final TextInputType keyboardType;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  const _InputField({
    this.autofillHints,
    this.textInputAction,
    this.onSubmitted,
    required this.controller,
    required this.label,
    required this.icon,
    this.obscure = false,
    this.enabled = true,
    this.validator,
    this.suffixIcon,
    this.keyboardType = TextInputType.text,
  });

  @override
  Widget build(BuildContext context) {
    // Colours, borders and fill come from AppTheme.inputDecorationTheme.
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      enabled: enabled,
      validator: validator,
      keyboardType: keyboardType,
      autofillHints: autofillHints,
      textInputAction: textInputAction,
      onFieldSubmitted: onSubmitted,
      autocorrect: false,
      enableSuggestions: !obscure,
      style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 20),
        suffixIcon: suffixIcon,
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    // liveRegion: screen readers announce the error as soon as it appears.
    return Semantics(
      key: ValueKey(message),
      liveRegion: true,
      child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadii.small),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded,
              size: 17, color: AppColors.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.danger,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
