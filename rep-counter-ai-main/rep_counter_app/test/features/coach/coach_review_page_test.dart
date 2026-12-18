import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/backend/backend_rpc.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/core/i18n/locale_controller.dart';
import 'package:rep_counter_app/features/coach/presentation/coach_review_entry.dart';
import 'package:rep_counter_app/features/coach/presentation/coach_review_page.dart';
import 'package:rep_counter_app/features/credits/ai_coach_v2.dart';
import 'package:rep_counter_app/features/credits/ai_credits.dart';
import 'package:rep_counter_app/features/credits/credits_controller.dart';
import 'package:rep_counter_app/features/plan/application/plan_repository.dart';
import 'package:rep_counter_app/features/plan/domain/local_date.dart';
import 'package:rep_counter_app/features/plan/domain/plan_templates.dart';
import 'package:rep_counter_app/features/workout/data/workout_record.dart';
import 'package:rep_counter_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/l10n.dart';
import '../../support/sync_fixtures.dart';
import 'coach_pick_review_test.dart' show FakeCoachAi;

/// BR-05 PR A: Coach review shows three lines (06 §1), checks the answer
/// again on the phone, and falls back to the labelled on-phone summary
/// offline (AC7) or on errors.

/// [FakeCoachAi] that can be offline and keeps the request context.
class _Ai extends FakeCoachAi {
  bool offline = false;
  final contexts = <Map<String, Object?>?>[];

  @override
  Future<CreditBalance> balance() async {
    if (offline) throw const BackendException('network');
    return super.balance();
  }

  @override
  Future<CreditedAnswer> ask({
    required String requestId,
    required CreditedRequest kind,
    required String locale,
    List<CoachMessage> messages = const [],
    Map<String, Object?>? context,
    int version = 1,
    String? memory,
  }) {
    contexts.add(context);
    return super.ask(
        requestId: requestId,
        kind: kind,
        locale: locale,
        messages: messages,
        context: context,
        version: version,
        memory: memory);
  }
}

WorkoutRecord _record(String id, DateTime at, List<int> sets,
    {required int rest, required double pace, required int flagged}) {
  return WorkoutRecord(
    id: id,
    exerciseId: 'push_up',
    exerciseName: 'Push-up',
    startedAt: at,
    durationSeconds: 412,
    reps: sets.fold(0, (a, b) => a + b),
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
    repDetails: [
      for (final (i, n) in sets.indexed)
        for (var r = 0; r < n; r++)
          StoredRep(seconds: pace, setIndex: i + 1, flagged: false),
    ],
  );
}

/// 06 §4 T1, with its next session.
const _t1 = {
  'en': [
    '36 push-ups, 4 more than Monday, at 2.1 s per rep instead of 2.4, with 75 s rest instead of 90.',
    "Your last set held 11 reps where Monday's dropped to 9, so the end of the workout is getting stronger.",
    'Next time do 3 × 13 with 75 s rest, and end a set when a rep no longer reaches full depth.',
  ],
  'vi': [
    '36 rep hít đất, hơn thứ Hai 4 rep, nhịp 2,1 giây/rep thay vì 2,4, nghỉ 75 giây thay vì 90.',
    'Set cuối giữ được 11 rep trong khi thứ Hai tụt còn 9, phần cuối buổi của bạn đang khoẻ lên.',
    'Buổi sau làm 3 × 13, nghỉ 75 giây, và dừng set khi rep không còn xuống đủ sâu.',
  ],
};

Map<String, Object?> _v3(List<String> lines) => {
      'compare': lines[0],
      'good': lines[1],
      'next': lines[2],
      'next_action': 'add_rep',
      'summary': lines.join(' '),
      'fixes': [lines[2]],
      'next_session': [
        {
          'exercise_id': 'push_up',
          'sets': 3,
          'reps': 13,
          'rest_seconds': 75,
          'change': 'increase',
        }
      ],
    };

