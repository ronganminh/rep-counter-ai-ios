import 'dart:math' as math;

import '../../l10n/app_localizations.dart';
import '../credits/ai_coach_v2.dart';
import 'coach_review_rules.dart';

/// 06 §5: the on-phone summary, three sentences built from templates (ARB
/// `coachReviewFb*`) and the same numbers as the request context. Shown,
/// labelled "Summary from your numbers", when the phone is offline (no
/// request, no credit), when the server fails or answers `invalid_answer`,
/// or when its answer does not pass [CoachReviewValidator]. Never called
/// "Coach".
abstract final class CoachReviewFallback {
  /// A previous workout more than this many days back is "last time", not
  /// a weekday.
  static const weekdayWithinDays = 6;

  /// [context] is the `workout_review` context ([CoachReviewPayload.context]
  /// plus the plan's, `CoachPlan.context`). [exerciseName] is the display
  /// name in [locale].
  static CoachReviewLines build(
    Map<String, Object?> context, {
    required AppLocalizations l,
    required String locale,
    required String exerciseName,
  }) {
    final w = _map(context['workout']) ?? const <String, Object?>{};
    final p = _map(context['previous']);
    final exercise = w['exercise'] is String ? w['exercise'] as String : '';
    final reps = math.max(0, _int(w['reps']) ?? 0);
    final sets = math.max(1, _int(w['sets']) ?? 1);
    final setReps = _ints(w['set_reps']);
    final pace = _pace(w);
    final rest = _positive(w['rest_avg_sec']);
    final plan = _planTarget(context, exercise);
    final perSet = plan?.reps ?? (sets == 1 ? _int(w['target_reps']) : null);
    final nextSets = plan?.sets ?? sets;
    String fmt(double v) => CoachReviewNumbers.format(v, locale);
    final avg = (reps / sets).round();

    String compare, good, next, action;
    int nextReps;

    if (p == null) {
      compare = l.coachReviewFbFirst(exerciseName.toLowerCase(), sets, reps,
          pace == null ? '' : l.coachReviewFbPace(fmt(pace)));
      final min = setReps?.reduce(math.min);
      good = min != null && setReps!.length > 1
          ? l.coachReviewFbAtLeast(min)
          : sets == 1
              ? l.coachReviewFbOneSet(reps)
              : l.coachReviewFbAllSets(sets);
      nextReps = math.max(1, (min ?? avg) + 1);
      next = l.coachReviewFbRepeat(sets, nextReps);
      action = 'same';
      return _lines(
          compare, good, next, action, exercise, sets, nextReps, rest);
    }

    final prevReps = _int(p['reps']) ?? 0;
    final prevSetReps = _ints(p['set_reps']);
    final daysAgo = _int(p['days_ago']);
    final weekday = p['day'] is String &&
            (p['day'] as String).trim().isNotEmpty &&
            daysAgo != null &&
            daysAgo <= weekdayWithinDays
        ? (p['day'] as String).trim()
        : null;
    final day = weekday ?? l.coachReviewLastTime;
    final prevPace = _pace(p);
    final prevRest = _positive(p['rest_avg_sec']);
    // "instead of" only when the number changed.
    final paceClause = pace == null
        ? ''
        : prevPace == null || fmt(prevPace) == fmt(pace)
            ? l.coachReviewFbPace(fmt(pace))
            : l.coachReviewFbPaceVs(fmt(pace), fmt(prevPace));
    final restClause = rest == null
        ? ''
        : prevRest == null || prevRest == rest
            ? l.coachReviewFbRest(rest)
            : l.coachReviewFbRestVs(rest, prevRest);

    String best() => setReps != null
        ? l.coachReviewFbBestSet(setReps.reduce(math.max))
        : sets == 1
            ? l.coachReviewFbOneSet(reps)
            : l.coachReviewFbAllSets(sets);

    if (reps > prevReps) {
      compare =
          l.coachReviewFbUp(reps, reps - prevReps, day, paceClause, restClause);
      // 06 §5: last set held → fewer flagged reps → target met → pace.
      final flagged = _int(w['flagged_reps']);
      final prevFlagged = _int(p['flagged_reps']);
      if (setReps != null &&
          prevSetReps != null &&
          setReps.length > 1 &&
          prevSetReps.length > 1 &&
          setReps.last > prevSetReps.last) {
        good = l.coachReviewFbLastSetHeld(setReps.last, day, prevSetReps.last);
      } else if (setReps != null &&
          setReps.length > 1 &&
          setReps.last >= setReps.first) {
        good = l.coachReviewFbLastSetNoDrop(setReps.last, setReps.first);
      } else if (w['has_enough_data'] == true &&
          p['has_enough_data'] == true &&
          flagged != null &&
          prevFlagged != null &&
          flagged < prevFlagged) {
        good = l.coachReviewFbFlaggedDown(prevFlagged, flagged);
      } else if (perSet != null &&
          (setReps != null
              ? setReps.every((r) => r >= perSet)
              : sets == 1 && reps >= perSet)) {
        good = l.coachReviewFbTargetMet(perSet);
      } else if (pace != null) {
        good = l.coachReviewFbSteadyPace(fmt(pace));
      } else {
        good = best();
      }
      // One more rep a set, from the plan target when the workout beat it
      // (08 §4: at most ~10 % up).
      final base = perSet == null ? avg : math.min(perSet, avg);
      nextReps = math.max(1, base + 1);
      next = l.coachReviewFbNextUp(nextSets, nextReps,
          rest == null ? '' : l.coachReviewFbNextRest(rest));
      action = 'add_rep';
    } else {
      compare = l.coachReviewFbAgainst(
          reps,
          prevReps,
          weekday == null ? day : l.coachReviewOnDay(weekday),
          paceClause,
          restClause);
      good = best();
      nextReps = math.max(1, perSet ?? setReps?.reduce(math.max) ?? avg);
      next = l.coachReviewFbKeep(nextSets, nextReps);
      action = 'same';
    }
    return _lines(
        compare, good, next, action, exercise, nextSets, nextReps, rest);
  }

