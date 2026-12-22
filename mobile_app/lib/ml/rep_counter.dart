import 'angle_utils.dart';
import 'form_rules.dart';
import 'models/exercise_spec.dart';
import '../core/utils/voice_coach.dart';

/// Counts reps or hold time for one [ExerciseSpec] from a stream of poses.
///
/// Reps (curls, squats, push-ups, jacks, ...):
/// - waiting -> not yet in the start position
/// - top     -> in the start position
/// - moving  -> in a rep; the deepest point is tracked
///
/// A rep is judged when the user comes back to the start position:
/// - reached full range -> counted ([reps]); clean unless a form warning
///   showed during it
/// - only reached the partial zone -> NOT counted, recorded in
///   [partialReps] and the user is told to go further
///
/// All thresholds work in "depth": 0 in the start position, growing as the
/// joint moves toward [ExerciseSpec.flexed], so exercises whose angle opens
/// (shoulder press, jumping jacks) use the same logic as ones whose angle
/// closes (curls, squats).
///
/// Holds (plank): `holding` while the body line is straight, `break`
/// otherwise; [holdSeconds] only runs while holding.
class RepCounter {
  ExerciseSpec spec;

  /// Weight of the newest frame in the angle smoothing (0..1).
  final double alpha;

  /// Counted reps (or held seconds for holds).
  int reps = 0;

  /// Counted reps without a form warning.
  int goodReps = 0;

  /// Attempts that didn't reach full range. Not included in [reps].
  int partialReps = 0;

  /// Number of separate form warnings (each mistake counts once, not once
  /// per camera frame).
  int formWarningsCount = 0;

  String stage = 'waiting';

  /// Smoothed angle of the tracked joint, in degrees.
  double? angle;

  /// Body side ('left' / 'right') being measured, or null when the tracked
  /// joints aren't visible.
  String? side;

  /// The three joints (start, vertex, end) being measured, e.g.
  /// left_shoulder / left_elbow / left_wrist, or null when not visible.
  List<String>? get trackedChain =>
      side == null ? null : spec.joints.map((j) => '${side}_$j').toList();

  String feedback = 'Get into starting position';

  /// Real-time form score (0 - 100).
  double formScore = 100.0;

  int holdSeconds = 0;
  DateTime? setStartTime;

  // ── Tuning ──────────────────────────────────────────────────────────────
  /// Depth at or below which the user is in the start position.
  static const double _topZone = 15.0;

  /// Depth that must be passed to start a rep (hysteresis over [_topZone]).
  static const double _startRep = 20.0;

  /// A single frame this far off both neighbours is a tracking glitch.
  static const double _spike = 25.0;

  /// Both sides finishing within this window are one rep (both arms).
  static const Duration _pairWindow = Duration(milliseconds: 700);

  /// A rep faster than this is treated as tracking noise.
  static const Duration _minRepTime = Duration(milliseconds: 250);

  /// Joints may drop out this long mid-rep before the rep is abandoned.
  static const Duration _lostGrace = Duration(milliseconds: 900);

  /// Bad hold form must last this long before the plank timer stops.
  static const Duration _holdGrace = Duration(milliseconds: 600);

  // ── State ───────────────────────────────────────────────────────────────
  final Map<String, List<double>> _raw = {'left': [], 'right': []};
  final Map<String, double> _smooth = {};
  final Map<String, _SideRep> _track = {
    'left': _SideRep(),
    'right': _SideRep(),
  };

  /// When and on which side the last rep (or partial) was judged, so both
  /// arms finishing together count once.
  DateTime? _lastJudgedAt;
  String? _lastJudgedSide;
  DateTime? _lastSeen;
  String? _activeWarning;
  DateTime? _holdTick;
  int _holdMs = 0;
  DateTime? _holdBadSince;

  /// Time source; tests pass a fake clock.
  final DateTime Function() _clock;

  /// User body weight in kg used for ACSM MET calorie estimation.
  /// Defaults to 70.0 kg only when no profile weight has been saved yet.
  double userWeightKg;

  RepCounter(
    this.spec, {
    double smoothing = 0.5,
    double userWeightKg = 70.0,
    DateTime Function()? clock,
  })  : alpha = smoothing,
        userWeightKg = userWeightKg > 0 ? userWeightKg : 70.0,
        _clock = clock ?? DateTime.now {
    reset();
  }

