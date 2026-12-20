/// Replay of a pose fixture (tool/make_pose_fixture.py) through a profile.
///
/// Mirrors `CameraPage._consumePose` without the camera ([replay] for
/// `CombineArms.mean`, [replayPerArm] for `CombineArms.perArm`): count gate with its latch, placement (gate applied separately, as
/// in the app), the status debouncer, the 2 s placement grace, smoothing and
/// `RepCounter`. It does not touch the app's code; it only calls the same
/// public pieces, so a profile can be checked on a real clip in a unit test.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/exercise.dart';
import 'package:rep_counter_app/features/workout/domain/rep_tracker.dart';
import 'package:rep_counter_app/placement.dart';
import 'package:rep_counter_app/rep_counter.dart';

class PoseFixture {
  PoseFixture._(this.name, this.view, this.groundTruth, this.tMs, this.frames);

  factory PoseFixture.load(String name) {
    final d = jsonDecode(File('test/fixtures/$name.json').readAsStringSync())
        as Map<String, dynamic>;
    final names = (d['landmarks'] as List).cast<String>();
    final types = [
      for (final n in names) PoseLandmarkType.values.byName(n),
    ];
    final view = (d['view'] as List).cast<num>();
    final frames = <Landmarks?>[
      for (final f in d['frames'] as List)
        f == null
            ? null
            : Landmarks({
                for (var i = 0; i < types.length; i++)
                  types[i]: PoseLandmark(
                    type: types[i],
                    x: ((f as List)[i] as List)[0].toDouble(),
                    y: (f[i] as List)[1].toDouble(),
                    z: 0,
                    likelihood: (f[i] as List)[2].toDouble(),
                  ),
              }),
    ];
    return PoseFixture._(
      name,
      Size(view[0].toDouble(), view[1].toDouble()),
      d['ground_truth_reps'] as int,
      (d['t_ms'] as List).cast<int>(),
      frames,
    );
  }

  /// Same clip with other frame times or frames (e.g. resampled).
  factory PoseFixture.of(PoseFixture f,
          {required List<int> tMs, required List<Landmarks?> frames}) =>
      PoseFixture._(f.name, f.view, f.groundTruth, tMs, frames);

  final String name;
  final Size view;
  final int groundTruth;
  final List<int> tMs;
  final List<Landmarks?> frames;

  /// The same frames played [factor] times faster (a faster performer;
  /// the frame rate rises by the same factor, as on a phone camera).
  PoseFixture speedUp(double factor, {required int groundTruth}) =>
      PoseFixture._('$name x$factor', view, groundTruth,
          [for (final t in tMs) (t / factor).round()], frames);

  /// A derived clip: the frames of each segment (`fromMs`..`toMs` of this
  /// clip, played backwards when `reverse`), joined one after another at
  /// the clip's own frame step. Used to build negative cases from real
  /// poses (standing, shallow knee bends) without a new video.
  PoseFixture stitch(
      String name, List<({int fromMs, int toMs, bool reverse})> segments,
      {int groundTruth = 0}) {
    final step = tMs.length > 1 ? tMs[1] - tMs[0] : 133;
    final out = <Landmarks?>[];
    for (final seg in segments) {
      final idx = [
        for (var i = 0; i < tMs.length; i++)
          if (tMs[i] >= seg.fromMs && tMs[i] <= seg.toMs) i
      ];
      out.addAll((seg.reverse ? idx.reversed : idx).map((i) => frames[i]));
    }
    return PoseFixture._(name, view, groundTruth,
        [for (var i = 0; i < out.length; i++) i * step], out);
  }
}

class ReplayResult {
  ReplayResult(this.repMs, this.statuses, this.frames);

  /// Time of each counted rep, in ms from the start of the clip.
  final List<int> repMs;

  /// How many frames had each raw placement status (gate included).
  final Map<PlacementStatus, int> statuses;
  final int frames;

  int get reps => repMs.length;
  double share(PlacementStatus s) => (statuses[s] ?? 0) / frames;
}

ReplayResult replay(ExerciseProfile p, PoseFixture f, {S? strings}) {
  final s = strings ?? S.vi;
  final guide = guideFor(p, s);
  final latch = CountGateLatch(p.countGateGrace);
  final debouncer = StatusDebouncer();
  const placementGrace = Duration(seconds: 2);
  final counter = RepCounter(
    hi: p.repHi,
    lo: p.repLo,
    minAmplitude: p.minAmplitude,
    minPeriod: p.minPeriod,
    startFromTop: p.startFromTop,
  );
  final smooth = RollingMean(p.smoothWindow, maxAge: p.smoothDuration);
  final reps = <int>[];
  final statuses = <PlacementStatus, int>{};
  Duration? lastOk;

  for (var i = 0; i < f.tMs.length; i++) {
    final now = Duration(milliseconds: f.tMs[i]);
    final lm = f.frames[i];
    var gateState = CountGateState.open;
    final gate = p.countGate;
    if (lm != null && gate != null) {
      gateState = latch.update(gate(lm, p.minLikelihood), now);
    }
    var status = evaluatePlacement(
      profile: p,
      lm: lm,
      viewSize: f.view,
      guide: guide,
      strings: s,
      checkCountGate: false,
    ).status;
    if (lm != null &&
        gate != null &&
        gateState == CountGateState.closed &&
        status == PlacementStatus.ready) {
      status = PlacementStatus.wrongPose;
    }
    statuses[status] = (statuses[status] ?? 0) + 1;
    if (debouncer.update(status).canCount) lastOk = now;
    final canCount = lastOk != null && now - lastOk <= placementGrace;

    if (lm == null) {
      counter.onSignalLost();
      smooth.reset();
      latch.reset();
      continue;
    }
    if (!canCount || gateState == CountGateState.closed) {
      counter.onSignalLost();
      smooth.reset();
      continue;
    }
    if (gateState == CountGateState.holding) continue;
    final raw = p.signal(lm, p.minLikelihood);
    final vals = [raw.left, raw.right].whereType<double>().toList();
    if (vals.isEmpty) continue;
    final v = smooth.add(vals.reduce((a, b) => a + b) / vals.length, at: now);
    if (counter.update(v, now) != null) reps.add(f.tMs[i]);
  }
  return ReplayResult(reps, statuses, f.tMs.length);
}

