import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:rep_counter_app/core/config/feature_flags.dart';
import 'package:rep_counter_app/exercise.dart';

import 'support/pose_replay.dart';

/// Beta exercises (L-D70, PM 2026-12-20): squat, crunch (`situp`) and
/// jumping jack go to TestFlight testers without the 95 % ship bar, but each
/// must (1) never crash on any clip and (2) count nothing while the person
/// holds still. Accuracy per clip is in squat_test, situp_test and
/// jumping_jack_test.
const _fixtures = {
  'squat': [
    'squat_pexels_4764175',
    'squat_pexels_6980132',
    'squat_pexels_7117089',
    'squat_pexels_8837118',
    'squat_pexels_9001924',
  ],
  'situp': ['situp_pexels_8026862', 'situp_pexels_8026878'],
  'jumping_jack': [
    'jumping_jack_pexels_32620160',
    'jumping_jack_pexels_5025960',
  ],
};

ExerciseProfile _profile(String id) =>
    allExercises.firstWhere((p) => p.id == id);

/// Frame [index] of [f] held for [seconds] at the clip's frame step, with a
/// small deterministic jitter (up to [jitter] of the frame size) as a real
/// detector shows on a person who does not move.
PoseFixture _hold(PoseFixture f, int index,
    {int seconds = 20, double jitter = 0.005}) {
  final still = f.frames[index]!;
  final step = f.tMs.length > 1 ? f.tMs[1] - f.tMs[0] : 133;
  final n = seconds * 1000 ~/ step;
  final rnd = math.Random(index);
  double wobble(double size) => (rnd.nextDouble() * 2 - 1) * jitter * size;
  return PoseFixture.of(f, tMs: [
    for (var i = 0; i < n; i++) i * step
  ], frames: [
    for (var i = 0; i < n; i++)
      Landmarks({
        for (final t in PoseLandmarkType.values)
          if (still.get(t) case final PoseLandmark l)
            t: PoseLandmark(
                type: t,
                x: l.x + wobble(f.view.width),
                y: l.y + wobble(f.view.height),
                z: 0,
                likelihood: l.likelihood),
      }),
  ]);
}

List<int> _poseFrames(PoseFixture f) =>
    [for (var i = 0; i < f.frames.length; i++) if (f.frames[i] != null) i];

void main() {
  test('every beta exercise has a counting profile', () {
    for (final id in FeatureFlags.betaExerciseIds) {
      expect(allExercises.where((p) => p.id == id), hasLength(1), reason: id);
      expect(_fixtures.keys, contains(id));
    }
  });

  test('store build: beta exercises are not in the camera set', () {
    for (final id in FeatureFlags.betaExerciseIds) {
      expect(FeatureFlags.usesCamera(id), isFalse, reason: id);
      expect(FeatureFlags.showsExercise(id), isFalse, reason: id);
    }
  }, skip: FeatureFlags.enableBetaExercises || FeatureFlags.enableAllExercises);

  test('beta build: camera, plan and library open all three', () {
    for (final id in FeatureFlags.betaExerciseIds) {
      expect(FeatureFlags.usesCamera(id), isTrue, reason: id);
      expect(FeatureFlags.showsExercise(id), isTrue, reason: id);
      expect(FeatureFlags.isBeta(id), isTrue, reason: id);
    }
    expect(FeatureFlags.isBeta('push_up'), isFalse);
  }, skip: !FeatureFlags.enableBetaExercises);

  group('no crash: every beta profile on every beta clip', () {
    final all = [for (final l in _fixtures.values) ...l];
    for (final id in _fixtures.keys) {
      test(id, () {
        for (final name in all) {
          expect(() => replay(_profile(id), PoseFixture.load(name)),
              returnsNormally,
              reason: name);
        }
      });
    }
  });

  group('holding still counts 0', () {
    for (final MapEntry(key: id, value: names) in _fixtures.entries) {
      for (final name in names) {
        test('$id: $name, 5 poses held 20 s each', () {
          final f = PoseFixture.load(name);
          final idx = _poseFrames(f);
          expect(idx, isNotEmpty);
          for (final k in [0, 0.25, 0.5, 0.75, 1.0]) {
            final i = idx[((idx.length - 1) * k).round()];
            final r = replay(_profile(id), _hold(f, i));
            expect(r.reps, 0,
                reason: 'frame $i (${f.tMs[i]} ms): reps at ${r.repMs} ms');
          }
        });
      }
    }
  });

  // Standing and shallow knee bends from real poses (the squat negative
  // clip of #131) through the crunch and jumping jack profiles.
  test('standing and shallow bends: crunch and jumping jack count 0', () {
    final neg = PoseFixture.load('squat_pexels_8837118').stitch('neg', [
      (fromMs: 12700, toMs: 14700, reverse: false),
      (fromMs: 14800, toMs: 16000, reverse: false),
      (fromMs: 14800, toMs: 16000, reverse: true),
      (fromMs: 21100, toMs: 23600, reverse: false),
    ]);
    for (final id in ['situp', 'jumping_jack']) {
      final r = replay(_profile(id), neg);
      expect(r.reps, 0, reason: '$id: reps at ${r.repMs} ms');
    }
  });
}
