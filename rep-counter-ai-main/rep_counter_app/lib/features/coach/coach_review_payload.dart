import '../../l10n/app_localizations.dart';
import '../credits/credits_controller.dart';
import '../workout/data/workout_record.dart';

/// BR-05 PR A: what `workout_review` sends. Only additions to the existing
/// context ([CoachContext.lastWorkout]); numbers only, nothing else
/// (08 §3). The free feedback payload ([WorkoutRecord.toAiPayload]) is not
/// changed.
abstract final class CoachReviewPayload {
  /// [WorkoutRecord.toAiPayload] plus `set_reps` and `rest_avg_sec`, each
  /// only when measured (no key otherwise).
  static Map<String, Object?> workout(WorkoutRecord r) {
    final setReps = r.setReps;
    final rest = r.restAvgSeconds;
    return {
      ...r.toAiPayload(),
      if (setReps != null) 'set_reps': setReps,
      if (rest != null) 'rest_avg_sec': rest,
    };
  }

  /// The latest earlier workout of the same exercise (as the on-phone
  /// "Compared with last time" uses), or null for a first workout.
  static WorkoutRecord? previousOf(WorkoutRecord r, List<WorkoutRecord> all) {
    WorkoutRecord? best;
    for (final w in all) {
      if (w.id == r.id ||
          w.exerciseId != r.exerciseId ||
          !w.startedAt.isBefore(r.startedAt)) {
        continue;
      }
      if (best == null || w.startedAt.isAfter(best.startedAt)) best = w;
    }
    return best;
  }

  static const _weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  /// "Monday" / "thứ Hai".
  static String weekday(DateTime at, AppLocalizations l) =>
      l.coachReviewWeekday(_weekdays[at.weekday - 1]);

  /// Calendar days from [before] to [after] (local dates).
  static int daysBetween(DateTime before, DateTime after) =>
      DateTime.utc(after.year, after.month, after.day)
          .difference(DateTime.utc(before.year, before.month, before.day))
          .inDays;

  /// The `workout_review` context: [CoachContext.lastWorkout] with the
  /// workout's set and rest numbers, and `previous` (null for a first
  /// workout) with its weekday in the review language and `days_ago`.
  static Map<String, Object?> context(
      WorkoutRecord r, List<WorkoutRecord> all, AppLocalizations l) {
    final p = previousOf(r, all);
    return {
      ...CoachContext.lastWorkout(r),
      'workout': workout(r),
      'previous': p == null
          ? null
          : {
              ...workout(p),
              'day': weekday(p.startedAt, l),
              'days_ago': daysBetween(p.startedAt, r.startedAt),
            },
    };
  }
}