  void reset() {
    reps = 0;
    goodReps = 0;
    partialReps = 0;
    formWarningsCount = 0;
    formScore = 100.0;
    stage = 'waiting';
    angle = null;
    side = null;
    feedback = 'Get into starting position';
    holdSeconds = 0;
    setStartTime = _clock();
    _raw['left']!.clear();
    _raw['right']!.clear();
    _smooth.clear();
    _track['left']!.reset();
    _track['right']!.reset();
    _lastJudgedAt = null;
    _lastJudgedSide = null;
    _lastSeen = null;
    _activeWarning = null;
    _holdTick = null;
    _holdMs = 0;
    _holdBadSince = null;
  }

  void switchExercise(ExerciseSpec newSpec) {
    spec = newSpec;
    reset();
  }

  int get durationSeconds {
    if (setStartTime == null) return 0;
    return _clock().difference(setStartTime!).inSeconds;
  }

  /// Calories burned estimation using ACSM MET formula:
  /// Calories = (MET * 3.5 * weightKg / 200) * (minutes)
  double get caloriesBurned {
    final double minutes = durationSeconds / 60.0;
    if (minutes <= 0) return 0.0;
    return (spec.metValue * 3.5 * userWeightKg / 200.0) * minutes;
  }

  /// How far [a] is from the start position toward full range.
  double _depth(double a) => (spec.extended - a) * spec.direction;
  double get _fullDepth => _depth(spec.flexed);
  double get _partialDepth => _depth(spec.partial);

  void _recalculateFormScore() {
    if (spec.isHoldBased) {
      if (holdSeconds <= 0) {
        formScore = 100.0;
        return;
      }
      formScore = (100.0 - formWarningsCount * 5.0).clamp(50.0, 100.0);
    } else {
      final attempts = reps + partialReps;
      if (attempts == 0) {
        formScore = 100.0;
        return;
      }
      final clean = goodReps / attempts * 100.0;
      final deduction = (formWarningsCount * 2.0).clamp(0.0, 20.0);
      formScore = (clean - deduction).clamp(30.0, 100.0);
    }
  }

  /// The side whose tracked joints are all visible with the best score.
  String? pickSide(Map<String, dynamic> joints) {
    String? best;
    var bestScore = 0.0;
    for (final s in const ['left', 'right']) {
      final score = _sideVisibility(joints, s);
      if (score > bestScore) {
        best = s;
        bestScore = score;
      }
    }
    return bestScore >= minVisibility ? best : null;
  }

  double _sideVisibility(Map<String, dynamic> joints, String s) {
    var score = 1.0;
    for (final j in spec.joints) {
      final p = joints['${s}_$j'];
      if (p is! Map<String, dynamic>) return 0;
      final v = (p['visibility'] as num).toDouble();
      if (v < score) score = v;
    }
    return score;
  }

  /// Removes one-frame tracking spikes while keeping real peaks.
  ///
  /// The middle of the last three raw angles is used (one frame of delay).
  /// It is only treated as a spike, and replaced by its neighbours'
  /// average, when it jumps more than [_spike] degrees away from both
  /// neighbours in the same direction. A plain median would also cut the
  /// true top of a fast rep, which is often a single frame, and make full
  /// reps look partial. History is kept per side so switching sides never
  /// blends two limbs. A smoothed copy is kept for the on-screen [angle].
  double? _filteredAngle(Map<String, dynamic> joints, String s) {
    if (_sideVisibility(joints, s) < minVisibility) {
      _raw[s]!.clear();
      _smooth.remove(s);
      return null;
    }
    final a = joints['${s}_${spec.joints[0]}'] as Map<String, dynamic>;
    final b = joints['${s}_${spec.joints[1]}'] as Map<String, dynamic>;
    final c = joints['${s}_${spec.joints[2]}'] as Map<String, dynamic>;
    final buf = _raw[s]!..add(calculateAngle(a, b, c));
    if (buf.length > 3) buf.removeAt(0);

    double v;
    if (buf.length < 3) {
      v = buf.last;
    } else {
      final prev = buf[0], mid = buf[1], next = buf[2];
      final up = mid - prev > _spike && mid - next > _spike;
      final down = prev - mid > _spike && next - mid > _spike;
      v = (up || down) ? (prev + next) / 2 : mid;
    }
    final old = _smooth[s];
    _smooth[s] = old == null ? v : alpha * v + (1 - alpha) * old;
    return v;
  }

