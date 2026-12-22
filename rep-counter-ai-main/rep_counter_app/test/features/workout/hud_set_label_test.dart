// QA P2 (#157): when a set closes by itself after the 6 s rest, the live HUD
// must already show the next set, so it matches the result page's set count.
// The HUD reads `completedSets` (the closed sets of SessionTracker) on every
// processed frame; this test pins that chain without touching the engine.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/i18n/locale_controller.dart';
import 'package:rep_counter_app/features/workout/application/workout_ui_state.dart';
import 'package:rep_counter_app/features/workout/presentation/widgets/workout_hud.dart';
import 'package:rep_counter_app/placement.dart';
import 'package:rep_counter_app/rep_counter.dart';
import 'package:rep_counter_app/theme/app_theme.dart';

WorkoutUiState _state(SessionTracker s) => WorkoutUiState(
      phase: WorkoutUiPhase.active,
      exerciseId: 'push_up',
      exerciseName: 'Push-up',
      reps: s.totalReps,
      repsInCurrentSet: s.repsInCurrentSet,
      completedSets: s.sets.length,
      sessionState: s.state,
      goal: null,
      elapsed: const Duration(seconds: 34),
      placementReady: true,
      placementStatus: PlacementStatus.ready,
      placementMessage: '',
      calibrated: false,
      calibrationSamples: 0,
      goalReachedOnce: false,
      saveError: null,
      sessionStarted: true,
    );

Future<void> _pumpHud(WidgetTester tester, WorkoutUiState state) async {
  final locale = LocaleController();
  addTearDown(locale.dispose);
  await tester.pumpWidget(LocaleScope(
    controller: locale,
    child: MaterialApp(
      theme: RepCoachTheme.dark(),
      home: Scaffold(
        body: SafeArea(
          child: WorkoutHud(
            state: state,
            exerciseName: 'Push-up',
            hint: '',
            voiceEnabled: false,
            onExit: () {},
            onPause: () {},
            onResume: () {},
            onFinish: () {},
            onCalibrate: () {},
            onHelp: () {},
            goalBanner: false,
            onDismissGoal: () {},
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Finder _set(int n) => find.textContaining('Set $n', findRichText: true);

void main() {
  testWidgets('a set closed after 6 s of rest moves the HUD to the next set',
      (tester) async {
    final session = SessionTracker();
    for (var i = 0; i < 3; i++) {
      session.onRep(Duration(seconds: 10 + 2 * i));
    }
    session.tick(const Duration(seconds: 15)); // 1 s after the last rep
    await _pumpHud(tester, _state(session));
    expect(_set(1), findsWidgets);
    expect(_set(2), findsNothing);

    // 6 s without a rep: SessionTracker closes the set on the next frame.
    session.tick(const Duration(seconds: 20));
    expect(session.sets, hasLength(1));
    await _pumpHud(tester, _state(session));
    expect(_set(2), findsWidgets, reason: 'HUD follows the closed set');

    // Two more reps, then Save: the result page counts 2 sets, as the HUD.
    session
      ..onRep(const Duration(seconds: 24))
      ..onRep(const Duration(seconds: 26));
    await _pumpHud(tester, _state(session));
    expect(_set(2), findsWidgets);
    session.finish();
    expect(session.sets, hasLength(2));
  });
}
