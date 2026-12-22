import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:mobile_app/features/workout/pose_view.dart';

void main() {
  group('PoseSmoother', () {
    test('tracks fast movement tightly with bounded velocity lead', () {
      final smoother = PoseSmoother();
      const uprightSize = Size(480, 640);

      final first = smoother.update({
        'left_wrist': {'x': 240.0, 'y': 320.0, 'visibility': 0.95},
      }, uprightSize);
      expect(first['left_wrist']!.dx, closeTo(0.5, 1e-6));
      expect(first['left_wrist']!.dy, closeTo(0.5, 1e-6));

      // Move wrist upward fast by 0.10 normalized height (64px) -> lead capped at 0.025.
      final second = smoother.update({
        'left_wrist': {'x': 240.0, 'y': 256.0, 'visibility': 0.95},
      }, uprightSize);
      final wrist = second['left_wrist']!;
      expect(wrist.dx, closeTo(0.5, 1e-6));
      // Raw y is 256/640 = 0.40; bounded lead shifts up by <= 0.025 to ~0.375.
      expect(wrist.dy, lessThan(0.40));
      expect(wrist.dy, greaterThanOrEqualTo(0.375 - 1e-6));
    });

    test('dampens stationary micro-jitter without velocity lead', () {
      final smoother = PoseSmoother();
      const uprightSize = Size(480, 640);

      smoother.update({
        'left_elbow': {'x': 240.0, 'y': 320.0, 'visibility': 0.95},
      }, uprightSize);

      // Tiny 0.5px jitter (< 0.0025 normalized) stays damped near 0.5.
      final next = smoother.update({
        'left_elbow': {'x': 240.5, 'y': 320.5, 'visibility': 0.95},
      }, uprightSize);
      final elbow = next['left_elbow']!;
      expect(elbow.dx, greaterThan(0.5));
      expect(elbow.dx, lessThan(240.5 / 480.0));
    });

    test('updateFromPose preserves sub-pixel precision and skips low visibility', () {
      final smoother = PoseSmoother(minVisibility: 0.5);
      const uprightSize = Size(480, 640);

      final pose = Pose(landmarks: {
        PoseLandmarkType.leftWrist: PoseLandmark(
          type: PoseLandmarkType.leftWrist,
          x: 240.4,
          y: 320.8,
          z: 0.0,
          likelihood: 0.92,
        ),
        PoseLandmarkType.rightWrist: PoseLandmark(
          type: PoseLandmarkType.rightWrist,
          x: 100.0,
          y: 100.0,
          z: 0.0,
          likelihood: 0.2,
        ),
      });

      final view = smoother.updateFromPose(pose, uprightSize);
      expect(view['left_wrist']!.dx, closeTo(240.4 / 480.0, 1e-6));
      expect(view['left_wrist']!.dy, closeTo(320.8 / 640.0, 1e-6));
      expect(view['right_wrist'], isNull);

      smoother.reset();
      expect(smoother.update({}, uprightSize).isEmpty, isTrue);
    });
  });
}