  static CoachReviewLines _lines(String compare, String good, String next,
          String action, String exercise, int sets, int reps, int? rest) =>
      CoachReviewLines(
        compare: compare,
        good: good,
        next: next,
        nextAction: action,
        nextSession: [
          CoachTarget(
              exerciseId: exercise,
              sets: sets,
              reps: reps,
              restSeconds: rest ?? 0,
              change: TargetChange.maintain),
        ],
      );

  /// The plan's per-set target for [exercise]: the next session's template
  /// first, then any template.
  static ({int sets, int reps})? _planTarget(
      Map<String, Object?> context, String exercise) {
    final plan = _map(context['plan']);
    final templates = plan?['templates'];
    if (templates is! List) return null;
    final upcoming = plan?['upcoming'];
    final first = upcoming is List && upcoming.isNotEmpty
        ? (_map(upcoming.first)?['template_id'])
        : null;
    final ordered = [
      ...templates.where((t) => t is Map && t['id'] == first),
      ...templates.where((t) => !(t is Map && t['id'] == first)),
    ];
    for (final t in ordered) {
      final targets = _map(t)?['targets'];
      if (targets is! List) continue;
      for (final x in targets) {
        final m = _map(x);
        if (m == null || m['exercise_id'] != exercise) continue;
        final s = _int(m['sets']), r = _int(m['reps']);
        if (s != null && s > 0 && r != null && r > 0) return (sets: s, reps: r);
      }
    }
    return null;
  }

  static double? _pace(Map<String, Object?> m) {
    final v = m['avg_rep_sec'];
    return m['has_enough_data'] == true && v is num && v > 0
        ? v.toDouble()
        : null;
  }

  static int? _positive(Object? v) => v is num && v > 0 ? v.round() : null;

  static int? _int(Object? v) => v is num ? v.round() : null;

  static List<int>? _ints(Object? v) {
    if (v is! List || v.isEmpty) return null;
    final out = v.whereType<num>().map((n) => n.round()).toList();
    return out.length == v.length ? out : null;
  }

  static Map<String, Object?>? _map(Object? v) =>
      v is Map ? v.cast<String, Object?>() : null;
}
