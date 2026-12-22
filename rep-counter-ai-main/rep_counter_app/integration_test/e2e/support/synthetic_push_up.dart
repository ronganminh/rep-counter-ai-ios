// A synthetic push-up clip for the E2E camera (L-D74).
//
// There is no push-up pose fixture in the repo (the push-up replays run the
// real video through ML Kit, which takes hours on an emulator). This builds
// one from the real support-frame medians used by
// test/placement_guide_test.dart: wrists and elbows stay on the floor, the
// shoulders swing around the elbows so the elbow angle goes 165° → 80° → 165°
// once per rep, and hips/knees follow the shoulders down. It only feeds the
// camera fakes; the app's counting code is unchanged.

import 'dart:math' as math;
import 'dart:ui';

import 'e2e_clip.dart';

const _view = Size(1080, 2460);

/// Real medians of one support frame, normalised 0..1.
const _medians = <int, Offset>{
  11: Offset(0.77112, 0.40498), // leftShoulder
  12: Offset(0.27436, 0.41471), // rightShoulder
  13: Offset(0.91520, 0.58396), // leftElbow
  14: Offset(0.12559, 0.58592), // rightElbow
  15: Offset(0.96340, 0.76544), // leftWrist
  16: Offset(0.10038, 0.76021), // rightWrist
  23: Offset(0.61316, 0.57350), // leftHip
  24: Offset(0.42633, 0.57535), // rightHip
  25: Offset(0.58223, 0.64404), // leftKnee
  26: Offset(0.45865, 0.64853), // rightKnee
};

Offset _px(Offset n) => Offset(n.dx * _view.width, n.dy * _view.height);

/// Shoulder position for elbow angle [deg]: the upper arm rotated around
/// the elbow, on the side that brings the shoulder down as the angle closes.
Offset _shoulderAt(Offset shoulder, Offset elbow, Offset wrist, double deg) {
  final len = (shoulder - elbow).distance;
  final fore = wrist - elbow;
  final base = math.atan2(fore.dy, fore.dx);
  final rad = deg * math.pi / 180;
  final a = elbow + Offset.fromDirection(base + rad, len);
  final b = elbow + Offset.fromDirection(base - rad, len);
  // At the top (open arm) pick the candidate nearest the real shoulder; it
  // keeps the same side for every angle.
  final ref = elbow +
      Offset.fromDirection(
          math.atan2((shoulder - elbow).dy, (shoulder - elbow).dx), len);
  return (a - ref).distance <= (b - ref).distance ? a : b;
}

/// One frame with elbow angle [deg] (both arms).
List<List<double>?> _frame(double deg) {
  final p = {for (final e in _medians.entries) e.key: _px(e.value)};
  double dy = 0;
  for (final (s, e, w) in const [(11, 13, 15), (12, 14, 16)]) {
    final ns = _shoulderAt(p[s]!, p[e]!, p[w]!, deg);
    dy += (ns.dy - p[s]!.dy) / 2;
    p[s] = ns;
  }
  for (final k in const [23, 24, 25, 26]) {
    p[k] = p[k]! + Offset(0, dy * 0.6);
  }
  return [
    for (var t = 0; t < 33; t++)
      p[t] == null ? null : [p[t]!.dx, p[t]!.dy, 0.95],
  ];
}

/// [reps] push-ups at [fps], after [leadMs] holding the top position (the
/// countdown needs a steady "ready" pose).
E2eClip syntheticPushUp(
    {int reps = 6, int fps = 10, int leadMs = 7000, int periodMs = 2000}) {
  final step = 1000 ~/ fps;
  final tMs = <int>[];
  final frames = <List<List<double>?>?>[];
  var t = 0;
  for (; t < leadMs; t += step) {
    tMs.add(t);
    frames.add(_frame(165));
  }
  for (var r = 0; r < reps; r++) {
    for (var k = 0; k < periodMs; k += step) {
      final phase = k / periodMs; // 0..1
      final deg = 122.5 + 42.5 * math.cos(2 * math.pi * phase); // 165→80→165
      tMs.add(t + k);
      frames.add(_frame(deg));
    }
    t += periodMs;
  }
  for (var k = 0; k < 2000; k += step) {
    tMs.add(t + k);
    frames.add(_frame(165));
  }
  return E2eClip(
      name: 'synthetic_push_up',
      exercise: 'push_up',
      view: _view,
      tMs: tMs,
      frames: frames,
      expectedReps: reps);
}
