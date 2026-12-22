import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/ui_kit.dart';
import '../../../core/utils/voice_coach.dart';
import 'package:flutter/services.dart';

import '../../../core/storage/local_database.dart';
import '../../../core/utils/camera_utils.dart';
import '../../../ml/form_rules.dart';
import '../../../ml/gesture_service.dart';
import '../../../ml/models/exercise_spec.dart';
import '../../../ml/pose_service.dart';
import '../../../ml/rep_counter.dart';
import '../../auth/services/auth_service.dart';
import '../../../services/api_service.dart';
import '../workout_state_machine.dart';
import '../widgets/control_buttons.dart';
import '../widgets/hud_overlay.dart';
import '../widgets/movement_simulation_box.dart';
import '../widgets/skeleton_painter.dart';
import '../widgets/range_gauge.dart';
import '../widgets/workout_summary_dialog.dart';
import '../pose_view.dart';

/// Focused, full-screen AI Workout Session.
/// Turns on the hardware camera ONLY during the active workout, provides
/// a 3-2-1 countdown on entry, and cleanly shuts off the camera on exit.
class WorkoutScreen extends StatefulWidget {
  final String initialExerciseKey;

  const WorkoutScreen({
    Key? key,
    this.initialExerciseKey = '1',
  }) : super(key: key);

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen>
    with WidgetsBindingObserver {
  CameraController? _cameraController;
  List<CameraDescription> _availableCameras = [];
  int _cameraIndex = 0;

  late PoseService _poseService;
  late RepCounter _repCounter;
  late String _selectedExerciseKey;
  late final WorkoutStateMachine _stateMachine;
  late final GestureService _gestureService;

  bool _isCameraInitialized = false;
  bool _isProcessingFrame = false;
  bool _isSwitchingCamera = false;
  String? _errorMessage;

  // Mirror Reflection Mode
  bool _isMirrored = true;

  // Focus Mode: Minimize workout HUD & controls to see user clearly
  bool _isMinimized = false;

  // MoCap Box Maximized Mode: Expand avatar stage to center
  bool _mocapExpanded = false;
  bool _showMocap = true;

  // Full-screen skeleton overlay
  bool _showSkeleton = true;
  final ValueNotifier<bool> _showSetupTipsNotifier = ValueNotifier<bool>(true);

  // Pre-Workout Countdown (3, 2, 1, GO!)
  int _countdownSeconds = 3;
  bool _isCountingDown = true;
  Timer? _countdownTimer;

  // Visual cues for exercise switching

  // Toast / feedback message when toggling mirror
  String? _mirrorToast;
  Timer? _mirrorToastTimer;

  final PoseSmoother _smoother = PoseSmoother();
  PoseView _pose = PoseView.empty;
  final ValueNotifier<_PoseFrameState> _poseFrameNotifier =
      ValueNotifier<_PoseFrameState>(const _PoseFrameState());
  final ValueNotifier<int> _repsNotifier = ValueNotifier<int>(0);

  void _publishPoseFrame([PoseView? nextPose]) {
    if (nextPose != null) _pose = nextPose;
    _poseFrameNotifier.value = _PoseFrameState(
      pose: _pose,
      frameSeq: _poseFrameNotifier.value.frameSeq + 1,
    );
  }

  bool get _isFrontCamera =>
      _cameraController?.description.lensDirection == CameraLensDirection.front;

  /// The camera plugin already shows the front camera like a mirror (the
  /// same assumption ML Kit's own Flutter sample makes). The preview is only
  /// flipped when that differs from what the user picked.
  bool get _flipPreview => _isFrontCamera != _isMirrored;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedExerciseKey = widget.initialExerciseKey;
    _poseService = PoseService();
    _repCounter = RepCounter(exercises[_selectedExerciseKey] ?? exercises['1']!);
    if (AuthService.instance.isLoggedIn) {
      ApiService.instance.fetchUserProfile().then((prof) {
        if (mounted && prof.weightKg != null && prof.weightKg! > 0) {
          _repCounter.userWeightKg = prof.weightKg!;
        }
      }).catchError((_) {});
    }
    _stateMachine = WorkoutStateMachine(
      exerciseKeys: exercises.keys.toList(),
      initialExerciseKey: _selectedExerciseKey,
      onTransition: _handleFsmTransition,
    );
    _gestureService = GestureService(
      stateMachine: _stateMachine,
      exerciseNameResolver: (key) => exercises[key]?.name ?? key,
    );
    unawaited(_gestureService.init());
    VoiceCoach.instance.init(); // loads the on/off setting, warms up speech
    // Opening the camera blocks the platform thread for a moment; doing it
    // while the page slides in made the transition freeze. Wait for it.
    WidgetsBinding.instance.addPostFrameCallback((_) => _initAfterTransition());
  }

