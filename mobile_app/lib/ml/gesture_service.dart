import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart'
    show CameraImageData, CameraImageFormat, CameraImagePlane;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hand_landmarker/hand_landmarker.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import '../features/workout/workout_state_machine.dart';

/// Immutable snapshot of gesture hold & confirmation state observed by the HUD.
@immutable
class GestureHoldState {
  final bool isHolding;
  final double progress;
  final String? targetActionLabel;
  final String? lastTriggeredLabel;

  const GestureHoldState({
    this.isHolding = false,
    this.progress = 0.0,
    this.targetActionLabel,
    this.lastTriggeredLabel,
  });

  static const GestureHoldState idle = GestureHoldState();

  GestureHoldState copyWith({
    bool? isHolding,
    double? progress,
    String? targetActionLabel,
    bool clearTargetActionLabel = false,
    String? lastTriggeredLabel,
    bool clearLastTriggeredLabel = false,
  }) {
    return GestureHoldState(
      isHolding: isHolding ?? this.isHolding,
      progress: progress ?? this.progress,
      targetActionLabel: clearTargetActionLabel
          ? null
          : (targetActionLabel ?? this.targetActionLabel),
      lastTriggeredLabel: clearLastTriggeredLabel
          ? null
          : (lastTriggeredLabel ?? this.lastTriggeredLabel),
    );
  }
}

/// Ports `normalize_landmarks` from `test.py` 1-to-1:
/// 1. Expects 21 3D hand landmarks `(x, y, z)`.
/// 2. Subtracts landmark `0` (wrist) from all 21 landmarks.
/// 3. Computes the 3D Euclidean norm of shifted landmark `9` (middle MCP):
///    `palmLen = max(sqrt(x9*x9 + y9*y9 + z9*z9), 1e-6)`.
/// 4. Divides all 21 shifted `(x, y, z)` coordinates by `palmLen`.
/// 5. Flattens into an interleaved 63-element [Float32List]:
///    `[x0, y0, z0, x1, y1, z1, ..., x20, y20, z20]`.
Float32List normalizeLandmarks(List<Landmark> handLandmarks) {
  if (handLandmarks.length < 21) {
    throw ArgumentError.value(
      handLandmarks.length,
      'handLandmarks',
      'Expected 21 hand landmarks.',
    );
  }

  final wrist = handLandmarks[0];
  final shifted = Float32List(63);

  for (var i = 0; i < 21; i++) {
    final lm = handLandmarks[i];
    final base = i * 3;
    shifted[base] = lm.x - wrist.x;
    shifted[base + 1] = lm.y - wrist.y;
    shifted[base + 2] = lm.z - wrist.z;
  }

  final x9 = shifted[9 * 3];
  final y9 = shifted[9 * 3 + 1];
  final z9 = shifted[9 * 3 + 2];
  final norm9 = math.sqrt(x9 * x9 + y9 * y9 + z9 * z9);
  final palmLen = math.max(norm9, 1e-6);

  for (var i = 0; i < 63; i++) {
    shifted[i] = shifted[i] / palmLen;
  }

  return shifted;
}

/// On-device hand-gesture classifier driving [WorkoutStateMachine].
///
/// Runs MediaPipe Hand Landmarker + TFLite inference asynchronously via
/// [IsolateInterpreter] and exposes hold/confirmation UI state via [holdState]
/// (`ValueNotifier`) so the HUD updates without rebuilding `WorkoutScreen`.
class GestureService {
  static const String modelAssetPath = 'assets/models/gesture_model.tflite';
  static const String labelsAssetPath = 'assets/models/labels.txt';

  // Runtime gating constants (matching test.py with 2.5s hold & 3s cooldown).
  static const double confidenceThreshold = 0.90;
  static const double marginThreshold = 0.30;
  static const Duration holdDuration = Duration(milliseconds: 2500);
  static const Duration cooldownDuration = Duration(seconds: 3);
  static const double maxWristSpeed = 0.035;
  static const double maxWristSpeedPerSecond = maxWristSpeed * 30.0;
  static const int frameThrottleInterval = 8;
  static const Duration _toastDuration = Duration(milliseconds: 1500);

  static const List<String> _defaultLabels = [
    'thumb',
    'open',
    'peace',
    'point',
    'none',
  ];

  final WorkoutStateMachine stateMachine;
  final String Function(String exerciseKey)? exerciseNameResolver;

  final ValueNotifier<GestureHoldState> holdState =
      ValueNotifier<GestureHoldState>(GestureHoldState.idle);

