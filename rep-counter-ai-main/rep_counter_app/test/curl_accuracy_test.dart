/// Dumbbell curl accuracy on real clips (PM 2026-12-18, L-D62).
///
/// Pose fixtures (MediaPipe, 5 fps like the CI replay; tool/make_pose_fixture.py)
/// of the owner's 65-rep video and Pexels 34957899 / 35075300 are fed through
/// the curl profile with [replayPerArm] (per-arm trackers + TwoArmMerger, as
/// CameraPage). Rep times come from clip_smoke_set.json. MediaPipe is close to
/// but not the app's ML Kit: the iOS/Android smoke replay of the same clips
/// decides whether the curl camera can be turned on (ENABLE_CURL_CAMERA).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/exercise.dart';
import 'package:rep_counter_app/placement.dart';

import 'support/pose_replay.dart';

Map<String, dynamic> _clip(String key) =>
    (jsonDecode(File('test/fixtures/clip_smoke_set.json').readAsStringSync())
        as Map<String, dynamic>)['clips'][key] as Map<String, dynamic>;

List<int> _ownerTruth() => [
      for (final s in _clip('clip-real-curl-img0967')['sets'] as List)
        for (final k in ['image_left_ms', 'image_right_ms'])
          ...((s as Map)[k] as List).cast<int>(),
    ]..sort();

List<int> _times(String key) =>
    (_clip(key)['rep_times_ms'] as List).cast<int>();

Landmarks _pose(Map<PoseLandmarkType, Offset> pts) => Landmarks({
      for (final e in pts.entries)
        e.key: PoseLandmark(
            type: e.key, x: e.value.dx, y: e.value.dy, z: 0, likelihood: 0.95),
    });

/// Front view, 1080 x 1920 px, standing, left forearm set by [wrist].
Map<PoseLandmarkType, Offset> _front({Offset wrist = const Offset(600, 900)}) =>
    {
      PoseLandmarkType.leftShoulder: const Offset(640, 420),
      PoseLandmarkType.rightShoulder: const Offset(440, 420),
      PoseLandmarkType.leftElbow: const Offset(660, 680),
      PoseLandmarkType.rightElbow: const Offset(420, 680),
      PoseLandmarkType.leftWrist: wrist,
      PoseLandmarkType.rightWrist: const Offset(410, 900),
      PoseLandmarkType.leftHip: const Offset(600, 960),
      PoseLandmarkType.rightHip: const Offset(480, 960),
      PoseLandmarkType.leftKnee: const Offset(600, 1380),
      PoseLandmarkType.rightKnee: const Offset(480, 1380),
    };

