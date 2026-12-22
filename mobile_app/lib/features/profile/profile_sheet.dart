import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/services/notification_service.dart';
import '../../core/storage/local_database.dart';
import '../../core/storage/plan_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ui_kit.dart';
import '../../core/utils/voice_coach.dart';
import '../../providers/chat_provider.dart';
import '../../services/api_service.dart';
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
  NotificationService.instance.init();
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
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        20 +
            MediaQuery.of(context).padding.bottom +
            MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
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
          const SizedBox(height: 12),
          const _RemindersTile(),
          const SizedBox(height: 12),
          const _BodyProfileTile(),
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

class _RemindersTile extends StatelessWidget {
  const _RemindersTile();

  String _format(BuildContext context, TimeOfDay t) => t.format(context);

  @override
  Widget build(BuildContext context) {
    final service = NotificationService.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: service.enabled,
      builder: (_, on, __) => AppCard(
        padding: const EdgeInsets.fromLTRB(14, 6, 8, 8),
        child: Column(
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: on,
              onChanged: service.setEnabled,
              activeThumbColor: AppColors.onLime,
              activeTrackColor: AppColors.lime,
              secondary: IconBadge(
                icon: on
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_off_rounded,
                size: 40,
              ),
              title: const Text(
                'Daily reminders',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: const Text(
                'Morning plan nudge and nightly progress check-in',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
              ),
            ),
            if (on)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 6, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: ValueListenableBuilder<TimeOfDay>(
                        valueListenable: service.morningTime,
                        builder: (ctx, time, __) => OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: ctx,
                              initialTime: time,
                            );
                            if (picked != null) {
                              await service.setMorningTime(picked);
                            }
                          },
                          icon: const Icon(Icons.wb_sunny_outlined, size: 16),
                          label: Text('AM ${_format(ctx, time)}'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ValueListenableBuilder<TimeOfDay>(
                        valueListenable: service.nightTime,
                        builder: (ctx, time, __) => OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: ctx,
                              initialTime: time,
                            );
                            if (picked != null) {
                              await service.setNightTime(picked);
                            }
                          },
                          icon: const Icon(Icons.nightlight_outlined, size: 16),
                          label: Text('PM ${_format(ctx, time)}'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BodyProfileTile extends StatefulWidget {
  const _BodyProfileTile();

  @override
  State<_BodyProfileTile> createState() => _BodyProfileTileState();
}

class _BodyProfileTileState extends State<_BodyProfileTile> {
  final _formKey = GlobalKey<FormState>();
  final _weightCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _ageCtrl = TextEditingController();
  final _goalCtrl = TextEditingController();
  final _medicalCtrl = TextEditingController();
  String? _sex;
  String? _activityLevel;
  bool _expanded = false;
  bool _loading = false;
  bool _saving = false;
  bool _loaded = false;

  @override
  void dispose() {
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _ageCtrl.dispose();
    _goalCtrl.dispose();
    _medicalCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loaded || _loading || !AuthService.instance.isLoggedIn) return;
    setState(() => _loading = true);
    try {
      final p = await ApiService.instance.fetchUserProfile();
      if (!mounted) return;
      _weightCtrl.text = p.weightKg != null
          ? (p.weightKg! % 1 == 0
              ? p.weightKg!.toInt().toString()
              : p.weightKg!.toString())
          : '';
      _heightCtrl.text = p.heightCm != null
          ? (p.heightCm! % 1 == 0
              ? p.heightCm!.toInt().toString()
              : p.heightCm!.toString())
          : '';
      _ageCtrl.text = p.age?.toString() ?? '';
      _goalCtrl.text = p.fitnessGoal ?? '';
      _medicalCtrl.text = p.medicalConditions ?? '';
      _sex = p.sex;
      _activityLevel = p.activityLevel;
      _loaded = true;
    } catch (_) {
      // Allow manual entry even if initial fetch fails.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final weight = double.parse(_weightCtrl.text.trim());
      final height = double.parse(_heightCtrl.text.trim());
      final age = int.tryParse(_ageCtrl.text.trim());
      final goal = _goalCtrl.text.trim();
      final medical = _medicalCtrl.text.trim();
      await ApiService.instance.updateUserProfile(
        weightKg: weight,
        heightCm: height,
        age: age,
        sex: _sex,
        activityLevel: _activityLevel,
        fitnessGoal: goal.isEmpty ? 'General fitness' : goal,
        medicalConditions: medical.isEmpty ? null : medical,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _expanded = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Body metrics saved')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () {
              setState(() => _expanded = !_expanded);
              if (_expanded) _load();
            },
            borderRadius: BorderRadius.circular(AppRadii.small),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const IconBadge(icon: Icons.monitor_weight_outlined, size: 40),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Body metrics',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Used for calorie burn and AI coaching',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Form(
                key: _formKey,
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _weightCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration:
                                const InputDecoration(labelText: 'Weight (kg)'),
                            validator: (v) {
                              final w = double.tryParse(v?.trim() ?? '');
                              if (w == null || w < 25 || w > 350) {
                                return '25-350';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            controller: _heightCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration:
                                const InputDecoration(labelText: 'Height (cm)'),
                            validator: (v) {
                              final h = double.tryParse(v?.trim() ?? '');
                              if (h == null || h < 100 || h > 250) {
                                return '100-250';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            controller: _ageCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Age'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _goalCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Fitness goal',
                        hintText: 'e.g. Build strength, lose fat',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _medicalCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Injuries / conditions (optional)',
                        hintText: 'e.g. Lower back soreness',
                      ),
                    ),
                    const SizedBox(height: 12),
                    PrimaryButton(
                      label: 'Save Metrics',
                      isLoading: _saving,
                      onPressed: _save,
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