  Interpreter? _interpreter;
  IsolateInterpreter? _isolateInterpreter;
  HandLandmarkerPlugin? _handLandmarker;
  StreamSubscription<List<Hand>>? _landmarkSub;

  List<String> _labels = _defaultLabels;
  bool _isAvailable = false;
  bool _disposed = false;

  int _frameCounter = 0;
  bool _isProcessingHand = false;
  bool _isRunningInference = false;

  // Runtime gating state
  String? _candidateLabel;
  DateTime? _holdStart;
  DateTime? _cooldownUntil;
  double? _prevWristX;
  double? _prevWristY;
  DateTime? _prevWristAt;
  Timer? _toastTimer;

  GestureService({
    required this.stateMachine,
    this.exerciseNameResolver,
  });

  bool get isAvailable => _isAvailable;

  /// Loads the TFLite model, labels, and MediaPipe Hand Landmarker.
  ///
  /// Wrapped in `try/catch` so failure on unsupported devices/platforms degrades
  /// gracefully without interrupting BlazePose or manual controls.
  Future<void> init() async {
    if (_disposed) return;

    try {
      // HandLandmarkerPlugin currently targets Android; degrade cleanly elsewhere.
      if (!Platform.isAndroid) {
        _isAvailable = false;
        return;
      }

      try {
        final rawLabels = await rootBundle.loadString(labelsAssetPath);
        final parsed = rawLabels
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (parsed.isNotEmpty) {
          _labels = parsed;
        }
      } catch (e) {
        debugPrint('GestureService: failed to load labels, using defaults: $e');
      }

      final interpreter = await Interpreter.fromAsset(modelAssetPath);
      _interpreter = interpreter;
      _isolateInterpreter = await IsolateInterpreter.create(
        address: interpreter.address,
        debugName: 'GestureTFLiteIsolate',
      );

      final plugin = HandLandmarkerPlugin.create(
        numHands: 1,
        minHandDetectionConfidence: 0.6,
        delegate: HandLandmarkerDelegate.cpu,
      );
      _handLandmarker = plugin;

      _landmarkSub = plugin.landmarkStream.listen(
        _onHandsDetected,
        onError: (Object error) {
          debugPrint('GestureService landmarkStream error: $error');
        },
      );

      _isAvailable = true;
    } catch (e) {
      debugPrint('GestureService disabled (graceful fallback): $e');
      _isAvailable = false;
      await _cleanupPlugins();
    }
  }

  /// Processes every 8th camera frame using CPU MediaPipe hand detection.
  ///
  /// Returns `true` when this frame was dispatched for hand detection; callers
  /// run BlazePose before this so pose tracking never drops a frame.
  bool processFrame(CameraImage image, int sensorOrientation) {
    if (_disposed || !_isAvailable || _handLandmarker == null) return false;

    _frameCounter++;
    if (_frameCounter % frameThrottleInterval != 0) return false;
    if (_isProcessingHand) return false;

    _isProcessingHand = true;
    var dispatched = false;
    try {
      final yuvImage = _asThreePlaneYuv(image);
      if (yuvImage != null) {
        _handLandmarker!.processFrame(yuvImage, sensorOrientation);
        dispatched = true;
      }
    } catch (e) {
      debugPrint('GestureService processFrame error: $e');
    } finally {
      _isProcessingHand = false;
    }
    return dispatched;
  }