void main() {
  late PlanRepository plans;
  late _Ai api;
  late CreditsController credits;
  final monday = DateTime(2026, 11, 2, 8);
  final wednesday = DateTime(2026, 11, 4, 8);
  final now =
      _record('now', wednesday, [13, 12, 11], rest: 75, pace: 2.1, flagged: 1);
  final before =
      _record('before', monday, [12, 11, 9], rest: 90, pace: 2.4, flagged: 3);
  var n = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({AiCoachV2.consentKey: true});
    final clock = DateTime(2026, 11, 4, 9);
    plans = PlanRepository(
        loadWorkouts: () async => const [],
        now: () => clock,
        newId: () => 'id${++n}');
    await plans.activate(PlanTemplates.beginnerPlan(
        id: 'plan',
        startDate: LocalDate(2026, 11, 2),
        timezone: 'UTC',
        now: clock));
    final (auth, _) = await authFor('a@x.com');
    api = _Ai();
    credits = CreditsController(auth: auth, api: api);
    await pumpEventQueue();
  });

  Future<void> settle(WidgetTester tester) async {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester,
      {AppLanguage lang = AppLanguage.en, double scale = 1}) async {
    tester.view.physicalSize = const Size(393, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LocaleScope(
        controller: LocaleController(lang),
        child: MaterialApp(
            theme: RepCoachTheme.dark(),
            locale: Locale(lang.code),
            supportedLocales: testSupportedLocales,
            localizationsDelegates: testLocalizationsDelegates,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: CoachReviewPage(
              record: now,
              credits: credits,
              plans: plans,
              loadWorkouts: () async => [now, before],
            ))));
    await settle(tester);
  }

  String line(WidgetTester tester, int i) =>
      tester.widget<Text>(find.byKey(Key('coach-review-line-$i'))).data!;

  for (final lang in [AppLanguage.en, AppLanguage.vi]) {
    testWidgets('v3 answer (${lang.code}): three lines in order, no trend card',
        (tester) async {
      api.data = (_) => _v3(_t1[lang.code]!);
      await open(tester, lang: lang);
      expect(find.byKey(const Key('coach-review-lines')), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        expect(line(tester, i), _t1[lang.code]![i]);
      }
      // One line each, no bullet icons; sentence 1 replaces the trend card.
      expect(find.byKey(const Key('coach-review-trend')), findsNothing);
      expect(
          find.byKey(const Key('coach-review-fallback-label')), findsNothing);
      // The only icon in the card is the AI chip's.
      expect(
          find.descendant(
              of: find.byKey(const Key('coach-review-lines')),
              matching: find.byType(Icon)),
          findsOneWidget);
      // "Apply to plan" still uses next_session (D-35).
      expect(find.byKey(const Key('coach-review-apply')), findsOneWidget);
      expect(api.calls, hasLength(1));
    });
  }

  testWidgets('request carries set_reps, rest_avg_sec and previous',
      (tester) async {
    api.data = (_) => _v3(_t1['en']!);
    await open(tester);
    final c = api.contexts.single!;
    final w = c['workout'] as Map;
    expect(w['set_reps'], [13, 12, 11]);
    expect(w['rest_avg_sec'], 75);
    final p = c['previous'] as Map;
    expect(p['reps'], 32);
    expect(p['set_reps'], [12, 11, 9]);
    expect(p['rest_avg_sec'], 90);
    expect(p['day'], 'Monday');
    expect(p['days_ago'], 2);
    expect(c.containsKey('plan'), isTrue);
  });

  testWidgets('text scale 2.0: three lines, no overflow', (tester) async {
    api.data = (_) => _v3(_t1['vi']!);
    await open(tester, lang: AppLanguage.vi, scale: 2);
    expect(tester.takeException(), isNull);
    for (var i = 0; i < 3; i++) {
      await tester.ensureVisible(find.byKey(Key('coach-review-line-$i')));
      expect(line(tester, i), _t1['vi']![i]);
    }
  });

  testWidgets('an answer failing the phone check shows the summary',
      (tester) async {
    final bad = [..._t1['en']!];
    bad[0] = 'You did 40 reps, up from 30.';
    api.data = (_) => _v3(bad);
    await open(tester);
    expect(find.text('Summary from your numbers'), findsOneWidget);
    expect(find.text(bad[0]), findsNothing);
    expect(line(tester, 0),
        '36 reps, 4 more than Monday, at 2.1 s per rep instead of 2.4, with 75 s rest instead of 90.');
    expect(find.byKey(const Key('coach-review-trend')), findsOneWidget);
    expect(find.text('1 AI credit used'), findsOneWidget);
  });

  testWidgets('AC7 offline: no request, no credit, labelled summary',
      (tester) async {
    api.offline = true;
    await open(tester);
    expect(api.calls, isEmpty);
    expect(api.credits, 10);
    expect(find.byKey(const Key('coach-review-offline')), findsOneWidget);
    expect(find.text('Summary from your numbers'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      expect(find.byKey(Key('coach-review-line-$i')), findsOneWidget);
    }
    expect(find.byKey(const Key('coach-review-trend')), findsOneWidget);
    expect(find.text('Your workout is saved. No AI credit was used.'),
        findsOneWidget);
    expect(find.text('1 AI credit used'), findsNothing);
    // Back online: Retry asks the coach.
    api.offline = false;
    api.data = (_) => _v3(_t1['en']!);
    await tester.ensureVisible(find.byKey(const Key('coach-review-retry')));
    await tester.tap(find.byKey(const Key('coach-review-retry')));
    await settle(tester);
    expect(api.calls, hasLength(1));
    expect(find.byKey(const Key('coach-review-lines')), findsOneWidget);
  });

  testWidgets('VI offline label', (tester) async {
    api.offline = true;
    await open(tester, lang: AppLanguage.vi);
    expect(find.text('Tóm tắt từ số liệu của bạn'), findsOneWidget);
    expect(line(tester, 0),
        '36 rep, hơn thứ Hai 4 rep, nhịp 2,1 giây/rep thay vì 2,4, nghỉ 75 giây thay vì 90.');
  });

  testWidgets('invalid_answer from the server: summary, not charged',
      (tester) async {
    api.fail = const BackendException('invalid_answer',
        status: 422, body: {'error': 'invalid_answer', 'balance': 10});
    await open(tester);
    expect(api.calls, hasLength(1));
    expect(find.byKey(const Key('coach-review-failed')), findsOneWidget);
    expect(find.text('Summary from your numbers'), findsOneWidget);
    expect(find.byKey(const Key('coach-review-line-2')), findsOneWidget);
    expect(find.byKey(const Key('coach-review-apply')), findsNothing);
  });

  testWidgets('AC10 flag off: no Coach review entry', (tester) async {
    await tester.pumpWidget(MaterialApp(
        supportedLocales: testSupportedLocales,
        localizationsDelegates: testLocalizationsDelegates,
        home: Scaffold(body: CoachReviewEntry(record: now))));
    expect(find.byKey(const Key('coach-review-entry')), findsNothing);
    expect(AiCoachV2.enabled, isFalse);
  });
}
