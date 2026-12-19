import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/application/auth_controller.dart';
import '../credits/ai_coach_v2.dart';
import '../credits/ai_credits.dart';
import '../credits/credits_controller.dart';
import '../plan/application/plan_repository.dart';
import '../plan/domain/local_date.dart';
import '../plan/domain/plan_schedule.dart';
import '../plan/domain/workout_plan.dart';
import '../workout/data/workout_record.dart';
import 'coach_apply.dart';
import 'coach_v2.dart';

/// AC-04 "Coach · next week" in My plan (`/home/plan`, D-36), 1 credit
/// (DN-3 = B).
///
/// BR-05 PR C (L-D67) replaces 10 §stub 5: the server's `week_plan` answers
/// per day of next week (the dates and targets the app sends): suggested
/// targets and a move to a free day of the same week. The card shows next
/// week's planned sessions with what the coach changed; Accept writes only
/// that scheduled session (D-35) — its targets through
/// [PlanRepository.editTargets] and its day through the existing
/// [PlanRepository.reschedule] — and Undo puts both back.
@immutable
class CoachWeek {
  const CoachWeek({
    required this.weekStart,
    required this.madeOn,
    required this.proposed,
    this.notes = const {},
    this.summary = '',
    this.previous = const {},
    this.moves = const {},
    this.movedFrom = const {},
    this.dismissed = false,
  });

  /// Monday of the suggested week.
  final LocalDate weekStart, madeOn;

  /// Session id → the coach's targets for it (changed sessions only).
  final Map<String, List<ExerciseTarget>> proposed;

  /// Session id → the coach's note for the change.
  final Map<String, String> notes;
  final String summary;

  /// Session id → targets before "Apply" (for Undo).
  final Map<String, List<ExerciseTarget>> previous;

  /// Session id → the free day of the week the coach moves it to.
  final Map<String, LocalDate> moves;

  /// Session id → its day before an applied move (for Undo).
  final Map<String, LocalDate> movedFrom;

  /// Sessions with a change (targets, a move or both), in no order.
  Set<String> get changedIds => {...proposed.keys, ...moves.keys};

  /// "Keep my plan" for this week.
  final bool dismissed;

  CoachWeek copyWith(
          {Map<String, List<ExerciseTarget>>? previous,
          Map<String, LocalDate>? movedFrom,
          bool? dismissed}) =>
      CoachWeek(
          weekStart: weekStart,
          madeOn: madeOn,
          proposed: proposed,
          notes: notes,
          summary: summary,
          previous: previous ?? this.previous,
          moves: moves,
          movedFrom: movedFrom ?? this.movedFrom,
          dismissed: dismissed ?? this.dismissed);

  static Map<String, String> _dates(Map<String, LocalDate> m) =>
      {for (final e in m.entries) e.key: e.value.toIso()};

  static Map<String, LocalDate> _readDates(Object? v) => {
        for (final e in ((v as Map?) ?? const {}).entries)
          '${e.key}': LocalDate.parse('${e.value}')
      };

  static Map<String, dynamic> _targets(Map<String, List<ExerciseTarget>> m) => {
        for (final e in m.entries) e.key: [for (final t in e.value) t.toJson()]
      };

  static Map<String, List<ExerciseTarget>> _read(Object? v) => {
        for (final e in ((v as Map?) ?? const {}).entries)
          '${e.key}': [
            for (final t in e.value as List)
              ExerciseTarget.fromJson(Map<String, dynamic>.from(t as Map))
          ]
      };

  Map<String, dynamic> toJson() => {
        'week_start': weekStart.toIso(),
        'made_on': madeOn.toIso(),
        'proposed': _targets(proposed),
        'notes': notes,
        'summary': summary,
        'previous': _targets(previous),
        'moves': _dates(moves),
        'moved_from': _dates(movedFrom),
        'dismissed': dismissed,
      };