  /// Adapts single-plane/two-plane NV21 frames (used by ML Kit Pose Detection)
  /// into a 3-plane YUV [CameraImage] view expected by `hand_landmarker` 3.1.0.
  CameraImage? _asThreePlaneYuv(CameraImage image) {
    if (image.planes.length >= 3) {
      return image;
    }

    final w = image.width;
    final h = image.height;
    if (w <= 0 || h <= 0) return null;

    if (image.planes.length == 1) {
      final nv21 = image.planes[0].bytes;
      final yRowStride = image.planes[0].bytesPerRow;
      final ySize = yRowStride * h;
      if (nv21.length < ySize + (w * h ~/ 2) || ySize + 2 > nv21.length) {
        return null;
      }

      // NV21 interleaves V then U: [Y..., V0, U0, V1, U1, ...].
      final vBytes = Uint8List.sublistView(nv21, ySize);
      final uBytes = Uint8List.sublistView(nv21, ySize + 1);

      return CameraImage.fromPlatformInterface(
        CameraImageData(
          format: CameraImageFormat(
            ImageFormatGroup.yuv420,
            raw: image.format.raw,
          ),
          width: w,
          height: h,
          planes: [
            CameraImagePlane(
              bytes: Uint8List.sublistView(nv21, 0, ySize),
              bytesPerRow: yRowStride,
              bytesPerPixel: 1,
            ),
            CameraImagePlane(
              bytes: uBytes,
              bytesPerRow: w,
              bytesPerPixel: 2,
            ),
            CameraImagePlane(
              bytes: vBytes,
              bytesPerRow: w,
              bytesPerPixel: 2,
            ),
          ],
        ),
      );
    }

    if (image.planes.length == 2) {
      final yPlane = image.planes[0];
      final vuPlane = image.planes[1];
      if (vuPlane.bytes.length < 2) return null;

      return CameraImage.fromPlatformInterface(
        CameraImageData(
          format: CameraImageFormat(
            ImageFormatGroup.yuv420,
            raw: image.format.raw,
          ),
          width: w,
          height: h,
          planes: [
            CameraImagePlane(
              bytes: yPlane.bytes,
              bytesPerRow: yPlane.bytesPerRow,
              bytesPerPixel: yPlane.bytesPerPixel ?? 1,
            ),
            CameraImagePlane(
              bytes: Uint8List.sublistView(vuPlane.bytes, 1),
              bytesPerRow: vuPlane.bytesPerRow,
              bytesPerPixel: vuPlane.bytesPerPixel ?? 2,
            ),
            CameraImagePlane(
              bytes: vuPlane.bytes,
              bytesPerRow: vuPlane.bytesPerRow,
              bytesPerPixel: vuPlane.bytesPerPixel ?? 2,
            ),
          ],
        ),
      );
    }

    return null;
  }

  Future<void> _onHandsDetected(List<Hand> hands) async {
    if (_disposed || !_isAvailable || _isolateInterpreter == null) return;
    if (_isRunningInference) return;

    if (hands.isEmpty || hands.first.landmarks.length < 21) {
      _resetTracking(clearWrist: true);
      return;
    }

    _isRunningInference = true;
    try {
      final handLms = hands.first.landmarks;
      final wrist = handLms[0];
      final now = DateTime.now();

      // Time-normalized stillness check on wrist (landmark 0) so throttled
      // frame intervals (~5 FPS at 6-frame throttling) don't cause false resets.
      double wristSpeedPerSec = 0.0;
      if (_prevWristX != null && _prevWristY != null && _prevWristAt != null) {
        final dx = wrist.x - _prevWristX!;
        final dy = wrist.y - _prevWristY!;
        final displacement = math.sqrt(dx * dx + dy * dy);
        final dtSeconds =
            (now.difference(_prevWristAt!).inMilliseconds / 1000.0)
                .clamp(0.016, 0.5);
        wristSpeedPerSec = displacement / dtSeconds;
      }
      _prevWristX = wrist.x;
      _prevWristY = wrist.y;
      _prevWristAt = now;

      final features = normalizeLandmarks(handLms);
      final input = [features.toList(growable: false)];
      final numClasses = _labels.length;
      final output = [List<double>.filled(numClasses, 0.0)];

      await _isolateInterpreter!.run(input, output);
      if (_disposed) return;

      _evaluateClassification(output[0], wristSpeedPerSec, now);
    } catch (e) {
      debugPrint('GestureService inference error: $e');
      _resetTracking(clearWrist: false);
    } finally {
      _isRunningInference = false;
    }
  }

