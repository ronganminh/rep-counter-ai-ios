import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/core/i18n/locale_controller.dart';
import 'package:rep_counter_app/features/coach/coach_safety.dart';
import 'package:rep_counter_app/features/coach/presentation/coach_chat_page.dart';
import 'package:rep_counter_app/features/coach/presentation/coach_week_card.dart';
import 'package:rep_counter_app/features/credits/ai_coach_v2.dart';
import 'package:rep_counter_app/features/credits/ai_credits.dart';
import 'package:rep_counter_app/features/credits/credits_controller.dart';
import 'package:rep_counter_app/features/plan/application/plan_repository.dart';
import 'package:rep_counter_app/features/plan/domain/local_date.dart';
import 'package:rep_counter_app/features/plan/domain/plan_templates.dart';
import 'package:rep_counter_app/features/plan/domain/workout_plan.dart';
import 'package:rep_counter_app/features/workout/data/workout_record.dart';
import 'package:rep_counter_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/l10n.dart';
import '../../support/sync_fixtures.dart';
import 'coach_pick_review_test.dart' show FakeCoachAi, rec;

/// AC-03 consent + chat and AC-04 next week in My plan (L-D45).
void main() {
  late DateTime now;
  late PlanRepository plans;
  late FakeCoachAi api;
  late CreditsController credits;
  late List<WorkoutRecord> workouts;
  var n = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({AiCoachV2.consentKey: true});
    now = DateTime.now();
    final monday = LocalDate.of(now).startOfWeek;
    workouts = [
      for (var i = 0; i < 6; i++)
        rec('w$i', now.subtract(Duration(days: 3 + i * 3)), 10 + i),
    ];
    plans = PlanRepository(
        loadWorkouts: () async => const [],
        now: () => now,
        newId: () => 'id${++n}');
    await plans.activate(PlanTemplates.beginnerPlan(
        id: 'plan', startDate: monday, timezone: 'UTC', now: now));
    final (auth, _) = await authFor('a@x.com');
    api = FakeCoachAi();
    credits = CreditsController(auth: auth, api: api);
    await pumpEventQueue();
  });

  Future<void> settle(WidgetTester tester) async {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester, Widget home,
      {AppLanguage lang = AppLanguage.en, double width = 393}) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LocaleScope(
        controller: LocaleController(lang),
        child: MaterialApp(
            theme: RepCoachTheme.dark(),
            locale: Locale(lang.code),
            supportedLocales: testSupportedLocales,
            localizationsDelegates: testLocalizationsDelegates,
            home: home)));
    await settle(tester);
  }

  test('pain intent is detected EN and VI, ordinary questions are not', () {
    for (final q in [
      'My shoulder hurts',
      'knee pain after squats',
      'I think I injured my wrist',
      'Tôi đau vai',
      'bị chấn thương cổ tay',
    ]) {
      expect(CoachSafety.isPain(q), isTrue, reason: q);
    }
    for (final q in [
      'What should I train today?',
      'How was my last workout?',
      'Tuần sau tăng thế nào?',
      'painting the wall',
    ]) {
      expect(CoachSafety.isPain(q), isFalse, reason: q);
    }
  });

  group('AC-03 chat', () {
    Widget page() => CoachChatPage(credits: credits);

    testWidgets('empty: chips ≥ 48 dp, credits chip, composer note',
        (tester) async {
      await pump(tester, page());
      expect(find.text('Ask your coach'), findsOneWidget);
      expect(find.text('10 of 10 left'), findsOneWidget);
      expect(find.text('Each message uses 1 AI credit'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        expect(tester.getSize(find.byKey(Key('coach-chip-$i'))).height,
            greaterThanOrEqualTo(48));
      }
    });

    testWidgets('chip sends a v2 coach_chat message (1 credit)',
        (tester) async {
      api.data = (_) => {'reply': 'Full body A today.', 'memory': 'm'};
      await pump(tester, page());
      await tester.tap(find.byKey(const Key('coach-chip-0')));
      await settle(tester);
      expect(api.calls.single.kind, CreditedRequest.coachChat);
      expect(find.text('What should I train today?'), findsOneWidget);
      expect(find.byKey(const Key('coach-chat-reply')), findsOneWidget);
      expect(find.text('9 of 10 left'), findsOneWidget);
    });

    testWidgets('AC-03e pain: fixed safety reply, no request, no credit',
        (tester) async {
      await pump(tester, page());
      await tester.tap(find.byKey(const Key('coach-chip-1')));
      await settle(tester);
      expect(api.calls, isEmpty);
      expect(find.byKey(const Key('coach-chat-safety')), findsOneWidget);
      expect(find.textContaining("I can't assess pain"), findsOneWidget);
      expect(find.text('Safety replies don’t use AI credits'), findsOneWidget);
      expect(find.text('10 of 10 left'), findsOneWidget);
    });

    testWidgets('failure: retry reuses the request id', (tester) async {
      api.fail = const AiProviderFailed(10);
      await pump(tester, page());
      await tester.enterText(
          find.byKey(const Key('coach-chat-input')), 'How was my week?');
      await tester.tap(find.byKey(const Key('coach-chat-send')));
      await settle(tester);
      expect(find.byKey(const Key('coach-chat-failed')), findsOneWidget);
      api.fail = null;
      api.data = (_) => {'reply': 'Good week.', 'memory': ''};
      await tester.tap(find.byKey(const Key('coach-chat-retry')));
      await settle(tester);
      expect(api.calls, hasLength(2));
      expect(api.calls[1].requestId, api.calls[0].requestId);
      expect(find.text('Good week.'), findsOneWidget);
    });

    testWidgets('AC-03f no credits: paused with reset date, pain still free',
        (tester) async {
      api.credits = 0;
      await credits.refresh();
      await pump(tester, page());
      expect(find.byKey(const Key('coach-chat-out')), findsOneWidget);
      expect(find.textContaining('Resets '), findsOneWidget);
      expect(
          tester
              .widget<TextField>(find.byKey(const Key('coach-chat-input')))
              .enabled,
          isFalse);
      expect(
          tester
              .widget<OutlinedButton>(find.byKey(const Key('coach-chip-0')))
              .onPressed,
          isNull);
      await tester.tap(find.byKey(const Key('coach-chip-1')));
      await settle(tester);
      expect(find.byKey(const Key('coach-chat-safety')), findsOneWidget);
      expect(api.calls, isEmpty);
    });

    testWidgets('VI at 375 px: no overflow', (tester) async {
      await pump(tester, page(), lang: AppLanguage.vi, width: 375);
      expect(find.text('Hỏi Coach'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('AC-04 next week', () {
    Widget card() => Scaffold(
        body: SingleChildScrollView(
            child: CoachWeekCard(
                plans: plans,
                credits: credits,
                loadWorkouts: () async => workouts)));

    /// BR-05 PR C week_plan: the first session gets +1 set on its first
    /// rep target, the second moves to the next free day.
    Map<String, Object?> week(CreditedRequest kind, Map<String, Object?>? c) {
      expect(kind, CreditedRequest.weekPlan);
      final days = [for (final d in c!['week'] as List) d as Map];
      final sessions = [
        for (final d in days)
          if ((d['targets'] as List).isNotEmpty) d
      ];
      final first = sessions[0], second = sessions[1];
      final free = days.firstWhere((d) =>
          (d['targets'] as List).isEmpty &&
          (d['date'] as String).compareTo(second['date'] as String) > 0);
      final targets = [for (final t in first['targets'] as List) t as Map];
      final i = targets.indexWhere((t) => t['reps'] != null);
      return {
        'summary': 'One more set on Monday and a rest day before Thursday.',
        'days': [
          {
            'date': first['date'],
            'current': targets,
            'suggested': [
              {...targets[i], 'sets': (targets[i]['sets'] as int) + 1}
            ],
            'move_to': null,
            'rest': false,
          },
          {
            'date': second['date'],
            'current': second['targets'],
            'suggested': [],
            'move_to': free['date'],
            'rest': false,
          },
          for (final d in days)
            if ((d['targets'] as List).isEmpty)
              {
                'date': d['date'],
                'current': [],
                'suggested': [],
                'move_to': null,
                'rest': true
              },
        ],
      };
    }

    testWidgets('< 14 days of history: no request, progress', (tester) async {
      workouts = [rec('w', now.subtract(const Duration(days: 4)), 10)];
      await pump(tester, card());
      expect(find.byKey(const Key('coach-week-no-data')), findsOneWidget);
      expect(find.text('5 of 14 days tracked'), findsOneWidget);
      expect(api.calls, isEmpty);
    });

    testWidgets(
        'BR-05 C week_plan: 1 credit; apply targets / a move → undo; apply all; keep',
        (tester) async {
      api.reply = week;
      await pump(tester, card());
      expect(find.byKey(const Key('coach-week-offer')), findsOneWidget);
      expect(find.text('Suggest next week · 1 AI credit'), findsOneWidget);
      await tester.tap(find.byKey(const Key('coach-week-generate')));
      await settle(tester);
      final call = api.calls.single;
      expect(call.kind, CreditedRequest.weekPlan);
      expect(call.kind.wireName, 'week_plan');
      expect(api.credits, 9, reason: 'exactly 1');
      final sent = call.context!['week'] as List;
      final monday = LocalDate.of(now).startOfWeek.addDays(7);
      expect([for (final d in sent) (d as Map)['date']],
          [for (var i = 0; i < 7; i++) monday.addDays(i).toIso()]);
      expect(find.byKey(const Key('coach-week')), findsOneWidget);
      expect(find.textContaining('1 AI credit used'), findsOneWidget);
      final apply = find.byWidgetPredicate((w) =>
          w.key is ValueKey<String> &&
          (w.key as ValueKey<String>).value.startsWith('coach-week-apply-') &&
          !(w.key as ValueKey<String>)
              .value
              .startsWith('coach-week-apply-all'));
      expect(apply, findsNWidgets(2));
      expect(tester.getSize(apply.first).height, greaterThanOrEqualTo(48));
      String idOf(Finder f) => (tester.widget(f).key as ValueKey<String>)
          .value
          .substring('coach-week-apply-'.length);
      final targetsId = idOf(apply.at(0)), moveId = idOf(apply.at(1));
      Future<PlannedSession> load(String id) async =>
          (await tester.runAsync(plans.load))!
              .sessions
              .firstWhere((x) => x.id == id);

      // Targets: +1 set, then Undo.
      final before = (await load(targetsId)).exerciseTargets;
      await tester.tap(find.byKey(Key('coach-week-apply-$targetsId')));
      await settle(tester);
      var s = await load(targetsId);
      expect(s.exerciseTargets, isNot(before));
      expect(find.text('Applied'), findsOneWidget);
      await tester.tap(find.byKey(Key('coach-week-undo-$targetsId')));
      await settle(tester);
      expect((await load(targetsId)).exerciseTargets, before);

      // The move: shown, applied through reschedule, undone.
      expect(find.byKey(Key('coach-week-move-$moveId')), findsOneWidget);
      expect(find.textContaining('Move to'), findsOneWidget);
      final was = await load(moveId);
      await tester.tap(find.byKey(Key('coach-week-apply-$moveId')));
      await settle(tester);
      s = await load(moveId);
      expect(s.scheduledLocalDate, isNot(was.scheduledLocalDate));
      expect(s.scheduledLocalDate.isAfter(was.scheduledLocalDate), isTrue);
      expect(s.exerciseTargets, was.exerciseTargets, reason: 'move only');
      expect(s.rescheduledFrom, was.scheduledLocalDate);
      await tester.tap(find.byKey(Key('coach-week-undo-$moveId')));
      await settle(tester);
      expect((await load(moveId)).scheduledLocalDate, was.scheduledLocalDate);

      // Apply all asks first, then writes both.
      await tester.tap(find.byKey(const Key('coach-week-apply-all')));
      await settle(tester);
      expect(
          find.byKey(const Key('coach-week-apply-all-sheet')), findsOneWidget);
      expect(
          find.text(
              'Reminders move with their sessions. Logged workouts are never changed.'),
          findsOneWidget);
      await tester.tap(find.byKey(const Key('coach-week-apply-all-confirm')));
      await settle(tester);
      expect((await load(targetsId)).exerciseTargets, isNot(before));
      expect((await load(moveId)).scheduledLocalDate,
          isNot(was.scheduledLocalDate));
      await tester.ensureVisible(find.byKey(const Key('coach-week-keep')));
      await tester.tap(find.byKey(const Key('coach-week-keep')));
      await settle(tester);
      expect(find.byKey(const Key('coach-week')), findsNothing);
      expect(api.calls, hasLength(1));
    });

    testWidgets('week_plan in Vietnamese: the move line, no overflow at 375',
        (tester) async {
      api.reply = week;
      await pump(tester, card(), lang: AppLanguage.vi, width: 375);
      await tester.tap(find.byKey(const Key('coach-week-generate')));
      await settle(tester);
      expect(find.textContaining('Dời sang'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('week_plan: no change at all says so', (tester) async {
      api.reply = (_, __) => {'summary': 'Keep it as it is for 1 week.', 'days': []};
      await pump(tester, card());
      await tester.tap(find.byKey(const Key('coach-week-generate')));
      await settle(tester);
      expect(find.byKey(const Key('coach-week-nothing')), findsOneWidget);
    });

    testWidgets('failure: plan unchanged, no credit', (tester) async {
      api.fail = const AiProviderFailed(10);
      await pump(tester, card());
      await tester.tap(find.byKey(const Key('coach-week-generate')));
      await settle(tester);
      expect(find.byKey(const Key('coach-week-failed')), findsOneWidget);
      expect(find.byKey(const Key('coach-week-offer')), findsOneWidget);
    });

    testWidgets('hidden without consent', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester, card());
      expect(find.byKey(const Key('coach-week-offer')), findsNothing);
      expect(find.byKey(const Key('coach-week-no-data')), findsNothing);
    });
  });
}
