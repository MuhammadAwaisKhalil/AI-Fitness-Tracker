import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hand_landmarker/hand_landmarker.dart';
import 'package:mobile_app/ml/gesture_service.dart';

void main() {
  group('normalizeLandmarks', () {
    test('shifts wrist to origin, scales by 3D norm of landmark 9, outputs 63 interleaved floats', () {
      // Build 21 synthetic 3D landmarks with non-zero wrist offset and 3D landmark 9.
      final landmarks = List<Landmark>.generate(21, (i) {
        if (i == 0) return Landmark(0.25, 0.75, -0.10);
        if (i == 9) return Landmark(0.25 + 0.30, 0.75 - 0.40, -0.10 + 0.50);
        return Landmark(
          0.25 + i * 0.01,
          0.75 - i * 0.02,
          -0.10 + i * 0.005,
        );
      });

      final out = normalizeLandmarks(landmarks);

      // Output tensor length must be 63 (21 landmarks * 3 coordinates).
      expect(out.length, 63);

      // Landmark 0 (wrist) must be at (0, 0, 0).
      expect(out[0], closeTo(0.0, 1e-6));
      expect(out[1], closeTo(0.0, 1e-6));
      expect(out[2], closeTo(0.0, 1e-6));

      // 3D Euclidean norm of landmark 9 (indices 27, 28, 29) must equal 1.0.
      final x9 = out[9 * 3];
      final y9 = out[9 * 3 + 1];
      final z9 = out[9 * 3 + 2];
      final norm9 = math.sqrt(x9 * x9 + y9 * y9 + z9 * z9);
      expect(norm9, closeTo(1.0, 1e-5));

      // Verify interleaved [x, y, z] ordering using landmark 9's exact ratios.
      final expectedPalmLen = math.sqrt(0.30 * 0.30 + (-0.40) * (-0.40) + 0.50 * 0.50);
      expect(x9, closeTo(0.30 / expectedPalmLen, 1e-5));
      expect(y9, closeTo(-0.40 / expectedPalmLen, 1e-5));
      expect(z9, closeTo(0.50 / expectedPalmLen, 1e-5));

      // Verify another landmark's interleaved (x, y, z) ordering (landmark 5).
      final x5 = out[5 * 3];
      final y5 = out[5 * 3 + 1];
      final z5 = out[5 * 3 + 2];
      expect(x5, closeTo((5 * 0.01) / expectedPalmLen, 1e-5));
      expect(y5, closeTo((-5 * 0.02) / expectedPalmLen, 1e-5));
      expect(z5, closeTo((5 * 0.005) / expectedPalmLen, 1e-5));
    });

    test('handles degenerate zero palm length without NaN or Infinity', () {
      final landmarks = List<Landmark>.generate(
        21,
        (_) => Landmark(0.5, 0.5, 0.0),
      );

      final out = normalizeLandmarks(landmarks);
      expect(out.length, 63);
      for (final value in out) {
        expect(value.isFinite, isTrue);
        expect(value, 0.0);
      }
    });

    test('throws ArgumentError when fewer than 21 landmarks are supplied', () {
      final landmarks = List<Landmark>.generate(20, (_) => Landmark(0, 0, 0));
      expect(() => normalizeLandmarks(landmarks), throwsArgumentError);
    });
  });
}

