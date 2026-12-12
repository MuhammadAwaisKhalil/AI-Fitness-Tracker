import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/storage/local_database.dart';
import '../../core/storage/plan_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ui_kit.dart';
import '../../core/utils/voice_coach.dart';
import '../../providers/chat_provider.dart';
import '../auth/services/auth_service.dart';

String _initialOf(String? email) {
  if (email == null || email.isEmpty) return 'A';
  return email[0].toUpperCase();
}

/// Round lime-outlined button with the user's initial (no photos of people).
class ProfileAvatarButton extends StatelessWidget {
  final VoidCallback onTap;

  const ProfileAvatarButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Account and settings',
      child: Material(
        color: AppColors.surface,
        shape: const CircleBorder(
          side: BorderSide(color: AppColors.border),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 46,
            height: 46,
            child: Center(
              child: Text(
                _initialOf(AuthService.instance.currentEmail),
                style: const TextStyle(
                  color: AppColors.lime,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Account sheet: who is signed in, lifetime totals and log out.
Future<void> showProfileSheet(
  BuildContext context, {
  required List<WorkoutSession> sessions,
}) {
  HapticFeedback.selectionClick();
  VoiceCoach.instance.init(); // load the saved voice setting for the switch
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) => _ProfileSheet(sessions: sessions),
  );
}

class _ProfileSheet extends StatelessWidget {
  final List<WorkoutSession> sessions;

  const _ProfileSheet({required this.sessions});

  Future<void> _confirmLogOut(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'You will need to sign in again to use the AI Coach and nutrition '
          'tracking.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
            ),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    final chat = context.read<ChatProvider>();
    final navigator = Navigator.of(context, rootNavigator: true);
    await AuthService.instance.logOut();
    chat.reset();
    PlanStore.instance.reset();
    LocalDatabase.instance.reset();
    navigator.pushNamedAndRemoveUntil('/auth', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final email = AuthService.instance.currentEmail ?? 'Signed in';
    final minutes =
        sessions.fold<int>(0, (sum, s) => sum + s.durationSeconds) ~/ 60;
    final kcal = sessions.fold<double>(0, (sum, s) => sum + s.caloriesBurned);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        20 + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.lime,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  _initialOf(AuthService.instance.currentEmail),
                  style: const TextStyle(
                    color: AppColors.onLime,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Your account',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: StatTile(
                  icon: Icons.fitness_center_rounded,
                  value: '${sessions.length}',
                  label: 'Sessions',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(
                  icon: Icons.timer_outlined,
                  value: '$minutes',
                  unit: 'min',
                  label: 'Active',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(
                  icon: Icons.local_fire_department_rounded,
                  value: kcal.toStringAsFixed(0),
                  unit: 'kcal',
                  label: 'Burned',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const _VoiceFeedbackTile(),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => _confirmLogOut(context),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.danger,
              side: BorderSide(color: AppColors.danger.withValues(alpha: 0.4)),
            ),
            icon: const Icon(Icons.logout_rounded, size: 20),
            label: const Text('Log out'),
          ),
        ],
      ),
    );
  }
}

class _VoiceFeedbackTile extends StatelessWidget {
  const _VoiceFeedbackTile();

  @override
  Widget build(BuildContext context) {
    final coach = VoiceCoach.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: coach.voiceEnabled,
      builder: (_, on, __) => AppCard(
        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
        child: SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: on,
          onChanged: coach.setVoiceEnabled,
          activeThumbColor: AppColors.onLime,
          activeTrackColor: AppColors.lime,
          secondary: IconBadge(
            icon: on
                ? Icons.record_voice_over_rounded
                : Icons.voice_over_off_rounded,
            size: 40,
          ),
          title: const Text(
            'Voice feedback',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: const Text(
            'Counts reps and calls out form tips during workouts',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
          ),
        ),
      ),
    );
  }
}
