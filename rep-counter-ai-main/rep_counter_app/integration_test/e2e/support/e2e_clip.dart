// A pose clip for the E2E replay camera (L-D74): ML Kit landmarks per frame,
// indexed by `PoseLandmarkType.index` (33 slots, null = not detected), in
// pixels of [view], with a likelihood. Frames are fed at their real times.

import 'dart:ui';

class E2eClip {
  const E2eClip({
    required this.name,
    required this.exercise,
    required this.view,
    required this.tMs,
    required this.frames,
    required this.expectedReps,
  });

  final String name;

  /// Exercise id in the app (`push_up`, `squat`, `situp`, `jumping_jack`).
  final String exercise;
  final Size view;
  final List<int> tMs;

  /// Per frame: 33 entries of `[x, y, likelihood]` or null; null frame = no
  /// person.
  final List<List<List<double>?>?> frames;

  /// Reps a person counts on the clip (fixture ground truth).
  final int expectedReps;

  /// Frame [index] held still for [ms] at the clip's frame step (negative
  /// case: a person who does not move must count 0).
  E2eClip hold(int index, {int ms = 12000}) {
    final step = tMs.length > 1 ? tMs[1] - tMs[0] : 133;
    final n = ms ~/ step;
    return E2eClip(
        name: '$name still@$index',
        exercise: exercise,
        view: view,
        tMs: [for (var i = 0; i < n; i++) i * step],
        frames: List.filled(n, frames[index]),
        expectedReps: 0);
  }

  /// A landscape clip placed in a portrait camera frame (the same person,
  /// filmed with the phone upright: more room above and below). The app's
  /// preview is portrait, so a landscape frame would be cropped at the
  /// sides. Portrait clips are returned unchanged.
  E2eClip portrait() {
    if (view.height >= view.width) return this;
    final h = (view.width * 16 / 9).roundToDouble();
    final dy = (h - view.height) / 2;
    return E2eClip(
        name: name,
        exercise: exercise,
        view: Size(view.width, h),
        tMs: tMs,
        frames: [
          for (final f in frames)
            f == null
                ? null
                : [
                    for (final l in f)
                      l == null ? null : [l[0], l[1] + dy, l[2]],
                  ],
        ],
        expectedReps: expectedReps);
  }
}