  void _evaluateClassification(
    List<double> probs,
    double wristSpeedPerSec,
    DateTime now,
  ) {
    if (probs.length < 2 || probs.length != _labels.length) {
      _resetTracking(clearWrist: false);
      return;
    }

    if (_cooldownUntil != null && now.isBefore(_cooldownUntil!)) {
      _resetHold();
      return;
    }

    if (wristSpeedPerSec > maxWristSpeedPerSecond) {
      _resetHold();
      return;
    }

    // Find top-1 and top-2 probabilities
    var top1Idx = 0;
    var top2Idx = -1;
    for (var i = 1; i < probs.length; i++) {
      if (probs[i] > probs[top1Idx]) {
        top2Idx = top1Idx;
        top1Idx = i;
      } else if (top2Idx == -1 || probs[i] > probs[top2Idx]) {
        top2Idx = i;
      }
    }

    final top1Label = _labels[top1Idx];
    final top1Conf = probs[top1Idx];
    final top2Conf = top2Idx >= 0 ? probs[top2Idx] : 0.0;
    final margin = top1Conf - top2Conf;

    if (top1Label == 'none' ||
        top1Conf < confidenceThreshold ||
        margin < marginThreshold) {
      _resetHold();
      return;
    }

    final mappedEvent = _eventForLabel(top1Label);
    if (mappedEvent == null || !stateMachine.canTrigger(mappedEvent)) {
      // State-aware gating: ignore gestures invalid in the current FSM state.
      _resetHold();
      return;
    }

    if (_candidateLabel != top1Label || _holdStart == null) {
      _candidateLabel = top1Label;
      _holdStart = now;
    }

    final elapsedMs = now.difference(_holdStart!).inMilliseconds;
    final progress =
        (elapsedMs / holdDuration.inMilliseconds).clamp(0.0, 1.0);
    final holdLabel = _holdPromptForEvent(mappedEvent, stateMachine.state);

    if (elapsedMs < holdDuration.inMilliseconds) {
      holdState.value = holdState.value.copyWith(
        isHolding: true,
        progress: progress,
        targetActionLabel: holdLabel,
      );
      return;
    }

    // Hold duration reached -> fire FSM transition & enter cooldown.
    final prevState = stateMachine.state;
    final fired = stateMachine.handleEvent(mappedEvent);

    _candidateLabel = null;
    _holdStart = null;
    _cooldownUntil = now.add(cooldownDuration);

    if (fired) {
      final triggeredText = _confirmationForEvent(mappedEvent, prevState);
      holdState.value = GestureHoldState(
        isHolding: false,
        progress: 0.0,
        targetActionLabel: null,
        lastTriggeredLabel: triggeredText,
      );
      _toastTimer?.cancel();
      _toastTimer = Timer(_toastDuration, () {
        if (!_disposed) {
          holdState.value = holdState.value.copyWith(
            clearLastTriggeredLabel: true,
          );
        }
      });
    } else {
      _resetHold();
    }
  }

  WorkoutEvent? _eventForLabel(String label) {
    switch (label) {
      case 'thumb':
        return WorkoutEvent.play;
      case 'open':
        return WorkoutEvent.pause;
      case 'peace':
        return WorkoutEvent.nextExercise;
      case 'point':
        return WorkoutEvent.previousExercise;
      default:
        return null;
    }
  }

  String _holdPromptForEvent(WorkoutEvent event, WorkoutState state) {
    switch (event) {
      case WorkoutEvent.play:
        return state == WorkoutState.paused
            ? 'Hold to Resume...'
            : 'Hold to Start...';
      case WorkoutEvent.pause:
        return 'Hold to Pause...';
      case WorkoutEvent.nextExercise:
        return 'Hold for Next Exercise...';
      case WorkoutEvent.previousExercise:
        return 'Hold for Previous Exercise...';
      case WorkoutEvent.complete:
        return 'Hold to Finish...';
    }
  }

  String _confirmationForEvent(WorkoutEvent event, WorkoutState prevState) {
    final name = exerciseNameResolver?.call(stateMachine.currentExerciseKey) ??
        stateMachine.currentExerciseKey;
    switch (event) {
      case WorkoutEvent.play:
        return prevState == WorkoutState.paused ? 'Resumed' : 'Started';
      case WorkoutEvent.pause:
        return 'Paused';
      case WorkoutEvent.nextExercise:
        return 'Next: $name';
      case WorkoutEvent.previousExercise:
        return 'Prev: $name';
      case WorkoutEvent.complete:
        return 'Set Complete';
    }
  }

  void _resetTracking({required bool clearWrist}) {
    if (clearWrist) {
      _prevWristX = null;
      _prevWristY = null;
      _prevWristAt = null;
    }
    _resetHold();
  }

  void _resetHold() {
    _candidateLabel = null;
    _holdStart = null;
    if (holdState.value.isHolding || holdState.value.progress > 0.0) {
      holdState.value = holdState.value.copyWith(
        isHolding: false,
        progress: 0.0,
        clearTargetActionLabel: true,
      );
    }
  }

  Future<void> _cleanupPlugins() async {
    await _landmarkSub?.cancel();
    _landmarkSub = null;
    try {
      _handLandmarker?.dispose();
    } catch (_) {}
    _handLandmarker = null;
    try {
      await _isolateInterpreter?.close();
    } catch (_) {}
    _isolateInterpreter = null;
    try {
      _interpreter?.close();
    } catch (_) {}
    _interpreter = null;
  }

  Future<void> dispose() async {
    _disposed = true;
    _toastTimer?.cancel();
    await _cleanupPlugins();
    holdState.dispose();
  }
}