/// `CombineArms.perArm` (dumbbell curl): one smoother and one [RepTracker]
/// per arm, reps merged by [TwoArmMerger], as in `CameraPage._consumePose`.
/// A frame where one arm has no signal interrupts that arm's tracker, as in
/// the app. Rep times are those of the accepted (merged) reps.
ReplayResult replayPerArm(ExerciseProfile p, PoseFixture f, {S? strings}) {
  final s = strings ?? S.vi;
  final guide = guideFor(p, s);
  final latch = CountGateLatch(p.countGateGrace);
  final debouncer = StatusDebouncer();
  const placementGrace = Duration(seconds: 2);
  RepTracker make() => RepTracker(
        counter: RepCounter(
          hi: p.repHi,
          lo: p.repLo,
          minAmplitude: p.minAmplitude,
          minPeriod: p.minPeriod,
          startFromTop: p.startFromTop,
        ),
        torsoDeviationDeg: p.torsoAngleTolerance,
      );
  final trackL = make(), trackR = make();
  final smoothL = RollingMean(p.smoothWindow, maxAge: p.smoothDuration);
  final smoothR = RollingMean(p.smoothWindow, maxAge: p.smoothDuration);
  final merger = TwoArmMerger();
  final reps = <int>[];
  final statuses = <PlacementStatus, int>{};
  Duration? lastOk;

  void take(List<RepEvent> events, String arm, Duration now) {
    for (final e in events) {
      if (e is RepCompleted && merger.accept(arm, now)) {
        reps.add(now.inMilliseconds);
      }
    }
  }

  for (var i = 0; i < f.tMs.length; i++) {
    final now = Duration(milliseconds: f.tMs[i]);
    final lm = f.frames[i];
    var gateState = CountGateState.open;
    final gate = p.countGate;
    if (lm != null && gate != null) {
      gateState = latch.update(gate(lm, p.minLikelihood), now);
    }
    var status = evaluatePlacement(
      profile: p,
      lm: lm,
      viewSize: f.view,
      guide: guide,
      strings: s,
      checkCountGate: false,
    ).status;
    if (lm != null &&
        gate != null &&
        gateState == CountGateState.closed &&
        status == PlacementStatus.ready) {
      status = PlacementStatus.wrongPose;
    }
    statuses[status] = (statuses[status] ?? 0) + 1;
    if (debouncer.update(status).canCount) lastOk = now;
    final canCount = lastOk != null && now - lastOk <= placementGrace;

    if (lm == null) {
      trackL.onInterrupted(now, RepAbortReason.signalLost);
      trackR.onInterrupted(now, RepAbortReason.signalLost);
      smoothL.reset();
      smoothR.reset();
      latch.reset();
      continue;
    }
    if (!canCount || gateState == CountGateState.closed) {
      trackL.onInterrupted(now, RepAbortReason.placementLost);
      trackR.onInterrupted(now, RepAbortReason.placementLost);
      smoothL.reset();
      smoothR.reset();
      continue;
    }
    if (gateState == CountGateState.holding) continue;
    final raw = p.signal(lm, p.minLikelihood);
    final vl = raw.left == null ? null : smoothL.add(raw.left!, at: now);
    take(trackL.update(PoseSample(at: now, signal: vl)), 'L', now);
    final vr = raw.right == null ? null : smoothR.add(raw.right!, at: now);
    take(trackR.update(PoseSample(at: now, signal: vr)), 'R', now);
  }
  return ReplayResult(reps, statuses, f.tMs.length);
}

/// Counted reps matched to eye-counted rep times (greedy, nearest first,
/// within [tolMs]): correct, missed and extra, as in the smoke report.
({int correct, int missed, int extra}) matchReps(
    List<int> counted, List<int> truth,
    {int tolMs = 1500}) {
  final used = <int>{};
  var correct = 0;
  for (final t in truth) {
    int? best;
    for (var i = 0; i < counted.length; i++) {
      if (used.contains(i)) continue;
      final d = (counted[i] - t).abs();
      if (d <= tolMs && (best == null || d < (counted[best] - t).abs())) {
        best = i;
      }
    }
    if (best != null) {
      used.add(best);
      correct++;
    }
  }
  return (
    correct: correct,
    missed: truth.length - correct,
    extra: counted.length - correct
  );
}