void main() {
  // ML Kit pose of the CI video replay (iOS Simulator and Android emulator,
  // smoke run 50487929559 on 06af75b; tool/ci_poses_to_fixture.py). This is
  // the detector the app runs, so these are the numbers of record (L-D62).
  group('real clips (ML Kit replay, iOS and Android)', () {
    for (final p in ['ios', 'android']) {
      test('$p owner video: >= 95 % right, no extra', () {
        final r = replayPerArm(
            dumbbellCurl, PoseFixture.load('curl_owner_img0967_mlkit_$p'));
        final m = matchReps(r.repMs, _ownerTruth());
        // Before (77f446d): 61/65 right, 1 extra (682.4 s set-down swing).
        // After: 63/65 on both; 264 s and 678.5 s (iOS) stay below repHi.
        expect(m.correct / 65, greaterThanOrEqualTo(0.95), reason: '${r.repMs}');
        expect(m.extra, 0, reason: '${r.repMs}');
      });

      test('$p Pexels 35075300 (front-diagonal hammer curl): no extra', () {
        final r = replayPerArm(
            dumbbellCurl, PoseFixture.load('curl_pexels_35075300_mlkit_$p'));
        final m = matchReps(r.repMs, _times('clip-pexels-curl-35075300'));
        // Before: 2/12. ML Kit puts the knees above the hips and shrinks the
        // body on most frames of this clip; see L-D62.
        expect(m.correct, greaterThanOrEqualTo(6), reason: '${r.repMs}');
        expect(m.extra, 0, reason: '${r.repMs}');
      });
    }

    test('ios Pexels 34957899 (side-on): no double count', () {
      final r = replayPerArm(
          dumbbellCurl, PoseFixture.load('curl_pexels_34957899_mlkit_ios'));
      final m = matchReps(r.repMs, _times('clip-pexels-curl-34957899'));
      // Before: 7 counted, 5 right + 2 echoes of the near arm on the far arm.
      expect(m.correct, greaterThanOrEqualTo(6), reason: '${r.repMs}');
      expect(m.extra, 0, reason: '${r.repMs}');
    });

    test('android Pexels 34957899 (side-on): known 1 extra (arm labels swap)',
        () {
      final r = replayPerArm(dumbbellCurl,
          PoseFixture.load('curl_pexels_34957899_mlkit_android'));
      final m = matchReps(r.repMs, _times('clip-pexels-curl-34957899'));
      // 6.2 s: ML Kit swaps the left/right labels between two frames, so the
      // near arm's top shows up on the other arm. A one-frame jump that a
      // stateless profile cannot tell from a fast curl; open in L-D62.
      expect(m.correct, greaterThanOrEqualTo(6), reason: '${r.repMs}');
      expect(m.extra, lessThanOrEqualTo(1), reason: '${r.repMs}');
    });
  });

  // MediaPipe (tool/make_pose_fixture.py): a second detector, informative
  // only; it was the tuning base before L-D62.
  group('real clips (MediaPipe replay, informative)', () {
    test('owner video still counts most reps', () {
      final r =
          replayPerArm(dumbbellCurl, PoseFixture.load('curl_owner_img0967'));
      final m = matchReps(r.repMs, _ownerTruth());
      expect(m.correct, greaterThanOrEqualTo(60), reason: '${r.repMs}');
      expect(m.extra, lessThanOrEqualTo(2), reason: '${r.repMs}');
    });
  });

  group('curl signal', () {
    double? left(Map<PoseLandmarkType, Offset> p) =>
        dumbbellCurl.signal(_pose(p), 0.5).left;

    test('wrist height over the upper arm: hanging and curled', () {
      // (elbow.y - wrist.y) / upper arm: -0.84 hanging, +0.61 curled.
      expect(left(_front()), lessThan(-0.8));
      expect(left(_front(wrist: const Offset(640, 520))), greaterThan(0.5));
    });

    test('forearm pointing at the camera still reads curled', () {
      // Foreshortened forearm (8 px): the old forearm tilt flipped sign on
      // ML Kit noise; the upper arm keeps the scale.
      expect(left(_front(wrist: const Offset(664, 600))), greaterThan(0.2));
    });

    test('far-arm echo: the lower of two raised arms is held at 0', () {
      final p = _front(wrist: const Offset(640, 520))
        ..[PoseLandmarkType.rightWrist] = const Offset(430, 640);
      final s = dumbbellCurl.signal(_pose(p), 0.5);
      expect(s.left, greaterThan(0.5));
      expect(s.right, 0);
    });

    test('elbow lifted with the wrist above the shoulder gives no signal', () {
      final p = _front()
        ..[PoseLandmarkType.leftElbow] = const Offset(720, 580)
        ..[PoseLandmarkType.leftWrist] = const Offset(700, 400);
      expect(left(p), isNull);
    });

    test('arm raised overhead (stretch, flex) gives no signal', () {
      final p = _front()
        ..[PoseLandmarkType.leftElbow] = const Offset(760, 400)
        ..[PoseLandmarkType.leftWrist] = const Offset(760, 160);
      expect(left(p), isNull);
    });

    test('bent forward toward the camera gives no signal', () {
      final p = _front(wrist: const Offset(640, 520))
        ..[PoseLandmarkType.leftHip] = const Offset(600, 700)
        ..[PoseLandmarkType.rightHip] = const Offset(480, 700);
      final s = dumbbellCurl.signal(_pose(p), 0.5);
      expect(s.left, isNull);
      expect(s.right, isNull);
    });
  });

  group('curl placement', () {
    PlacementStatus place(Map<PoseLandmarkType, Offset> p) => evaluatePlacement(
          profile: dumbbellCurl,
          lm: _pose(p),
          viewSize: const Size(1080, 1920),
          guide: guideFor(dumbbellCurl, S.vi),
          strings: S.vi,
        ).status;

    test('side-on: shoulders overlap but the body fills the frame', () {
      final p = _front()
        ..[PoseLandmarkType.leftShoulder] = const Offset(560, 420)
        ..[PoseLandmarkType.rightShoulder] = const Offset(520, 420)
        ..[PoseLandmarkType.leftHip] = const Offset(550, 960)
        ..[PoseLandmarkType.rightHip] = const Offset(530, 960);
      expect(place(p), PlacementStatus.ready);
    });

    test('far arm hidden: still ready', () {
      final lm = _front();
      final hidden = Landmarks({
        for (final e in lm.entries)
          e.key: PoseLandmark(
              type: e.key,
              x: e.value.dx,
              y: e.value.dy,
              z: 0,
              likelihood: e.key == PoseLandmarkType.rightElbow ||
                      e.key == PoseLandmarkType.rightWrist
                  ? 0.2
                  : 0.95),
      });
      expect(
          evaluatePlacement(
            profile: dumbbellCurl,
            lm: hidden,
            viewSize: const Size(1080, 1920),
            guide: guideFor(dumbbellCurl, S.vi),
            strings: S.vi,
          ).status,
          PlacementStatus.ready);
    });

    test('push-up and other profiles keep shoulder width', () {
      expect(pushUp.bodySize, isNull);
      expect(overheadExtension.bodySize, isNull);
      expect(pullUp.bodySize, isNull);
      expect(dumbbellCurl.bodySize, isNotNull);
    });

    test('seated gate ignores knees drawn above the hips (ML Kit noise)', () {
      final p = _front()
        ..[PoseLandmarkType.leftKnee] = const Offset(600, 820)
        ..[PoseLandmarkType.rightKnee] = const Offset(480, 820);
      expect(dumbbellCurl.countGate!(_pose(p), 0.5), isTrue);
    });

    test('curl reps on one arm are at least 1.5 s apart', () {
      expect(dumbbellCurl.minPeriod, const Duration(milliseconds: 1500));
    });
  });
}