  /// Picks the side to display (and, for one-sided tracking, to count).
  /// Returns the per-side angles that are visible this frame.
  Map<String, double> _measure(Map<String, dynamic> joints) {
    final angles = <String, double>{};
    for (final s in const ['left', 'right']) {
      final v = _filteredAngle(joints, s);
      if (v != null) angles[s] = v;
    }
    if (angles.isEmpty) return angles;
    if (angles.length == 1) {
      _switchSide(angles.keys.first);
      return angles;
    }
    final l = angles['left']!, r = angles['right']!;
    if (spec.trackBothSides) {
      // Show the side that is further into the movement; switch only when
      // the other is clearly further, so the highlight doesn't flicker.
      if (side == null) {
        _switchSide(_depth(l) >= _depth(r) ? 'left' : 'right');
      } else {
        final cur = side == 'left' ? l : r;
        final other = side == 'left' ? r : l;
        if (_depth(other) > _depth(cur) + 10) {
          _switchSide(side == 'left' ? 'right' : 'left');
        }
      }
    } else {
      // Stay on the current side unless the other is seen much better.
      final best = pickSide(joints) ?? side ?? 'left';
      if (side == null ||
          (best != side &&
              _sideVisibility(joints, best) >
                  _sideVisibility(joints, side!) + 0.15)) {
        _switchSide(best);
      }
    }
    return angles;
  }

  void _switchSide(String s) {
    if (s == side) return;
    // One-sided tracking restarts the rep on the new side rather than
    // mixing two limbs into one rep.
    if (!spec.trackBothSides) _track[s]!.reset();
    side = s;
  }

  /// Overall stage shown in the UI, from the per-side trackers.
  void _syncStage() {
    if (spec.isHoldBased) return;
    final stages = spec.trackBothSides
        ? _track.values.map((t) => t.stage)
        : [_track[side ?? 'left']!.stage];
    stage = stages.contains('moving')
        ? 'moving'
        : stages.contains('top')
            ? 'top'
            : 'waiting';
  }

  RepCounter update(Map<String, dynamic> joints) {
    final now = _clock();
    final angles = _measure(joints);
    if (angles.isEmpty) {
      side = null;
      // A short dropout mid-rep is tolerated; a long one abandons the rep.
      if (_lastSeen == null || now.difference(_lastSeen!) > _lostGrace) {
        _track['left']!.abandon();
        _track['right']!.abandon();
        if (spec.isHoldBased && stage == 'holding') stage = 'break';
        _holdTick = null;
        _syncStage();
        feedback = 'Step back so your body is fully in view';
        VoiceCoach.instance.onNotInView();
      }
      return this;
    }
    _lastSeen = now;
    final s = side!;
    angle = _smooth[s] ?? angles[s];

    // Floor exercises only count while the body is horizontal, so standing
    // or kneeling movements aren't mistaken for push-ups or a plank.
    if (spec.horizontalBody && isBodyHorizontal(joints, s) == false) {
      _track['left']!.abandon();
      _track['right']!.abandon();
      if (spec.isHoldBased && stage == 'holding') stage = 'break';
      _holdTick = null;
      _syncStage();
      feedback = spec.isHoldBased
          ? 'Get into plank position'
          : 'Get into push-up position';
      _activeWarning = null;
      return this;
    }

    final warning = spec.formCheck?.call(joints, s);
    if (warning != _activeWarning) {
      if (warning != null) {
        formWarningsCount++;
        _recalculateFormScore();
      }
      _activeWarning = warning;
    }
    if (warning != null) {
      feedback = warning;
      VoiceCoach.instance.onFormWarning(warning);
    }

    if (spec.isHoldBased) {
      _updateHold(angles[s]!, warning != null, now);
    } else {
      final legSpread = spec.requireLegSpread ? legSpreadCheck(joints) : null;
      final sides = spec.trackBothSides ? angles.keys : [s];
      for (final k in sides) {
        _updateReps(k, angles[k]!, warning != null, now, legSpread);
      }
      _syncStage();
    }
    return this;
  }