  bool _countdownStarted = false;

  void _initAfterTransition() {
    if (!mounted) return;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.isCompleted) {
      _initCamera();
      return;
    }
    void listener(AnimationStatus status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        anim.removeStatusListener(listener);
        if (mounted && status == AnimationStatus.completed) _initCamera();
      }
    }

    anim.addStatusListener(listener);
  }

  void _startPreWorkoutCountdown() {
    _countdownTimer?.cancel();
    _countdownSeconds = 3;
    _isCountingDown = true;
    VoiceCoach.instance.onCountdown(_countdownSeconds);

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_countdownSeconds > 1) {
        HapticFeedback.selectionClick();
        setState(() => _countdownSeconds--);
        VoiceCoach.instance.onCountdown(_countdownSeconds);
      } else {
        timer.cancel();
        setState(() => _isCountingDown = false);
        _stateMachine.play();
      }
    });
  }

  void _handleFsmTransition(
    WorkoutState from,
    WorkoutState to,
    WorkoutEvent event,
    String exerciseKey,
  ) {
    if (!mounted) return;

    if (to == WorkoutState.paused) {
      _smoother.reset();
      _publishPoseFrame(PoseView.empty);
    }

    if (event == WorkoutEvent.nextExercise ||
        event == WorkoutEvent.previousExercise) {
      final spec = exercises[exerciseKey];
      if (spec != null) {
        _saveCurrentProgressBeforeSwitch();
        setState(() {
          _selectedExerciseKey = exerciseKey;
          _repCounter.switchExercise(spec);
          _showSetupTipsNotifier.value = true;
          _repsNotifier.value = 0;
          _smoother.reset();
          _publishPoseFrame(PoseView.empty);
        });
      }
    }

    VoiceCoach.instance.onWorkoutTransition(
      from: from,
      to: to,
      event: event,
      exerciseName: exercises[exerciseKey]?.name,
    );
  }

  void _saveCurrentProgressBeforeSwitch() {
    final prevReps = _repCounter.reps;
    final prevDuration = _repCounter.durationSeconds;
    final prevSpec = _repCounter.spec;
    final hasValidWork = prevSpec.isHoldBased ? prevDuration >= 5 : prevReps > 0;
    if (!hasValidWork) return;
    final session = WorkoutSession(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      exerciseName: prevSpec.name,
      totalReps: prevReps,
      goodReps: _repCounter.goodReps,
      partialReps: _repCounter.partialReps,
      durationSeconds: prevDuration,
      formScore: _repCounter.formScore,
      caloriesBurned: _repCounter.caloriesBurned,
      timestamp: DateTime.now(),
      summaryFeedback: prevReps > 0
          ? 'Auto-saved $prevReps ${prevSpec.isHoldBased ? "seconds" : "reps"} on exercise switch.'
          : 'Auto-saved ${prevDuration}s set on exercise switch.',
    );
    unawaited(LocalDatabase.instance.saveSession(session));

    final unit = prevSpec.isHoldBased ? 's' : (prevReps == 1 ? ' rep' : ' reps');
    final summary = prevReps > 0 ? '$prevReps$unit' : '${prevDuration}s';
    _toast('Saved ${prevSpec.name} ($summary)');
  }

  void _toggleMirror() {
    HapticFeedback.selectionClick();
    setState(() {
      _isMirrored = !_isMirrored;
      _mirrorToast = _isMirrored
          ? 'Mirror on: moves like a reflection'
          : 'Mirror off: true camera view';
    });

    _mirrorToastTimer?.cancel();
    _mirrorToastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _mirrorToast = null);
      }
    });
  }

  void _toggleMocapExpanded() {
    HapticFeedback.selectionClick();
    setState(() {
      _mocapExpanded = !_mocapExpanded;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _mirrorToastTimer?.cancel();
    VoiceCoach.instance.stop();

    final ctrl = _cameraController;
    _cameraController = null;
    _isCameraInitialized = false;

    _disposeController(ctrl);
    _poseFrameNotifier.dispose();
    _showSetupTipsNotifier.dispose();
    _repsNotifier.dispose();
    _gestureService.dispose();
    _stateMachine.dispose();
    _poseService.dispose();
    super.dispose();
  }

  Future<void> _disposeController(CameraController? ctrl) async {
    if (ctrl == null) return;
    try {
      if (ctrl.value.isInitialized && ctrl.value.isStreamingImages) {
        await ctrl.stopImageStream();
      }
    } catch (_) {}
    try {
      await ctrl.dispose();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final ctrl = _cameraController;
    if (ctrl == null || !ctrl.value.isInitialized) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (ctrl.value.isStreamingImages) {
        ctrl.stopImageStream().catchError((_) {});
      }
    } else if (state == AppLifecycleState.resumed) {
      _startCameraStream();
    }
  }

  Future<void> _initCamera() async {
    try {
      _availableCameras = await availableCameras();
      if (_availableCameras.isEmpty) {
        if (mounted) {
          setState(() => _errorMessage = 'No camera found on this device.');
        }
        return;
      }

      final frontIndex = _availableCameras.indexWhere(
        (cam) => cam.lensDirection == CameraLensDirection.front,
      );
      _cameraIndex = frontIndex != -1 ? frontIndex : 0;

      await _setupCameraController(_availableCameras[_cameraIndex]);
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Failed to initialize camera: $e');
      }
    }
  }

  Future<void> _setupCameraController(
      CameraDescription cameraDescription) async {
    final controller = CameraController(
      cameraDescription,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.nv21
          : ImageFormatGroup.bgra8888,
    );

    _cameraController = controller;

    try {
      await controller.initialize();
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Camera initialization failed: $e');
      }
      return;
    }

    if (!mounted) {
      await controller.dispose();
      return;
    }

    setState(() {
      _isCameraInitialized = true;
      _isMirrored =
          cameraDescription.lensDirection == CameraLensDirection.front;
    });
    // Count down only once the user can see themselves (not on camera switch).
    if (!_countdownStarted) {
      _countdownStarted = true;
      _startPreWorkoutCountdown();
    }

    _startCameraStream();
  }

  void _startCameraStream() {
    final ctrl = _cameraController;
    if (ctrl == null ||
        !ctrl.value.isInitialized ||
        ctrl.value.isStreamingImages) {
      return;
    }

    ctrl.startImageStream((CameraImage image) {
      if (!identical(ctrl, _cameraController)) return;
      if (_isProcessingFrame || _isCountingDown) return;
      _isProcessingFrame = true;

      _processCameraImage(image, ctrl).then((_) {
        _isProcessingFrame = false;
      }).catchError((_) {
        _isProcessingFrame = false;
      });
    });
  }

  Future<void> _processCameraImage(
      CameraImage image, CameraController capturedCtrl) async {
    if (!identical(capturedCtrl, _cameraController)) return;

    // Skip pose detection and rep/form feedback while paused/ready, but still
    // run GestureService so hands-free play/resume responds within <1 second.
    if (!_stateMachine.isPlaying) {
      try {
        _gestureService.processFrame(
          image,
          capturedCtrl.description.sensorOrientation,
        );
      } catch (_) {}
      return;
    }

    final inputImage = CameraUtils.inputImageFromCameraImage(
      image: image,
      camera: capturedCtrl.description,
      deviceOrientation: DeviceOrientation.portraitUp,
    );

    if (inputImage != null) {
      final result = await _poseService.processImage(inputImage);

      if (!mounted || !identical(capturedCtrl, _cameraController)) return;
      if (!_stateMachine.isPlaying) return;

      final upright = uprightImageSize(
        rawSize: Size(image.width.toDouble(), image.height.toDouble()),
        sensorOrientation: capturedCtrl.description.sensorOrientation,
        isAndroid: Platform.isAndroid,
      );
      _pose = result.poses.isNotEmpty
          ? _smoother.updateFromPose(result.poses.first, upright)
          : _smoother.update(result.joints, upright);
      _repCounter.update(result.joints);
      _publishPoseFrame();

      if (_showSetupTipsNotifier.value && _repCounter.stage != 'waiting') {
        _showSetupTipsNotifier.value = false;
      }
      if (_repCounter.reps != _repsNotifier.value) {
        _repsNotifier.value = _repCounter.reps;
      }
    }

    // Dispatch throttled gesture check AFTER pose publishing so BlazePose
    // never drops frames on gesture intervals.
    try {
      _gestureService.processFrame(
        image,
        capturedCtrl.description.sensorOrientation,
      );
    } catch (_) {}
  }

  void _onReset() {
    HapticFeedback.lightImpact();
    _repCounter.reset();
    _repsNotifier.value = 0;
    _publishPoseFrame();
  }

  void _onToggleMinimize() {
    HapticFeedback.selectionClick();
    setState(() {
      _isMinimized = !_isMinimized;
    });
  }

  void _onFinishSet() {
    final currentSpec = exercises[_selectedExerciseKey]!;
    _stateMachine.complete();
    VoiceCoach.instance.onSetFinished(
      _repCounter.reps,
      currentSpec.isHoldBased,
    );
    showDialog(
      context: context,
      // Tapping outside used to close the dialog and silently drop the set;
      // the user now picks Save or Discard explicitly.
      barrierDismissible: false,
      builder: (ctx) => WorkoutSummaryDialog(
        exerciseName: currentSpec.name,
        totalReps: _repCounter.reps,
        goodReps: _repCounter.goodReps,
        partialReps: _repCounter.partialReps,
        durationSeconds: _repCounter.durationSeconds,
        formScore: _repCounter.formScore,
        caloriesBurned: _repCounter.caloriesBurned,
        onSaved: () {
          _repCounter.reset();
          _repsNotifier.value = 0;
          _publishPoseFrame();
        },
      ),
    ).then((_) {
      if (mounted) {
        _stateMachine.resetToState(WorkoutState.playing);
      }
    });
  }

  Future<void> _onExitWorkout() async {
    if (_repCounter.reps > 0) {
      final shouldExit = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('End this set?'),
          content: Text(
            'You did ${_repCounter.reps} reps of '
            '${exercises[_selectedExerciseKey]?.name ?? 'this exercise'}. '
            'Save them first, or leave without saving?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true), // Discard and exit
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
              ),
              child: const Text('Discard'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 18),
              ),
              onPressed: () {
                Navigator.pop(ctx, false);
                _onFinishSet();
              },
              child: const Text('Review & Save'),
            ),
          ],
        ),
      );

      if (shouldExit == true && mounted) {
        Navigator.pop(context);
      }
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _onSwitchCamera() async {
    if (_isSwitchingCamera || _availableCameras.length < 2) return;

    setState(() {
      _isSwitchingCamera = true;
      _isCameraInitialized = false;
      _pose = PoseView.empty;
      _smoother.reset();
      _isProcessingFrame = false;
    });
    _publishPoseFrame();

    final oldCtrl = _cameraController;
    _cameraController = null;
    await _disposeController(oldCtrl);

    _cameraIndex = (_cameraIndex + 1) % _availableCameras.length;

    if (!mounted) return;
    await _setupCameraController(_availableCameras[_cameraIndex]);

    if (mounted) {
      setState(() => _isSwitchingCamera = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const IconBadge(
                    icon: Icons.no_photography_outlined,
                    size: 72,
                    color: AppColors.danger,
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    "Camera isn't available",
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Form tracking needs the camera. Check that camera access '
                    'is allowed for this app in your phone settings.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 24),
                  PrimaryButton(
                    label: 'Back to Home',
                    leadingIcon: Icons.arrow_back_rounded,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (!_isCameraInitialized || _cameraController == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BrandMark(size: 64, glow: true, animate: true),
              const SizedBox(height: 28),
              const SizedBox(
                width: 140,
                child: LinearProgressIndicator(minHeight: 3),
              ),
              const SizedBox(height: 16),
              Text(
                _isSwitchingCamera ? 'Switching camera...' : 'Starting camera...',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 20),
              TextButton(
                onPressed: () => Navigator.pop(context),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textSecondary,
                ),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      );
    }

    final ctrl = _cameraController!;
    final spec = exercises[_selectedExerciseKey]!;
    final media = MediaQuery.of(context);
    final pad = media.padding;
    final compact = media.size.height < 700;
    final mocapSize = compact ? const Size(118, 158) : const Size(132, 178);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onExitWorkout();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: ValueListenableBuilder<WorkoutState>(
          valueListenable: _stateMachine.stateNotifier,
          builder: (context, workoutState, _) {
            final isActive = workoutState == WorkoutState.playing;
            final isPaused = workoutState == WorkoutState.paused;
            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. Camera filling the screen, with the skeleton drawn only
                //    while actively exercising (hidden when paused).
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _isMinimized ? _onToggleMinimize : null,
                  child: _CameraStage(
                    controller: ctrl,
                    flipPreview: _flipPreview,
                    overlay: (_showSkeleton && isActive)
                        ? (visible) => ValueListenableBuilder<_PoseFrameState>(
                              valueListenable: _poseFrameNotifier,
                              builder: (context, frameState, _) => CustomPaint(
                                painter: SkeletonPainter(
                                  pose: frameState.pose,
                                  mirror: _isMirrored,
                                  chain: _repCounter.trackedChain,
                                  angle: _repCounter.angle,
                                  visible: visible,
                                ),
                              ),
                            )
                        : null,
                  ),
                ),

                // 2. Soft top and bottom shades so the HUD reads on any scene.
                const IgnorePointer(child: _EdgeShade()),

                // 2b. Paused state border & subtle resume notice.
                PausedOverlayIndicator(
                    stateListenable: _stateMachine.stateNotifier),

                // 3. HUD.
                if (!_isMinimized && !_mocapExpanded) ...[
                  Positioned(
                    top: pad.top + 10,
                    left: 12,
                    right: 12,
                    child: WorkoutTopBar(
                      spec: spec,
                      onClose: _onExitWorkout,
                      onPickExercise: _pickExercise,
                      onFocus: _onToggleMinimize,
                      menu: _buildMenu(),
                    ),
                  ),
                  Positioned(
                    top: pad.top + 66,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: WorkoutStateBadge(
                        stateListenable: _stateMachine.stateNotifier,
                      ),
                    ),
                  ),
                  Positioned(
                    top: pad.top + 68,
                    left: 12,
                    child: ValueListenableBuilder<_PoseFrameState>(
                      valueListenable: _poseFrameNotifier,
                      builder: (context, _, __) =>
                          RepPanel(counter: _repCounter),
                    ),
                  ),
                  if (!isPaused) ...[
                    Positioned(
                      top: pad.top + 68,
                      right: 12,
                      child: ValueListenableBuilder<_PoseFrameState>(
                        valueListenable: _poseFrameNotifier,
                        builder: (context, _, __) =>
                            FormRing(counter: _repCounter),
                      ),
                    ),
                    Positioned(
                      top: pad.top + 160,
                      right: 30,
                      height: compact ? 150 : 200,
                      child: ValueListenableBuilder<_PoseFrameState>(
                        valueListenable: _poseFrameNotifier,
                        builder: (context, _, __) {
                          if (spec.isHoldBased && _repCounter.angle == null) {
                            return const SizedBox.shrink();
                          }
                          return RangeGauge(counter: _repCounter);
                        },
                      ),
                    ),
                    if (!_isCountingDown)
                      Positioned(
                        left: 12,
                        right: 12,
                        top: pad.top + (compact ? 176 : 196),
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _showSetupTipsNotifier,
                          builder: (context, showTips, _) => showTips
                              ? FadeSlideIn(
                                  child: SetupCard(
                                    spec: spec,
                                    onDismiss: () =>
                                        _showSetupTipsNotifier.value = false,
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                  ],
                ],

                // 4. Motion capture panel (only during active exercise).
                if (_showMocap && !_isMinimized && isActive)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    left: _mocapExpanded
                        ? 12
                        : media.size.width - mocapSize.width - 12,
                    right: 12,
                    top: _mocapExpanded
                        ? pad.top + 12
                        : media.size.height -
                            pad.bottom -
                            mocapSize.height -
                            (compact ? 150 : 166),
                    bottom: _mocapExpanded
                        ? pad.bottom + 12
                        : pad.bottom + (compact ? 150 : 166),
                    child: ValueListenableBuilder<_PoseFrameState>(
                      valueListenable: _poseFrameNotifier,
                      builder: (context, frameState, _) => MocapView(
                        pose: frameState.pose,
                        counter: _repCounter,
                        mirror: _isMirrored,
                        expanded: _mocapExpanded,
                        onToggleExpand: _toggleMocapExpanded,
                        onHide: () => setState(() => _showMocap = false),
                      ),
                    ),
                  ),

                // 5. Feedback (active only) and standard controls.
                if (!_isMinimized && !_mocapExpanded)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: pad.bottom + 14,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isPaused) ...[
                          ValueListenableBuilder<_PoseFrameState>(
                            valueListenable: _poseFrameNotifier,
                            builder: (context, _, __) =>
                                FeedbackBanner(counter: _repCounter),
                          ),
                          const SizedBox(height: 10),
                        ],
                        WorkoutBottomBar(
                          counter: _repCounter,
                          stateMachine: _stateMachine,
                          repsListenable: _repsNotifier,
                          onReset: _onReset,
                          onFinishSet: _onFinishSet,
                          mocapVisible: _showMocap,
                          onToggleMocap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _showMocap = !_showMocap);
                          },
                        ),
                      ],
                    ),
                  ),

                // 6. Focus mode: only the count and (when active) feedback line.
                if (_isMinimized) ...[
                  Positioned(
                    top: pad.top + 12,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: ValueListenableBuilder<_PoseFrameState>(
                        valueListenable: _poseFrameNotifier,
                        builder: (context, _, __) => FocusPill(
                          counter: _repCounter,
                          onExit: _onToggleMinimize,
                        ),
                      ),
                    ),
                  ),
                  if (!isPaused)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: pad.bottom + 14,
                      child: ValueListenableBuilder<_PoseFrameState>(
                        valueListenable: _poseFrameNotifier,
                        builder: (context, _, __) =>
                            FeedbackBanner(counter: _repCounter),
                      ),
                    ),
                ],

                // 7. Short toast for view changes.
                Positioned(
                  top: pad.top + 70,
                  left: 40,
                  right: 40,
                  child: IgnorePointer(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: _mirrorToast == null
                          ? const SizedBox.shrink()
                          : GlassPanel(
                              key: ValueKey(_mirrorToast),
                              radius: 999,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 10),
                              borderColor:
                                  AppColors.lime.withValues(alpha: 0.5),
                              child: Text(
                                _mirrorToast!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                    ),
                  ),
                ),

                // 7b. Gesture hold progress bar & confirmation toast.
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: pad.bottom + (_isMinimized ? 86 : 150),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureConfirmationToast(
                        holdListenable: _gestureService.holdState,
                      ),
                      const SizedBox(height: 8),
                      GestureHoldProgressPill(
                        holdListenable: _gestureService.holdState,
                      ),
                    ],
                  ),
                ),

                // 8. Countdown.
                if (_isCountingDown) _buildCountdown(spec),
              ],
            );
          },
        ),
      ),
    );
  }

  void _pickExercise() {
    HapticFeedback.selectionClick();
    showExercisePicker(
      context,
      exercises: exercises,
      selectedKey: _selectedExerciseKey,
      hasProgress: _repCounter.reps > 0,
      onSelected: (key) {
        _stateMachine.selectExerciseByKey(key);
      },
    );
  }

  void _toast(String text) {
    setState(() => _mirrorToast = text);
    _mirrorToastTimer?.cancel();
    _mirrorToastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _mirrorToast = null);
    });
  }

  Widget _buildMenu() {
    return PopupMenuButton<String>(
      tooltip: 'View options',
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.border),
      ),
      offset: const Offset(0, 54),
      onSelected: (v) {
        HapticFeedback.selectionClick();
        switch (v) {
          case 'mirror':
            _toggleMirror();
          case 'skeleton':
            setState(() => _showSkeleton = !_showSkeleton);
            _toast(_showSkeleton ? 'Skeleton on' : 'Skeleton off');
          case 'mocap':
            setState(() => _showMocap = !_showMocap);
          case 'focus':
            _onToggleMinimize();
          case 'flip':
            _onSwitchCamera();
        }
      },
      itemBuilder: (_) => [
        _menuItem('mirror', Icons.flip_rounded, 'Mirror view', _isMirrored),
        _menuItem('skeleton', Icons.timeline_rounded, 'Skeleton on camera',
            _showSkeleton),
        _menuItem('mocap', Icons.view_in_ar_rounded, 'Motion capture panel',
            _showMocap),
        _menuItem('focus', Icons.center_focus_strong_rounded, 'Focus mode',
            null),
        if (_availableCameras.length > 1)
          _menuItem('flip', Icons.cameraswitch_rounded, 'Switch camera', null),
      ],
      child: const IgnorePointer(
        child: GlassIconButton(
          icon: Icons.tune_rounded,
          tooltip: 'View options',
          onPressed: null,
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuItem(
      String value, IconData icon, String label, bool? checked) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label,
                style: const TextStyle(color: AppColors.textPrimary)),
          ),
          if (checked != null)
            Icon(
              checked
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: checked ? AppColors.lime : AppColors.textMuted,
            ),
        ],
      ),
    );
  }

  Widget _buildCountdown(ExerciseSpec spec) {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.72),
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                spec.name.toUpperCase(),
                style: const TextStyle(
                  color: AppColors.lime,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2.0,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: 140,
                height: 140,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    TweenAnimationBuilder<double>(
                      key: ValueKey(_countdownSeconds),
                      tween: Tween(begin: 1, end: 0),
                      duration: const Duration(seconds: 1),
                      builder: (context, v, _) => SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: v,
                          strokeWidth: 7,
                          strokeCap: StrokeCap.round,
                          color: AppColors.lime,
                          backgroundColor: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      transitionBuilder: (child, anim) => ScaleTransition(
                        scale: Tween(begin: 1.6, end: 1.0).animate(
                          CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
                        ),
                        child: FadeTransition(opacity: anim, child: child),
                      ),
                      child: Text(
                        '$_countdownSeconds',
                        key: ValueKey(_countdownSeconds),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 60,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Text(
                spec.setupInstruction,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Prop your phone up and step back',
                style: TextStyle(color: Colors.white60, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Camera preview scaled to cover the screen (no letterbox bars). The
/// [overlay] shares the preview's box, so it lines up pixel for pixel.
class _CameraStage extends StatelessWidget {
  final CameraController controller;
  final bool flipPreview;
  /// Builds the overlay; receives the part of the preview box that is
  /// actually on screen after the cover crop, so labels can stay visible.
  final Widget Function(Rect visible)? overlay;

  const _CameraStage({
    required this.controller,
    required this.flipPreview,
    this.overlay,
  });

  @override
  Widget build(BuildContext context) {
    final preview = controller.value.previewSize;
    // previewSize is reported landscape; the app runs in portrait.
    final w = preview == null ? 3.0 : math.min(preview.width, preview.height);
    final h = preview == null ? 4.0 : math.max(preview.width, preview.height);
    return LayoutBuilder(
      builder: (context, box) {
        var visible = Rect.fromLTWH(0, 0, w, h);
        if (box.hasBoundedWidth && box.hasBoundedHeight) {
          final s = math.max(box.maxWidth / w, box.maxHeight / h);
          visible = Rect.fromCenter(
            center: Offset(w / 2, h / 2),
            width: box.maxWidth / s,
            height: box.maxHeight / s,
          );
        }
        return _stage(w, h, visible);
      },
    );
  }

  Widget _stage(double w, double h, Rect visible) {
    final overlay = this.overlay;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: Transform.flip(
                  flipX: flipPreview,
                  child: CameraPreview(controller),
                ),
              ),
              if (overlay != null) RepaintBoundary(child: overlay(visible)),
            ],
          ),
        ),
      ),
    );
  }
}

class _EdgeShade extends StatelessWidget {
  const _EdgeShade();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x99000000),
            Color(0x00000000),
            Color(0x00000000),
            Color(0xB3000000),
          ],
          stops: [0, 0.22, 0.62, 1],
        ),
      ),
    );
  }
}

class _PoseFrameState {
  final PoseView pose;
  final int frameSeq;

  const _PoseFrameState({
    this.pose = PoseView.empty,
    this.frameSeq = 0,
  });
}
