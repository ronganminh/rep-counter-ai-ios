import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/config/feature_flags.dart';
import 'package:rep_counter_app/exercise.dart';
import 'package:rep_counter_app/main.dart';

/// Plan 07 PR B: the clip smoke set is measure-only and separate from the
/// three reference replays.
void main() {
  Map<String, dynamic> read(String path) =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

  test('CI video mode opens a locked exercise (pull-up) by id', () {
    // The store build hides pull-up; the replay must still be able to run it.
    expect(FeatureFlags.visibleExerciseIds, isNot(contains('pull_up')));
    expect(ciVideoProfile('pull_up'), same(pullUp));
    expect(ciVideoProfile('curl'), same(dumbbellCurl));
    // Default and unknown ids keep the reference replays on push-up.
    expect(ciVideoProfile('push_up'), same(pushUp));
    expect(ciVideoProfile('nope'), same(pushUp));
  });

  test('clip smoke manifest is eye-counted and consistent', () {
    final set = read('test/fixtures/clip_smoke_set.json');
    final clips = set['clips'] as Map<String, dynamic>;
    expect(
        clips.keys,
        containsAll(
            ['clip-pull-up-l02', 'clip-curl-b01', 'clip-real-curl-img0967']));
    // 7 push-up + 2 curl (L-D62) + 3 squat + 1 crunch + 1 jumping jack
    // (plan 11, beta L-D70).
    expect(clips.keys.where((k) => k.startsWith('clip-pexels-')).length, 14);
    final ids = allExercises.map((p) => p.id).toSet();
    for (final entry in clips.entries) {
      final c = entry.value as Map<String, dynamic>;
      expect(ids, contains(c['exercise']), reason: entry.key);
      expect(c['sha256'], matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(c['bytes'], isA<int>());
      expect(c['human_ground_truth'],
          (c['loops'] as int) * (c['reps_per_loop'] as int));
      switch (c['kind']) {
        case 'sample':
          expect(c['counted_by'], 'eye, sample clip');
          expect(c['url'], contains('@${set['source_tag']}/'));
        case 'owner_recording':
          expect(c['loops'], 1);
          expect(c['counted_by'], startsWith('eye'));
          // `human_reviewed` may only be true once a named person has
          // checked the count (IMG_0967: PM, 2026-12-18, see
          // docs/qa/GROUND_TRUTH_v2.md).
          expect(c['human_reviewed'], c['reviewed_by'] != null,
              reason: 'flip only after a person checks the count');
          if (c['human_reviewed'] == true) {
            expect(c['reviewed_by'], isNotEmpty, reason: entry.key);
            expect(c['review_evidence'], isNotEmpty, reason: entry.key);
          }
          if (c['source'] == 'private') {
            // QA P1 (#158): the link of a person's video is not published in
            // this public repo; CI reads it from the OWNER_CLIP_URLS secret.
            expect(c['source_id'], isNotEmpty, reason: entry.key);
            expect(c.containsKey('url'), isFalse, reason: entry.key);
            expect(c.containsKey('drive_id'), isFalse, reason: entry.key);
          } else {
            expect(c['url'], contains(c['drive_id']));
          }
          expect(c['transcode'], {'fps': 5, 'width': 720, 'height': 1280});
          final duration = c['duration_ms'] as int;
          final sets = (c['sets'] as List).cast<Map<String, dynamic>>();
          var total = 0;
          var lastEnd = -1;
          for (final s in sets) {
            // Curl sets list each side of the picture; push-up sets list
            // one rep time per rep (`rep_times_ms`).
            final reps = s.containsKey('rep_times_ms')
                ? (s['rep_times_ms'] as List).cast<int>()
                : [
                    ...(s['image_left_ms'] as List).cast<int>(),
                    ...(s['image_right_ms'] as List).cast<int>(),
                  ];
            expect(s['reps'], reps.length, reason: 'set ${s['set']}');
            total += reps.length;
            final walkIn = s['walk_in_ms'] as int;
            final ready = s['ready_ms'] as int;
            final first = s['first_rep_ms'] as int;
            final end = s['end_ms'] as int;
            expect(walkIn, greaterThan(lastEnd));
            expect(walkIn <= ready && ready <= first && first < end, isTrue);
            expect(end, lessThanOrEqualTo(duration));
            expect(reps.reduce((a, b) => a < b ? a : b), first);
            expect(reps.every((t) => t >= first && t <= end), isTrue);
            lastEnd = end;
            // No eye-counted rep falls inside a rest window.
            for (final r in (c['rest_ms'] as List).cast<List>()) {
              expect(reps.any((t) => t >= r[0] && t <= r[1]), isFalse);
            }
          }
          expect(total, c['human_ground_truth']);
          // A wrongly placed clip (#158) is judged on extras and guidance,
          // not recall.
          if (c['expect'] != null) {
            final e = c['expect'] as Map<String, dynamic>;
            expect(e['kind'], 'placement_wrong', reason: entry.key);
            expect(e['extra_reps_max'], 0, reason: entry.key);
            expect(e['guidance'], 'tooFar', reason: entry.key);
          }
        case 'pexels':
          // Plan 11 PR B: whole-body Pexels clips, kept out of the repo.
          final id = c['pexels_id'] as String;
          expect(entry.key, endsWith('-$id'));
          expect(c['exercise'],
              anyOf('push_up', 'curl', 'squat', 'situp', 'jumping_jack'));
          expect(c['loops'], 1);
          expect(c['license'], 'Pexels License');
          expect(c['credit'], 'pexels.com/video/$id');
          expect(c['page'], 'https://www.pexels.com/video/$id/');
          expect(c['download'], 'https://www.pexels.com/download/video/$id/');
          expect(c['url'],
              startsWith('https://videos.pexels.com/video-files/$id/'));
          expect(c['counted_by'], startsWith('eye'));
          expect(c['human_reviewed'], isFalse,
              reason: 'flip only after the owner confirms the count');
          final tc = c['transcode'] as Map<String, dynamic>;
          expect(tc['fps'], 5);
          expect({tc['width'], tc['height']}, {720, 1280});
          final duration = c['duration_ms'] as int;
          final trim = c['trim'] as Map<String, dynamic>?;
          final start = trim == null ? 0 : trim['start_ms'] as int;
          final end = trim == null ? duration : trim['end_ms'] as int;
          expect(0 <= start && start < end && end <= duration, isTrue);
          final times = (c['rep_times_ms'] as List).cast<int>();
          expect(times.length, c['human_ground_truth']);
          for (var i = 0; i < times.length; i++) {
            expect(times[i] - start, greaterThanOrEqualTo(0));
            expect(times[i], lessThan(end));
            if (i > 0) expect(times[i], greaterThan(times[i - 1]));
          }
          if (c.containsKey('rep_arms')) {
            expect((c['rep_arms'] as List).length, times.length);
          }
        default:
          fail('${entry.key}: unknown kind ${c['kind']}');
      }
    }
  });

  test('owner recordings stay out of the repo', () {
    // Only the link, size and hash are kept; the video is never committed.
    final clips = read('test/fixtures/clip_smoke_set.json')['clips'] as Map;
    for (final entry in clips.entries) {
      final c = entry.value as Map<String, dynamic>;
      if (c['kind'] == 'pexels') {
        // No Pexels video file is committed anywhere in the repo.
        final tracked = Process.runSync(
                'git', ['ls-files', '--', '*${c['pexels_id']}*.mp4']).stdout
            as String;
        expect(tracked.trim(), isEmpty, reason: entry.key);
        continue;
      }
      if (c['kind'] != 'owner_recording') continue;
      final name = c['source_name'] as String;
      final tracked =
          Process.runSync('git', ['ls-files', '--', '*$name']).stdout as String;
      expect(tracked.trim(), isEmpty, reason: name);
      expect(File('test/fixtures/$name').existsSync(), isFalse);
    }
  });

  test('the smoke set never touches the reference baselines', () {
    final reference = read('test/fixtures/video_ground_truth.json');
    final clips = read('test/fixtures/clip_smoke_set.json')['clips'] as Map;
    expect(reference.keys.toSet().intersection(clips.keys.toSet()), isEmpty);
    expect(reference.keys,
        containsAll(['pushup-a', 'pushup-b', 'pushup-rest-regression']));
  });
}
