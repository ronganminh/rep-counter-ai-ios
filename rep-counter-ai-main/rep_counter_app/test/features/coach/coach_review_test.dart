import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/exercise.dart';
import 'package:rep_counter_app/features/coach/coach_review_fallback.dart';
import 'package:rep_counter_app/features/coach/coach_review_payload.dart';
import 'package:rep_counter_app/features/coach/coach_review_rules.dart';
import 'package:rep_counter_app/features/credits/ai_coach_v2.dart';
import 'package:rep_counter_app/features/credits/ai_credits.dart';
import 'package:rep_counter_app/features/workout/data/workout_record.dart';
import 'package:rep_counter_app/features/workout/domain/rep_metric.dart';
import 'package:rep_counter_app/features/workout/domain/set_metric.dart';
import 'package:rep_counter_app/l10n/app_localizations.dart';

/// BR-05 PR A: rules file, validator (06 §6), on-phone summary (06 §5) and
/// the `workout_review` payload.

const _rulesAsset = 'assets/coach/coach_review_rules.json';
const _rulesServer = '../../supabase/contracts/coach_review_rules.json';
const _fixtures = '../../supabase/functions/ai-request/fixtures';

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

CoachReviewLines _lines(Map<String, dynamic> a, List<CoachTarget> next) =>
    CoachReviewLines(
      compare: a['compare'] as String,
      good: a['good'] as String,
      next: a['next'] as String,
      nextAction: a['next_action'] as String?,
      nextSession: next,
    );

AppLocalizations _l(String locale) => lookupAppLocalizations(Locale(locale));

String _exercise(String id, String locale) =>
    exerciseNameFor(id, S.of(locale == 'vi' ? AppLanguage.vi : AppLanguage.en));

const _weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

/// A sample's previous workout with `day` in [locale] (the file has it in
/// the sample's own locale).
Map<String, Object?>? _previousIn(Map<String, dynamic> sample, String locale) {
  final p = sample['previous'] as Map<String, dynamic>?;
  if (p == null) return null;
  final from = _l(sample['locale'] as String);
  final key =
      _weekdays.firstWhere((k) => from.coachReviewWeekday(k) == p['day']);
  return {...p, 'day': _l(locale).coachReviewWeekday(key)};
}

Map<String, Object?> _context(Map<String, dynamic> sample, String locale) => {
      'workout': sample['workout'],
      'previous': _previousIn(sample, locale),
      ...(sample['plan'] as Map<String, dynamic>),
    };

WorkoutRecord _record(
  String id,
  DateTime at, {
  required List<int> sets,
  int? rest,
  double pace = 2.1,
  int flagged = 1,
  List<StoredRep>? details,
}) {
  final reps = sets.fold<int>(0, (a, b) => a + b);
  return WorkoutRecord(
    id: id,
    exerciseId: 'push_up',
    exerciseName: 'Push-up',
    startedAt: at,
    durationSeconds: 412,
    reps: reps,
    sets: sets.length,
    targetReps: null,
    poseFrames: 2470,
    readyFrames: 2300,
    lostFrames: 37,
    restAvgSeconds: rest,
    quality: WorkoutQuality(
      flaggedReps: flagged,
      avgRepSeconds: pace,
      avgAmplitude: 71.4,
      amplitudeDropPercent: 7.4,
      leftRightDiffPercent: 4.8,
      qualityScore: 82,
      rangeOfMotion: 80,
      cadenceConsistency: 81,
      leftRightBalance: 90,
      poseAlignment: 85,
      hasEnoughData: true,
    ),
    repDetails: details ??
        [
          for (final (i, n) in sets.indexed)
            for (var r = 0; r < n; r++)
              StoredRep(seconds: pace, setIndex: i + 1, flagged: false),
        ],
  );
}

