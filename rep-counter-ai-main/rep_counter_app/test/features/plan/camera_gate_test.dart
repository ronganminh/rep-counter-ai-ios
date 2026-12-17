import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/camera_page.dart';
import 'package:rep_counter_app/core/config/feature_flags.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/core/i18n/locale_controller.dart';
import 'package:rep_counter_app/exercise.dart';
import 'package:rep_counter_app/features/plan/application/tracking_gate.dart';
import 'package:rep_counter_app/features/plan/domain/local_date.dart';
import 'package:rep_counter_app/features/plan/domain/plan_templates.dart';
import 'package:rep_counter_app/features/plan/domain/workout_plan.dart';
import 'package:rep_counter_app/features/plan/presentation/plan_copy.dart';
import 'package:rep_counter_app/features/plan/presentation/session_detail_page.dart';
import 'package:rep_counter_app/features/plan/presentation/targets_editor_page.dart';
import 'package:rep_counter_app/features/workout/data/workout_draft_store.dart';
import 'package:rep_counter_app/features/workout/domain/workout_mode.dart';
import 'package:rep_counter_app/features/workout/presentation/goal_setup_page.dart';
import 'package:rep_counter_app/features/workout/presentation/guided_timer_page.dart';
import 'package:rep_counter_app/features/workout/presentation/manual_log_page.dart';
import 'package:rep_counter_app/features/workout/presentation/recovery_page.dart';
import 'package:rep_counter_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/l10n.dart';

/// LIB-01 (BR-01): the camera opens only for exercises with a released
/// counting engine (push-up, dumbbell curl). Every other exercise is logged
/// by hand, also when started from a plan, and the plan data is untouched.
/// Default store build: ENABLE_PULL_UP and ENABLE_ALL_EXERCISES are off.

final _plan = PlanTemplates.beginnerPlan(
    id: 'plan',
    startDate: LocalDate(2026, 11, 2),
    timezone: 'UTC',
    now: DateTime(2026, 11, 2, 9));

ExerciseTarget _reps(String id) =>
    ExerciseTarget(exerciseId: id, sets: 2, reps: 8);
ExerciseTarget _timed(String id,
        {TrackingMode tracking = TrackingMode.camera}) =>
    ExerciseTarget(exerciseId: id, sets: 1, seconds: 45, tracking: tracking);

