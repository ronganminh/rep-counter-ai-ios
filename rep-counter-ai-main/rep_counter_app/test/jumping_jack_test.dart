/// Jumping jack profile (plan 11 PR C, docs/implementation/11_EXERCISE_ENGINES.md).
///
/// Replays MediaPipe pose fixtures of Pexels clips (tool/make_pose_fixture.py)
/// through the profile's own signal, count gate, placement and RepCounter.
/// Counts are eye counts, not yet confirmed by the owner.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/config/feature_flags.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/exercise.dart';
import 'package:rep_counter_app/main.dart';
import 'package:rep_counter_app/placement.dart';

import 'support/pose_replay.dart';

void main() {
  test('jumping jack is a profile but stays hidden in the store build', () {
    expect(allExercises.where((p) => p.id == 'jumping_jack'), [jumpingJack]);
    expect(FeatureFlags.visibleExerciseIds, isNot(contains('jumping_jack')));
    expect(FeatureFlags.showsExercise('jumping_jack'), isFalse);
    expect(ciVideoProfile('jumping_jack'), same(jumpingJack));
    expect(jumpingJack.localizedName(S.vi), 'Bật nhảy dang tay');
    expect(jumpingJack.localizedName(S.en), 'Jumping jack');
    expect(jumpingJack.localizedHint(S.en), isNotEmpty);
  });

  test('5025960 (front, whole body): 10 of 10', () {
    // Slow motion, about 2.1 s a rep. Opens mid-jack with the arms going up;
    // startFromTop keeps that half rep out.
    final f = PoseFixture.load('jumping_jack_pexels_5025960');
    final r = replay(jumpingJack, f);
    expect(f.groundTruth, 10);
    expect(r.reps, 10, reason: 'reps at ${r.repMs} ms');
  });

  test('5025960 played twice as fast, as at 5 fps: still 10', () {
    // A real jack takes about 1 s. Halve every timestamp and keep one frame
    // in three (7.5 fps x 2 / 3 = 5 fps, the CI replay rate).
    final f = PoseFixture.load('jumping_jack_pexels_5025960');
    final fast = PoseFixture.of(
      f,
      tMs: [for (var i = 0; i < f.tMs.length; i += 3) f.tMs[i] ~/ 2],
      frames: [for (var i = 0; i < f.frames.length; i += 3) f.frames[i]],
    );
    expect(replay(jumpingJack, fast).reps, 10);
  });

  test('32620160 (waist up, no legs): placement blocks, no reps', () {
    // Ten jacks, but the ankles and knees are out of frame: the whole-body
    // placement must report it and count nothing.
    final f = PoseFixture.load('jumping_jack_pexels_32620160');
    final r = replay(jumpingJack, f);
    expect(r.reps, 0);
    expect(r.share(PlacementStatus.ready), lessThan(0.05));
  });
}