RepMetric _rep(int index, int set, double start, double end) => RepMetric(
      index: index,
      setIndex: set,
      flags: const {},
      observation: RepObservation(
        startedAt: Duration(milliseconds: (start * 1000).round()),
        bottomAt: Duration(milliseconds: ((start + end) * 500).round()),
        completedAt: Duration(milliseconds: (end * 1000).round()),
        bottomAngle: 80,
        topAngle: 160,
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final rules = CoachReviewRules.fromJson(_json(_rulesAsset));
  final samples = (_json('$_fixtures/review_samples.json')['samples'] as List)
      .cast<Map<String, dynamic>>();
  final examples = _json('$_fixtures/review_examples.json');

  group('rules file', () {
    test('the app copy is byte-identical to the server contract', () {
      expect(File(_rulesAsset).readAsBytesSync(),
          File(_rulesServer).readAsBytesSync());
    });

    test('is bundled and matches 06 §1/§2 and the next_action enum', () async {
      final bundled = await CoachReviewRules.load();
      expect(bundled.maxSentences, 3);
      expect(bundled.maxChars, 160);
      expect(bundled.fields, ['compare', 'good', 'next']);
      expect(bundled.nextActions, [
        'same',
        'add_rep',
        'add_set',
        'less_rest',
        'more_rest',
        'depth',
        'pace',
        'placement'
      ]);
      expect(bundled.banned,
          containsAll(['great job', 'keep it up', 'làm tốt lắm', 'cố lên']));
    });
  });

  group('validator (06 §6, AC3)', () {
    final good = (examples['good'] as List).cast<Map<String, dynamic>>();
    final bad = (examples['bad'] as List).cast<Map<String, dynamic>>();
    final t1 = good.firstWhere((e) => e['id'] == 'T1');

    for (final e in good) {
      for (final locale in ['en', 'vi']) {
        test('accepts ${e['id']} ($locale)', () {
          final context = (e['context'] as Map<String, dynamic>)[locale]
              as Map<String, dynamic>;
          final review = _lines(
              (e['answers'] as Map<String, dynamic>)[locale]
                  as Map<String, dynamic>,
              CoachTarget.listFrom(e['next_session']));
          expect(
              CoachReviewValidator.violations(review,
                  context: context, locale: locale, rules: rules),
              isEmpty);
        });
      }
    }

    for (final e in bad) {
      for (final locale in ['en', 'vi']) {
        test('rejects ${e['id']} ($locale)', () {
          final context = (t1['context'] as Map<String, dynamic>)[locale]
              as Map<String, dynamic>;
          final review = _lines(
              (e['answers'] as Map<String, dynamic>)[locale]
                  as Map<String, dynamic>,
              CoachTarget.listFrom(e['next_session']));
          final v = CoachReviewValidator.violations(review,
              context: context, locale: locale, rules: rules);
          expect(v, isNotEmpty);
          expect(v, containsAll(e['expected_violations'] as List));
        });
      }
    }

    final t1Context =
        (t1['context'] as Map<String, dynamic>)['en'] as Map<String, dynamic>;
    final t1En = _lines(
        (t1['answers'] as Map<String, dynamic>)['en'] as Map<String, dynamic>,
        CoachTarget.listFrom(t1['next_session']));
    List<String> check(CoachReviewLines r, {String locale = 'en'}) =>
        CoachReviewValidator.violations(r,
            context: t1Context, locale: locale, rules: rules);
    CoachReviewLines withLine(int i, String s) => CoachReviewLines(
        compare: i == 0 ? s : t1En.compare,
        good: i == 1 ? s : t1En.good,
        next: i == 2 ? s : t1En.next,
        nextAction: t1En.nextAction,
        nextSession: t1En.nextSession);

    test('each rule on its own', () {
      expect(check(withLine(1, 'Your pace held at 2.1 s. Then it dropped.')),
          contains('multiple_sentences'));
      expect(
          check(withLine(1, 'Your pace held at 2.1 s 💪')), contains('emoji'));
      expect(check(withLine(1, 'You did 36 reps, awesome.')),
          contains('banned_phrase'));
      expect(check(withLine(1, 'You did 36 reps, AWESOME.')),
          contains('banned_phrase'));
      // Whole words only: "fat" is not found in "fatigue".
      expect(check(withLine(1, 'No fatigue showed in the last 11 reps.')),
          isEmpty);
      expect(check(withLine(0, 'Better than Monday on every set.')),
          contains('compare_needs_number'));
      expect(check(withLine(2, 'Next time go a bit deeper on every rep.')),
          contains('next_needs_number_or_action'));
      expect(
          check(CoachReviewLines(
              compare: t1En.compare,
              good: t1En.good,
              next: 'Next time go a bit deeper on every rep.',
              nextAction: 'depth')),
          isEmpty);
      expect(
          check(CoachReviewLines(
              compare: t1En.compare,
              good: t1En.good,
              next: t1En.next,
              nextAction: 'sprint',
              nextSession: t1En.nextSession)),
          contains('next_action_unknown'));
      expect(check(withLine(1, 'Set cuối giữ được 11 rep.')),
          contains('language'));
      expect(check(t1En, locale: 'vi'), contains('language'));
      expect(check(withLine(1, 'Your last set held 11 reps ${'a' * 150}.')),
          contains('too_long'));
    });

    test('numbers: data, differences, rounded %, targets and 0 only', () {
      // 36 vs 32 reps is 12.5 % up: 13 % and 12.5 % both pass.
      expect(
          check(withLine(1, 'That is 13 % more reps than Monday.')), isEmpty);
      expect(
          check(withLine(1, 'That is 12,5 % more reps than Monday.')), isEmpty);
      // Pace 2.4 → 2.1 is 0.3 s faster.
      expect(check(withLine(1, 'Each rep was 0.3 s faster than Monday.')),
          isEmpty);
      expect(check(withLine(1, 'Each rep was 0.7 s faster than Monday.')),
          contains('number_not_allowed'));
      expect(check(withLine(1, 'You did 50 reps.')),
          contains('number_not_allowed'));
    });

    test('sample 18: 1.95 s may be written 1.95, 1,95, 2 or 2,0', () {
      final s = samples.firstWhere((s) => s['id'] == 18);
      final accepted = s['accepted_compare'] as Map<String, dynamic>;
      for (final locale in ['en', 'vi']) {
        final context = _context(s, locale);
        final fb = CoachReviewFallback.build(context,
            l: _l(locale),
            locale: locale,
            exerciseName: _exercise('push_up', locale));
        for (final c in (accepted[locale] as List).cast<String>()) {
          final r = CoachReviewLines(
              compare: c,
              good: fb.good,
              next: fb.next,
              nextAction: fb.nextAction,
              nextSession: fb.nextSession);
          expect(
              CoachReviewValidator.violations(r,
                  context: context, locale: locale, rules: rules),
              isEmpty,
              reason: c);
        }
      }
      expect(CoachReviewNumbers.round(1.95, 1), 2.0);
      expect(CoachReviewNumbers.parse('nhịp 2,0 giây và 1.95 s'), [2.0, 1.95]);
    });

    test('rest that was not measured is not mentioned in sentence 1', () {
      final s = samples.firstWhere((s) => s['id'] == 8);
      final context = _context(s, 'en');
      const r = CoachReviewLines(
          compare: '34 reps, 3 more than Tuesday, with less rest.',
          good: 'Your best set reached 12 reps.',
          next: 'Next time: 3 × 12.');
      expect(
          CoachReviewValidator.violations(r,
              context: context, locale: 'en', rules: rules),
          contains('rest_not_measured'));
    });
  });

  group('on-phone summary (06 §5, AC2)', () {
    for (final s in samples) {
      for (final locale in ['en', 'vi']) {
        test('sample ${s['id']} ($locale) passes the validator', () {
          final context = _context(s, locale);
          final workout = s['workout'] as Map<String, dynamic>;
          final r = CoachReviewFallback.build(context,
              l: _l(locale),
              locale: locale,
              exerciseName: _exercise(workout['exercise'] as String, locale));
          expect(r.lines, hasLength(3));
          for (final line in r.lines) {
            expect(line.trim(), isNotEmpty);
            expect(line.runes.length, lessThanOrEqualTo(160), reason: line);
          }
          expect(
              CoachReviewValidator.violations(r,
                  context: context, locale: locale, rules: rules),
              isEmpty,
              reason: r.lines.join('\n'));
          // AC4: sentence 1 always has a number of this workout.
          expect(r.compare, contains('${workout['reps']}'));
        });
      }
    }

    String line(int id, String locale, int i) {
      final s = samples.firstWhere((s) => s['id'] == id);
      final w = s['workout'] as Map<String, dynamic>;
      return CoachReviewFallback.build(_context(s, locale),
              l: _l(locale),
              locale: locale,
              exerciseName: _exercise(w['exercise'] as String, locale))
          .lines[i];
    }

    test('templates: reps up, down, first workout (EN and VI)', () {
      expect(line(1, 'en', 0),
          '36 reps, 4 more than Monday, at 2.1 s per rep instead of 2.4, with 75 s rest instead of 90.');
      expect(line(1, 'en', 1),
          'Your last set held 11 reps where Monday ended at 9.');
      expect(line(1, 'en', 2), 'Next time: 3 × 13 with 75 s rest.');
      expect(line(2, 'vi', 0),
          '36 rep, hơn thứ Hai 4 rep, nhịp 2,1 giây/rep thay vì 2,4, nghỉ 75 giây thay vì 90.');
      expect(line(2, 'vi', 2), 'Buổi sau: 3 × 13, nghỉ 75 giây.');
      expect(line(3, 'en', 0),
          '28 reps against 32 on Monday, at 2.3 s per rep instead of 2.4, with 120 s rest instead of 90.');
      expect(line(3, 'en', 1), 'Your best set reached 12 reps.');
      expect(line(3, 'en', 2), 'Keep 3 × 10 until every set reaches it.');
      expect(line(5, 'en', 0),
          'First push-up workout: 3 sets, 26 reps, at 2.5 s per rep.');
      expect(line(5, 'en', 1), 'Every set reached at least 8 reps.');
      expect(line(5, 'en', 2), 'Next time repeat 3 × 9 so you can compare.');
      expect(line(6, 'vi', 0),
          'Buổi hít đất đầu tiên: 3 set, 26 rep, nhịp 2,5 giây/rep.');
    });

    test('sample 8: no rest measured, nothing said about rest', () {
      for (final locale in ['en', 'vi']) {
        expect(line(8, locale, 0),
            isNot(contains(locale == 'en' ? 'rest' : 'nghỉ')));
        expect(line(8, locale, 2),
            isNot(contains(locale == 'en' ? 'rest' : 'nghỉ')));
      }
    });

    test('sample 13: over the target, sentence 3 adds at most 10 %', () {
      expect(line(13, 'en', 2), 'Next time: 3 × 11 with 86 s rest.');
    });

    test('sample 17: 14 days back is "last time", not a weekday', () {
      expect(line(17, 'en', 0), startsWith('30 reps against 33 last time'));
      expect(line(17, 'vi', 0), startsWith('30 rep so với 33 rep lần trước'));
    });
  });

  group('payload (BR-05 PR A §1)', () {
    final l = _l('en');
    final monday = DateTime(2026, 11, 2, 18);
    final wednesday = DateTime(2026, 11, 4, 18);
    final now = _record('now', wednesday, sets: [13, 12, 11], rest: 75);
    final before = _record('before', monday,
        sets: [12, 11, 9], rest: 90, pace: 2.4, flagged: 3);

    test('set_reps from rep_details, rest_avg_sec when measured', () {
      final w = CoachReviewPayload.workout(now);
      expect(w['set_reps'], [13, 12, 11]);
      expect(w['rest_avg_sec'], 75);
      expect(w['reps'], 36);
    });

    test('keys left out when not measured', () {
      final noRest = _record('x', wednesday, sets: [13, 12, 11]);
      final w = CoachReviewPayload.workout(noRest);
      expect(w.containsKey('rest_avg_sec'), isFalse);
      expect(w['set_reps'], [13, 12, 11]);
      // A resumed workout keeps detail only after resuming: no set_reps.
      final resumed = WorkoutRecord(
          id: 'r',
          exerciseId: 'push_up',
          exerciseName: 'Push-up',
          startedAt: wednesday,
          durationSeconds: 300,
          reps: 30,
          sets: 3,
          targetReps: null,
          poseFrames: 0,
          readyFrames: 0,
          lostFrames: 0,
          repDetails: const [
            StoredRep(seconds: 2, setIndex: 1, flagged: false),
          ]);
      expect(
          CoachReviewPayload.workout(resumed).containsKey('set_reps'), isFalse);
      final manual = WorkoutRecord(
          id: 'm',
          exerciseId: 'push_up',
          exerciseName: 'Push-up',
          startedAt: wednesday,
          durationSeconds: 0,
          reps: 20,
          sets: 2,
          targetReps: null,
          poseFrames: 0,
          readyFrames: 0,
          lostFrames: 0,
          manual: true);
      expect(CoachReviewPayload.workout(manual).keys,
          isNot(contains(anyOf('set_reps', 'rest_avg_sec'))));
    });

    test('previous: same exercise, with weekday and days_ago', () {
      final other = WorkoutRecord(
          id: 'curl',
          exerciseId: 'curl',
          exerciseName: 'Curl',
          startedAt: DateTime(2026, 11, 3, 18),
          durationSeconds: 100,
          reps: 20,
          sets: 2,
          targetReps: null,
          poseFrames: 0,
          readyFrames: 0,
          lostFrames: 0);
      final c = CoachReviewPayload.context(now, [now, other, before], l);
      final p = c['previous'] as Map<String, Object?>;
      expect(p['reps'], 32);
      expect(p['set_reps'], [12, 11, 9]);
      expect(p['rest_avg_sec'], 90);
      expect(p['day'], 'Monday');
      expect(p['days_ago'], 2);
      expect(
          CoachReviewPayload.context(
              now, [now, other, before], _l('vi'))['previous'],
          containsPair('day', 'thứ Hai'));
      expect((c['workout'] as Map)['set_reps'], [13, 12, 11]);
      expect(c['manual'], isFalse);
      expect(c['started_at'], now.startedAt.toUtc().toIso8601String());
      // First workout of this exercise: previous is null.
      expect(CoachReviewPayload.context(before, [now, before], l)['previous'],
          isNull);
    });

    test('free feedback payload (toAiPayload) is unchanged', () {
      expect(now.toAiPayload().keys,
          isNot(contains(anyOf('set_reps', 'rest_avg_sec', 'previous'))));
    });

    test('rest from rep timestamps: average gap between sets', () {
      final sets = [
        SetMetric(index: 1, reps: [_rep(1, 1, 0, 2), _rep(2, 1, 2, 4)]),
        SetMetric(index: 2, reps: [_rep(3, 2, 64, 66), _rep(4, 2, 66, 68)]),
        SetMetric(index: 3, reps: [_rep(5, 3, 148, 150)]),
      ];
      // 64 - 4 = 60 s, 148 - 68 = 80 s.
      expect(WorkoutRecord.restBetweenSets(sets), 70);
      expect(WorkoutRecord.restBetweenSets(sets.take(1).toList()), isNull);
      // A gap over 10 minutes (paused, left the app) is not rest.
      expect(
          WorkoutRecord.restBetweenSets([
            sets[0],
            SetMetric(index: 2, reps: [_rep(3, 2, 700, 702)]),
          ]),
          isNull);
    });

    test('rest_avg_sec survives the saved JSON; legacy records have none', () {
      final back = WorkoutRecord.fromJson(now.toJson());
      expect(back.restAvgSeconds, 75);
      expect(back.copyWith(aiFeedback: 'x').restAvgSeconds, 75);
      final legacy = now.toJson()..remove('rest_avg_sec');
      expect(WorkoutRecord.fromJson(legacy).restAvgSeconds, isNull);
      expect(
          WorkoutRecord.fromJson(_record('y', wednesday, sets: [1]).toJson())
              .toJson(),
          isNot(contains('rest_avg_sec')));
    });
  });

  test('CoachAnswer: v3 fields parsed, older answers still parse', () {
    final v3 = CoachAnswer.parse(CreditedRequest.workoutReview, {
      'compare': 'a 1',
      'good': 'b',
      'next': 'c 2',
      'next_action': 'add_rep',
      'next_session': const [],
    }) as CoachWorkoutReview;
    expect(v3.hasThreeLines, isTrue);
    expect(v3.nextAction, 'add_rep');
    expect(v3.fixes, ['c 2']);
    final old = CoachAnswer.parse(CreditedRequest.workoutReview, {
      'summary': 'All sets done.',
      'fixes': ['Rest 90 s.'],
      'next_session': const [],
    }) as CoachWorkoutReview;
    expect(old.hasThreeLines, isFalse);
    expect(old.summary, 'All sets done.');
  });
}
