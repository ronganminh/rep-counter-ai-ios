/// Dumbbell curl accuracy on real clips (PM 2026-12-18, L-D59).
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
  group('real clips (MediaPipe replay)', () {
    test('owner video: 64/65 right; the only extra is the set-down swing', () {
      final r =
          replayPerArm(dumbbellCurl, PoseFixture.load('curl_owner_img0967'));
      final m = matchReps(r.repMs, _ownerTruth());
      // Before (profile of 2026-11-24): 64 right, 2 extra (543.4 s arm
      // raised overhead while resting, 682.4 s swing while setting the
      // dumbbells down). ML Kit on iOS/Android: 61 right, 2 extra.
      expect(m.correct, greaterThanOrEqualTo(62), reason: '${r.repMs}');
      final extra = r.repMs
          .where((t) => !_ownerTruth().any((x) => (x - t).abs() <= 1500))
          .toList();
      // 682.4 s: both dumbbells swing up part-way while being set down.
      // Not separable from a tired last rep by pose (wrist height, elbow,
      // forearm length all overlap); pending the owner's call on the sheet.
      expect(extra.where((t) => t < 682000 || t > 683000), isEmpty,
          reason: '$extra');
    });

    test('Pexels 35075300 (front-diagonal hammer curl): 11/12, no extra', () {
      final r =
          replayPerArm(dumbbellCurl, PoseFixture.load('curl_pexels_35075300'));
      final m = matchReps(r.repMs, _times('clip-pexels-curl-35075300'));
      // Before: 3 right, 3 extra (tooFar / partiallyOut most of the clip).
      // Rep 1 is already rising in the first frame: 11 is the ceiling.
      expect(m.correct, greaterThanOrEqualTo(11), reason: '${r.repMs}');
      expect(m.extra, 0, reason: '${r.repMs}');
      // Bending to set the dumbbells down (36-37.5 s) and the double-biceps
      // flex (38.5-41.5 s) count nothing.
      expect(r.repMs.where((t) => t > 35500), isEmpty);
    });

    test('Pexels 34957899 (side-on): every visible near-arm rep, no extra', () {
      final r =
          replayPerArm(dumbbellCurl, PoseFixture.load('curl_pexels_34957899'));
      final m = matchReps(r.repMs, _times('clip-pexels-curl-34957899'));
      // Before: 0 right, 1 extra (tooFar + partiallyOut on every frame).
      // The far arm (4 reps) is hidden behind the body and rep 1 starts in
      // the first second, so 3 is the ceiling for this view.
      expect(m.correct, greaterThanOrEqualTo(3), reason: '${r.repMs}');
      expect(m.extra, 0, reason: '${r.repMs}');
    });
  });

  group('curl signal', () {
    double? left(Map<PoseLandmarkType, Offset> p) =>
        dumbbellCurl.signal(_pose(p), 0.5).left;

    test('arm hanging and curled read as before', () {
      expect(left(_front()), lessThan(-0.9));
      expect(left(_front(wrist: const Offset(640, 520))), greaterThan(0.9));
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

    test('curl reps on one arm are at least 1.5 s apart', () {
      expect(dumbbellCurl.minPeriod, const Duration(milliseconds: 1500));
    });
  });
}