  void _updateHold(double a, bool hasWarning, DateTime now) {
    final aligned = (spec.extended - a).abs() <= spec.extended - spec.partial;
    final bad = !aligned || hasWarning;
    if (bad) {
      _holdBadSince ??= now;
    } else {
      _holdBadSince = null;
    }
    final broken =
        bad && now.difference(_holdBadSince!) >= _holdGrace;

    if (broken) {
      final wasHolding = stage == 'holding';
      stage = 'break';
      _holdTick = null;
      if (!hasWarning) {
        feedback = 'Form lost! Straighten up to resume the timer';
        if (wasHolding) VoiceCoach.instance.onHoldBroken();
      }
    } else {
      stage = 'holding';
      if (_holdTick != null) {
        _holdMs += now.difference(_holdTick!).inMilliseconds;
        final secs = _holdMs ~/ 1000;
        if (secs > holdSeconds) {
          holdSeconds = secs;
          reps = holdSeconds;
          VoiceCoach.instance.onHoldMilestone(holdSeconds);
        }
      }
      _holdTick = now;
      if (!hasWarning) {
        feedback = 'Solid hold! Keep core engaged (${holdSeconds}s)';
      }
    }
    _recalculateFormScore();
  }

  void _updateReps(
    String k,
    double a,
    bool hasWarning,
    DateTime now,
    ({bool visible, bool wide})? legSpread,
  ) {
    final t = _track[k]!;
    final d = _depth(a);
    if (hasWarning) t.hadWarning = true;
    switch (t.stage) {
      case 'waiting':
        if (d <= _topZone) {
          t.stage = 'top';
          if (stage == 'waiting') feedback = 'Ready! Begin your set';
        } else if (!hasWarning && stage == 'waiting') {
          feedback = 'Get into starting position';
        }
      case 'top':
        if (d > _startRep) {
          t.stage = 'moving';
          t.peak = d;
          t.hadWarning = hasWarning;
          t.start = now;
          t.sawLegs = legSpread?.visible ?? false;
          t.legSpreadMet = legSpread?.wide ?? false;
        }
      case 'moving':
        if (d > t.peak) t.peak = d;
        if (legSpread != null && legSpread.visible) {
          t.sawLegs = true;
          if (legSpread.wide) t.legSpreadMet = true;
        }
        if (d <= _topZone) {
          _finishRep(k, t, now);
          t.stage = 'top';
        } else if (t.peak >= _fullDepth && !hasWarning && k == side) {
          feedback = (spec.requireLegSpread && !t.legSpreadMet)
              ? spec.legSpreadMsg
              : spec.depthMsg;
        }
    }
  }

  void _finishRep(String k, _SideRep t, DateTime now) {
    final tooFast = t.start != null && now.difference(t.start!) < _minRepTime;
    if (tooFast) return; // jitter around the start position, not a rep
    final full = t.peak >= _fullDepth;
    if (!full && t.peak < _partialDepth) return; // barely moved

    if (full && spec.requireLegSpread) {
      if (!t.sawLegs) {
        feedback = 'Step back so your legs and feet are visible';
        return;
      }
      if (!t.legSpreadMet) {
        partialReps += 1;
        feedback = '${spec.legSpreadMsg}. That one didn\'t count';
        VoiceCoach.instance.onPartialRep(spec.legSpreadMsg);
        _recalculateFormScore();
        return;
      }
    }

    // The other arm/leg finishing at the same moment is the same rep.
    final paired = !spec.countEachSide &&
        _lastJudgedAt != null &&
        _lastJudgedSide != k &&
        now.difference(_lastJudgedAt!) < _pairWindow;
    _lastJudgedAt = paired ? null : now;
    _lastJudgedSide = paired ? null : k;
    if (paired) return;

    if (full) {
      reps += 1;
      if (t.hadWarning) {
        feedback = 'Rep counted. Watch your form';
      } else {
        goodReps += 1;
        feedback = 'Clean rep! Keep going';
      }
      VoiceCoach.instance.onGoodRep(reps);
    } else {
      partialReps += 1;
      feedback = '${spec.partialMsg}. That one didn\'t count';
      VoiceCoach.instance.onPartialRep(spec.partialMsg);
    }
    _recalculateFormScore();
  }
}

/// Rep state for one side of the body.
class _SideRep {
  String stage = 'waiting';
  double peak = 0;
  bool hadWarning = false;
  DateTime? start;
  bool sawLegs = false;
  bool legSpreadMet = false;

  void reset() {
    stage = 'waiting';
    peak = 0;
    hadWarning = false;
    start = null;
    sawLegs = false;
    legSpreadMet = false;
  }

  /// Drops an unfinished rep (tracking lost or wrong position).
  void abandon() {
    if (stage == 'moving') stage = 'waiting';
  }
}
