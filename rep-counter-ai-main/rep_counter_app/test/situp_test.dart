/// Sit-up profile (plan 11 PR C, docs/implementation/11_EXERCISE_ENGINES.md).
///
/// Replays MediaPipe pose fixtures of Pexels clips (tool/make_pose_fixture.py)
/// through the profile's own signal, count gate, placement and RepCounter.
/// All the Pexels "sit-up" clips are crunches. Counts are eye counts, not yet
/// confirmed by the owner.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:rep_counter_app/core/config/feature_flags.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/exercise.dart';
import 'package:rep_counter_app/main.dart';

import 'support/pose_replay.dart';

void main() {
  test('sit-up is a profile but stays hidden in the store build', () {
    expect(allExercises.where((p) => p.id == 'situp'), [situp]);
    expect(FeatureFlags.visibleExerciseIds, isNot(contains('situp')));
    expect(FeatureFlags.showsExercise('situp'), isFalse);
    expect(ciVideoProfile('situp'), same(situp));
    expect(situp.localizedName(S.vi), 'Gập bụng');
    expect(situp.localizedName(S.en), 'Crunch');
    expect(situp.localizedHint(S.vi), isNotEmpty);
  });

  test('8026878 (side, whole body): 4 crunches, nothing while resting', () {
    // 0-11 s: 4 crunches. 11-19 s: legs out, lying flat. 19-26 s: sits up
    // with straight legs and stays there (hip angle like a rep top, knees
    // straight): the count gate must reject it.
    final f = PoseFixture.load('situp_pexels_8026878');
    final r = replay(situp, f);
    expect(f.groundTruth, 4);
    expect(r.reps, 4, reason: 'reps at ${r.repMs} ms');
    expect(r.repMs.every((t) => t < 11500), isTrue);
  });

  test('8026862 (close, cut at the knees): no reps, none invented', () {
    // Not a whole-body view: the lying position is never seen above repHi,
    // so nothing is counted. The placement rule (whole body in frame) is
    // what makes this clip count; this pins that no false rep appears.
    final f = PoseFixture.load('situp_pexels_8026862');
    expect(replay(situp, f).reps, 0);
  });

  group('count gate (lying with knees bent)', () {
    Landmarks lm(Map<PoseLandmarkType, (double, double)> pts) => Landmarks({
          for (final e in pts.entries)
            e.key: PoseLandmark(
                type: e.key,
                x: e.value.$1,
                y: e.value.$2,
                z: 0,
                likelihood: 0.9),
        });
    bool gate(Map<PoseLandmarkType, (double, double)> pts) =>
        situp.countGate!(lm(pts), situp.minLikelihood);
    // Side view, head on the left: shoulders, hips on the floor line y=300.
    Map<PoseLandmarkType, (double, double)> lying(
            {required (double, double) knee,
            required (double, double) ankle}) =>
        {
          PoseLandmarkType.leftShoulder: (100, 300),
          PoseLandmarkType.rightShoulder: (100, 300),
          PoseLandmarkType.leftHip: (200, 300),
          PoseLandmarkType.rightHip: (200, 300),
          PoseLandmarkType.leftKnee: knee,
          PoseLandmarkType.rightKnee: knee,
          PoseLandmarkType.leftAnkle: ankle,
          PoseLandmarkType.rightAnkle: ankle,
        };

    test('lying with knees up passes', () {
      expect(gate(lying(knee: (260, 230), ankle: (320, 300))), isTrue);
    });

    test('legs straight, standing and squatting fail', () {
      expect(gate(lying(knee: (300, 300), ankle: (400, 300))), isFalse);
      // Standing: shoulders over hips over knees over ankles.
      expect(
          gate({
            PoseLandmarkType.leftShoulder: (100, 100),
            PoseLandmarkType.rightShoulder: (100, 100),
            PoseLandmarkType.leftHip: (100, 200),
            PoseLandmarkType.rightHip: (100, 200),
            PoseLandmarkType.leftKnee: (130, 300),
            PoseLandmarkType.rightKnee: (130, 300),
            PoseLandmarkType.leftAnkle: (100, 400),
            PoseLandmarkType.rightAnkle: (100, 400),
          }),
          isFalse);
    });
  });
}