Future<void> _pump(WidgetTester tester, Widget home,
    {AppLanguage language = AppLanguage.en}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final locale = LocaleController(language);
  addTearDown(locale.dispose);
  await tester.pumpWidget(LocaleScope(
    controller: locale,
    child: MaterialApp(
      theme: RepCoachTheme.dark(),
      locale: language.locale,
      supportedLocales: testSupportedLocales,
      localizationsDelegates: testLocalizationsDelegates,
      home: home,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('flags (default store build)', () {
    test('camera counts push-up and dumbbell curl only', () {
      expect(FeatureFlags.enablePullUp, isFalse);
      expect(FeatureFlags.enableAllExercises, isFalse);
      expect(FeatureFlags.cameraExerciseIds, {'push_up', 'curl'});
      expect(FeatureFlags.visibleExerciseIds, {'push_up', 'curl'});
      for (final id in ['push_up', 'curl']) {
        expect(FeatureFlags.usesCamera(id), isTrue, reason: id);
      }
      for (final id in ['pull_up', 'overhead_extension', 'squat', 'unknown']) {
        expect(FeatureFlags.usesCamera(id), isFalse, reason: id);
      }
    });

    test('effective tracking: manual for unreleased, saved value otherwise',
        () {
      expect(effectiveTracking(_reps('push_up')), TrackingMode.camera);
      expect(effectiveTracking(_reps('curl')), TrackingMode.camera);
      expect(effectiveTracking(_reps('pull_up')), TrackingMode.manual);
      expect(
          effectiveTracking(_reps('overhead_extension')), TrackingMode.manual);
      expect(
          effectiveTracking(_timed('push_up', tracking: TrackingMode.manual)),
          TrackingMode.manual);
      // The saved plan data is not rewritten.
      expect(_reps('pull_up').tracking, TrackingMode.camera);
    });
  });

  group('plan targets', () {
    test('push-up and curl open the camera', () {
      final p = planTargetPage(_plan, _reps('push_up')) as CameraPage;
      expect(p.profile.id, 'push_up');
      expect(p.routine!.targetReps, 8);
      expect((planTargetPage(_plan, _reps('curl')) as CameraPage).profile.id,
          'curl');
      // AC2: the timed push-up challenge still uses the camera.
      final timed = planTargetPage(_plan, _timed('push_up')) as CameraPage;
      expect(timed.timedChallenge!.durationSeconds, 45);
    });

    test('pull-up and overhead extension open the manual log', () {
      for (final id in ['pull_up', 'overhead_extension']) {
        final page = planTargetPage(_plan, _reps(id));
        expect(page, isA<ManualLogPage>(), reason: id);
        expect((page as ManualLogPage).profile.id, id);
      }
    });

    test('a timed target tracked by hand runs the guided timer', () {
      expect(planTargetPage(_plan, _timed('pull_up')), isA<GuidedTimerPage>());
      expect(
          planTargetPage(
              _plan, _timed('push_up', tracking: TrackingMode.manual)),
          isA<GuidedTimerPage>());
    });

    test('templates no longer schedule pull-ups', () {
      for (final level in PlanDifficulty.values) {
        for (final t in PlanTemplates.fullBody(level)) {
          expect(t.targets.map((x) => x.exerciseId), isNot(contains('pull_up')),
              reason: '${t.id} $level');
        }
      }
    });

    testWidgets('start from a plan pushes the manual log for pull-up',
        (tester) async {
      await _pump(
          tester,
          Builder(
              builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () =>
                          startPlanTarget(context, _plan, _reps('pull_up')),
                      child: const Text('start'),
                    ),
                  )));
      await tester.tap(find.text('start'));
      await tester.pumpAndSettle();
      expect(find.byType(ManualLogPage), findsOneWidget);
      expect(find.byType(CameraPage), findsNothing);
    });

    testWidgets('target text marks manual log in EN and VI', (tester) async {
      String? en, vi;
      for (final lang in AppLanguage.values) {
        await _pump(tester, Builder(builder: (context) {
          final text = context.targetText(_reps('pull_up'));
          if (lang == AppLanguage.en) en = text;
          if (lang == AppLanguage.vi) vi = text;
          return Text(context.targetText(_reps('push_up')),
              key: const Key('push'));
        }), language: lang);
        expect(tester.widget<Text>(find.byKey(const Key('push'))).data,
            isNot(contains(lang == AppLanguage.en ? 'manual' : 'thủ công')));
      }
      expect(en, endsWith('· manual log'));
      expect(vi, endsWith('· ghi thủ công'));
    });
  });

  group('other entry points', () {
    test('free workout: camera for released, manual log otherwise', () {
      const cfg = WorkoutStartConfig.free();
      expect(freeWorkoutPage(pushUp, cfg), isA<CameraPage>());
      final curl = allExercises.firstWhere((e) => e.id == 'curl');
      expect(freeWorkoutPage(curl, cfg), isA<CameraPage>());
      final pull = allExercises.firstWhere((e) => e.id == 'pull_up');
      expect(freeWorkoutPage(pull, cfg), isA<ManualLogPage>());
    });

    testWidgets('recovery offers no camera resume for an unreleased exercise',
        (tester) async {
      final draft = WorkoutDraft(
        startedAt: DateTime.now().subtract(const Duration(minutes: 30)),
        updatedAt: DateTime.now().subtract(const Duration(minutes: 25)),
        exerciseId: 'pull_up',
        exerciseName: 'Pull-up',
        reps: 6,
        sets: 1,
        durationSeconds: 90,
        mode: WorkoutMode.free,
      );
      await _pump(tester, RecoveryPage(draft: draft));
      expect(find.byKey(const Key('recovery-resume')), findsNothing);
    });

    testWidgets('targets editor shows manual-only for unreleased exercises',
        (tester) async {
      await _pump(
          tester,
          TargetsEditorPage(
              title: 'Edit',
              targets: [_reps('overhead_extension'), _reps('push_up')]));
      expect(find.byKey(const Key('target-0-manual-only')), findsOneWidget);
      expect(find.text("Manual log · the camera can't count this exercise yet"),
          findsOneWidget);
      expect(find.byKey(const Key('target-1-manual-only')), findsNothing);
    });
  });
}
