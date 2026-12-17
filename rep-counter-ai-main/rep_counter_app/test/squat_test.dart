/// Squat profile (plan 11 PR C, docs/implementation/11_EXERCISE_ENGINES.md).
///
/// Replays MediaPipe pose fixtures of whole-body Pexels clips
/// (tool/make_pose_fixture.py) through the squat profile's own signal, count
/// gate, placement and RepCounter. Rep counts are eye counts, not yet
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
  test('squat is a profile but stays hidden in the store build', () {
    expect(allExercises, contains(squat));
    expect(allExercises.where((p) => p.id == 'squat'), hasLength(1));
    expect(FeatureFlags.visibleExerciseIds, isNot(contains('squat')));
    expect(ciVideoProfile('squat'), same(squat));
    expect(squat.localizedName(S.vi), 'Ngồi xổm');
    expect(squat.localizedName(S.en), 'Squat');
    expect(squat.localizedHint(S.en), isNotEmpty);
    // Not offered anywhere else in the store build (plan targets, settings).
    expect(FeatureFlags.preReleaseExerciseIds, contains('squat'));
    expect(FeatureFlags.showsExercise('squat'), isFalse);
    for (final id in ['push_up', 'pull_up', 'curl', 'overhead_extension']) {
      expect(FeatureFlags.showsExercise(id), isTrue, reason: id);
    }
  });

  group('Pexels replays', () {
    // clip -> reps the profile must count (eye count in the fixture).
    const expected = {
      'squat_pexels_8837118': 4, // side, landscape, slow reps with holds
      'squat_pexels_9001924': 3, // side, portrait, feet near the frame edge
      'squat_pexels_7117089': 3, // side, backlit, long holds at the bottom
      'squat_pexels_6980132': 2, // front, far: 2 squats, then standing
      // Front view, wide stance: the 2-D knee angle only reaches 128-138 deg
      // because the thighs point at the camera. One shallow rep (138 deg at
      // 18.7 s) stays above repLo. Known miss, kept visible here.
      'squat_pexels_4764175': 4,
    };
    for (final e in expected.entries) {
      test(e.key, () {
        final f = PoseFixture.load(e.key);
        final r = replay(squat, f);
        expect(r.reps, e.value, reason: 'reps at ${r.repMs} ms');
        expect(r.reps, lessThanOrEqualTo(f.groundTruth),
            reason: 'never more than the eye count');
      });
    }

    test('16 of 17 eye-counted reps over the 5 clips, none extra', () {
      var right = 0, truth = 0;
      for (final name in expected.keys) {
        final f = PoseFixture.load(name);
        right += replay(squat, f).reps;
        truth += f.groundTruth;
      }
      expect(truth, 17);
      expect(right, 16);
    });
  });

  group('negative and fast cases (PM, QA review #131)', () {
    // Built from the real poses of 8837118 (side view): standing, plus two
    // shallow knee bends (down to about 150 deg, i.e. a 25-30 deg bend, then
    // played back up). A bend that stays above repLo (140) must not count.
    // Limit: the clip has no walking and no sitting down on a chair, and a
    // bend to 140 deg or deeper WOULD count; that case still needs its own
    // clip (docs/implementation/11_EXERCISE_ENGINES.md, squat).
    test('standing and shallow bends from 8837118: 0 reps', () {
      final src = PoseFixture.load('squat_pexels_8837118');
      final neg = src.stitch('squat_negative_8837118', [
        (fromMs: 12700, toMs: 14700, reverse: false), // standing
        (fromMs: 14800, toMs: 16000, reverse: false), // bend to ~152 deg
        (fromMs: 14800, toMs: 16000, reverse: true), // back up
        (fromMs: 21100, toMs: 23600, reverse: false), // standing
        (fromMs: 7000, toMs: 7700, reverse: false), // bend to ~149 deg
        (fromMs: 7000, toMs: 7700, reverse: true), // back up
        (fromMs: 5500, toMs: 7000, reverse: false), // standing
      ]);
      expect(neg.tMs.length, greaterThan(60));
      final r = replay(squat, neg);
      expect(r.reps, 0, reason: 'reps at ${r.repMs} ms');
    });

    // The Pexels clips are all slow (4-9 s a rep). 6980132 (front, far)
    // played 4x faster is about 1.1 s a rep, near minPeriod (900 ms) and
    // countGateGrace (1 s): both squats must still count, nothing extra.
    test('6980132 at 4x speed (~1.1 s a rep): 2 of 2', () {
      final fast =
          PoseFixture.load('squat_pexels_6980132').speedUp(4, groundTruth: 2);
      final r = replay(squat, fast);
      expect(r.reps, 2, reason: 'reps at ${r.repMs} ms');
    });
  });

  group('count gate (standing on both legs)', () {
    Landmarks lm(Map<PoseLandmarkType, Offset> pts) => Landmarks({
          for (final e in pts.entries)
            e.key: PoseLandmark(
                type: e.key,
                x: e.value.dx,
                y: e.value.dy,
                z: 0,
                likelihood: 0.9),
        });
    Map<PoseLandmarkType, Offset> body(
            {required double hipY,
            required double kneeY,
            required double ankleY}) =>
        {
          PoseLandmarkType.leftShoulder: const Offset(110, 100),
          PoseLandmarkType.rightShoulder: const Offset(90, 100),
          PoseLandmarkType.leftHip: Offset(108, hipY),
          PoseLandmarkType.rightHip: Offset(92, hipY),
          PoseLandmarkType.leftKnee: Offset(110, kneeY),
          PoseLandmarkType.rightKnee: Offset(90, kneeY),
          PoseLandmarkType.leftAnkle: Offset(110, ankleY),
          PoseLandmarkType.rightAnkle: Offset(90, ankleY),
        };
    bool gate(Map<PoseLandmarkType, Offset> pts) =>
        squat.countGate!(lm(pts), squat.minLikelihood);

    test('standing and the bottom of a squat pass', () {
      expect(gate(body(hipY: 200, kneeY: 300, ankleY: 400)), isTrue);
      // Deep squat: hips at knee height, ankles still well below.
      expect(gate(body(hipY: 260, kneeY: 255, ankleY: 360)), isTrue);
    });

    test('sitting on the floor and lying fail', () {
      // Sitting: knees up, feet level with the hips.
      expect(gate(body(hipY: 300, kneeY: 250, ankleY: 310)), isFalse);
      // Lying side-on: everything at one height.
      expect(gate(body(hipY: 200, kneeY: 202, ankleY: 204)), isFalse);
    });
  });
}