  static CoachWeek? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return CoachWeek(
        weekStart: LocalDate.parse(j['week_start'] as String),
        madeOn: LocalDate.parse(j['made_on'] as String),
        proposed: _read(j['proposed']),
        notes: {
          for (final e in ((j['notes'] as Map?) ?? const {}).entries)
            '${e.key}': '${e.value}'
        },
        summary: (j['summary'] as String?) ?? '',
        previous: _read(j['previous']),
        moves: _readDates(j['moves']),
        movedFrom: _readDates(j['moved_from']),
        dismissed: j['dismissed'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

class CoachWeekStore {
  static const prefix = 'coach_week_v1:';

  Future<CoachWeek?> load(String userId) async {
    final raw =
        (await SharedPreferences.getInstance()).getString('$prefix$userId');
    if (raw == null) return null;
    try {
      return CoachWeek.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String userId, CoachWeek w) async =>
      (await SharedPreferences.getInstance())
          .setString('$prefix$userId', jsonEncode(w.toJson()));
}

enum CoachWeekPhase { hidden, noData, idle, generating, ready, dismissed }

enum CoachWeekIssue { noCredits, offline, failed, limit, nothing }

class CoachWeekController extends ChangeNotifier {
  CoachWeekController({
    required this.credits,
    required this.plans,
    required this.loadWorkouts,
    CoachWeekStore? store,
    CoachConsentStore consent = const CoachConsentStore(),
    this.newId,
  })  : _store = store ?? CoachWeekStore(),
        _consent = consent;

  final CreditsController credits;
  final PlanRepository plans;
  final Future<List<WorkoutRecord>> Function() loadWorkouts;
  final CoachWeekStore _store;
  final CoachConsentStore _consent;
  final String Function()? newId;

  CoachWeekPhase phase = CoachWeekPhase.hidden;
  CoachWeekIssue? issue;
  PlanView? view;
  CoachWeek? week;

  /// Days of history (first saved workout to today), for D-32.
  int historyDays = 0;
  String? _pendingId;
  bool _disposed = false;

  String? get _userId => switch (credits.auth.state) {
        AuthSignedIn(:final user) => user.id,
        _ => null,
      };

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  LocalDate get weekStart => view!.today.startOfWeek.addDays(7);

  /// The plan's week number of [weekStart] (1-based).
  int get weekNumber {
    final v = view!;
    final d = v.plan.startDate.startOfWeek.daysUntil(weekStart);
    return d < 0 ? 1 : d ~/ 7 + 1;
  }

  List<PlanDay> get days => view!.calendar(weekStart, days: 7);

  Future<void> load() async {
    final user = _userId;
    if (user == null || !await _consent.given()) {
      phase = CoachWeekPhase.hidden;
      return _notify();
    }
    try {
      view = await plans.load();
    } catch (_) {
      view = null;
    }
    final v = view;
    if (v == null || v.plan.status != PlanStatus.active) {
      phase = CoachWeekPhase.hidden;
      return _notify();
    }
    List<WorkoutRecord> records;
    try {
      records = await loadWorkouts();
    } catch (_) {
      records = const [];
    }
    if (records.isEmpty) {
      historyDays = 0;
    } else {
      final first = records
          .map((r) => r.startedAt)
          .reduce((a, b) => a.isBefore(b) ? a : b);
      historyDays = LocalDate.of(first).daysUntil(v.today) + 1;
    }
    if (historyDays < CoachMinimum.weekHistoryDays) {
      phase = CoachWeekPhase.noData;
      return _notify();
    }
    final cached = await _store.load(user);
    week = cached != null && cached.weekStart == weekStart ? cached : null;
    phase = week == null
        ? CoachWeekPhase.idle
        : week!.dismissed
            ? CoachWeekPhase.dismissed
            : CoachWeekPhase.ready;
    _notify();
  }

  Future<void> _save(CoachWeek w) async {
    week = w;
    final user = _userId;
    if (user != null) await _store.save(user, w);
  }

  /// Asks the coach (`week_plan`, 1 credit). Nothing is sent at 0 credits.
  Future<void> generate({required String locale}) async {
    final v = view;
    if (v == null || phase == CoachWeekPhase.generating) return;
    final b = credits.balance;
    if (b != null && b.balance < CreditedRequest.weekPlan.cost) {
      issue = CoachWeekIssue.noCredits;
      return _notify();
    }
    phase = CoachWeekPhase.generating;
    issue = null;
    _notify();
    final pending = _pendingId;
    final conversation = CoachConversation(credits,
        v2: true, newId: pending == null ? newId : () => pending);
    try {
      await conversation.analyze(
          CreditedRequest.weekPlan,
          'week_plan',
          {
            ...CoachPlan.context(v, upcoming: 14),
            // The week to plan: each date with its session's targets (none
            // on a day without a scheduled session).
            'week': [
              for (final d in days)
                {
                  'date': d.date.toIso(),
                  'targets': [
                    if (d.session case final s? when s.isUpcoming)
                      for (final t in s.exerciseTargets)
                        {
                          'exercise_id': t.exerciseId,
                          'sets': t.sets,
                          if (t.reps != null) 'reps': t.reps,
                          if (t.seconds != null) 'seconds': t.seconds,
                        }
                  ],
                }
            ],
          },
          locale: locale);
      final turn = conversation.turns.single;
      final answer = CoachAnswer.parse(turn.kind, turn.data);
      switch (turn.state) {
        case CoachTurnState.answered when answer is CoachWeekPlan:
          _pendingId = null;
          final w = _map(answer);
          if (w.changedIds.isEmpty) issue = CoachWeekIssue.nothing;
          await _save(w);
          phase = CoachWeekPhase.ready;
        case CoachTurnState.outOfCredits:
          _pendingId = null;
          issue = CoachWeekIssue.noCredits;
          phase = CoachWeekPhase.idle;
        case CoachTurnState.failed:
          _pendingId = turn.requestId;
          issue = switch (turn.failure) {
            CoachFailure.offline => CoachWeekIssue.offline,
            CoachFailure.limit => CoachWeekIssue.limit,
            _ => CoachWeekIssue.failed,
          };
          phase = CoachWeekPhase.idle;
        default:
          _pendingId = null;
          issue = CoachWeekIssue.failed;
          phase = CoachWeekPhase.idle;
      }
    } finally {
      conversation.dispose();
      _notify();
    }
  }

  /// The coach's days land on next week's planned sessions by date. Only
  /// targets of exercises the session has change (CoachApply.merge), and a
  /// move only goes to a day of this week with no session.
  CoachWeek _map(CoachWeekPlan a) {
    final week = days;
    final byDate = {
      for (final d in week)
        if (d.session case final s? when s.isUpcoming) d.date: s
    };
    final free = {
      for (final d in week)
        if (d.session == null) d.date
    };
    final proposed = <String, List<ExerciseTarget>>{};
    final moves = <String, LocalDate>{};
    for (final d in a.days) {
      final session = byDate.remove(d.date);
      if (session == null) continue;
      final merged = CoachApply.merge(session.exerciseTargets, d.suggested);
      if (CoachApply.changed(session.exerciseTargets, merged).isNotEmpty) {
        proposed[session.id] = merged;
      }
      final to = d.moveTo;
      if (to != null && free.remove(to)) moves[session.id] = to;
    }
    return CoachWeek(
        weekStart: weekStart,
        madeOn: view!.today,
        proposed: proposed,
        moves: moves,
        summary: a.summary);
  }

  PlannedSession? session(String id) =>
      view?.sessions.where((s) => s.id == id).firstOrNull;

  bool applied(String sessionId) =>
      week?.previous.containsKey(sessionId) ?? false;

  /// Changed days still to apply (scheduled, not applied yet), by date.
  List<String> get pending => [
        for (final id in week?.changedIds ?? const <String>{})
          if (!applied(id) && (session(id)?.isUpcoming ?? false)) id
      ]..sort((a, b) => session(a)!
          .scheduledLocalDate
          .compareTo(session(b)!.scheduledLocalDate));

  /// Accept for one day (D-35): the session's new targets and its move.
  /// A move the plan refuses (the day was taken since) is left out; the
  /// targets still apply.
  Future<bool> apply(String sessionId) async {
    final w = week;
    final s = session(sessionId);
    if (w == null || s == null || !s.isUpcoming) return false;
    final targets = w.proposed[sessionId];
    final to = w.moves[sessionId];
    if (targets == null && to == null) return false;
    var changed = false;
    if (targets != null &&
        await CoachApplier(plans).apply(sessionId, targets) != null) {
      changed = true;
    }
    LocalDate? from;
    if (to != null) {
      // The user accepted the move shown on the card: a recovery day is
      // confirmed by that tap.
      final r =
          await plans.reschedule(sessionId, to, confirmRecovery: true);
      if (r is ScheduleApplied) {
        from = s.scheduledLocalDate;
        changed = true;
      }
    }
    if (!changed) return false;
    await _save(w.copyWith(
        previous: {...w.previous, sessionId: s.exerciseTargets},
        movedFrom: {...w.movedFrom, if (from != null) sessionId: from}));
    view = await plans.load();
    _notify();
    return true;
  }

  /// Undo: the targets and the day the session had before Accept.
  Future<void> undo(String sessionId) async {
    final w = week;
    final before = w?.previous[sessionId];
    if (w == null || before == null) return;
    if (w.proposed.containsKey(sessionId)) {
      await plans.editTargets(sessionId, before);
    }
    final from = w.movedFrom[sessionId];
    if (from != null) {
      await plans.reschedule(sessionId, from, confirmRecovery: true);
    }
    await _save(w.copyWith(
        previous: {...w.previous}..remove(sessionId),
        movedFrom: {...w.movedFrom}..remove(sessionId)));
    view = await plans.load();
    _notify();
  }

  Future<int> applyAll() async {
    var n = 0;
    for (final id in pending) {
      if (await apply(id)) n++;
    }
    return n;
  }

  /// "Keep my plan": nothing changes; hidden for this week.
  Future<void> keep() async {
    final w = week;
    if (w == null) return;
    await _save(w.copyWith(dismissed: true));
    phase = CoachWeekPhase.dismissed;
    _notify();
  }
}
