// ON-01 B (BR-04): a fresh install reaches the push-up camera in three taps
// and records the seven activation marks (ON-01 A) up to the first rep.
//
// The camera opens but sends no frames (see `OneCameraPlatform`); the
// "rep" is fed through the workout controller's public API, so the
// activation listener sees it exactly as it sees a real one. The engine
// (`_onFrame`, `_consumePose`, `_handle`, `rep_counter.dart`) is not used.
//
// AC2 (nothing else before the first rep, whatever staging flags are on):
// run this file with the staging defines too, as CI does:
//   flutter test test/qa_journeys/first_rep_journey_test.dart \
//     --dart-define-from-file=dart_defines.staging.example.json

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/camera_page.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/features/onboarding/application/activation_timer.dart';
import 'package:rep_counter_app/features/workout/application/workout_controller.dart';
import 'package:rep_counter_app/placement.dart';
import 'package:rep_counter_app/features/workout/domain/rep_metric.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_harness.dart';

void main() {
  final binding = ensureQaBinding();
  late PluginFakes fakes;
  const s = S.en;

  setUp(() {
    fakes = PluginFakes(binding.defaultBinaryMessenger, withCamera: true)
      ..install();
  });
  tearDown(() {
    fakes.uninstall();
    ActivationTimer.resetForTest();
  });

  Future<void> close(WidgetTester tester) => closeApp(tester);

  /// One tap the user makes, counted for AC1.
  var taps = 0;
  Future<void> userTap(WidgetTester tester, Finder finder) async {
    await reveal(tester, finder);
    expect(finder, findsOneWidget);
    await tester.tap(finder);
    taps++;
    await settle(tester);
  }

  /// A frame where the user is in place, as the engine would report it.
  void readyFrame(WorkoutController workout) => workout.frameProcessed(
      at: workout.elapsed,
      poseFound: true,
      countable: true,
      status: PlacementStatus.ready,
      message: '',
      calibrationSamples: 12);

  testWidgets(
      'fresh install: Skip, Start my first push-up, Continue = camera; '
      'seven marks in order up to first_rep, once', (tester) async {
    taps = 0;
    ActivationTimer.resetForTest();
    ActivationTimer.instance.appOpened();
    await pumpApp(tester);
    expect(ActivationTimer.instance.active, isTrue);

    // (1) Skip → last page; (2) the main button.
    await userTap(tester, find.text('Skip'));
    expect(find.text('Start my first push-up'), findsOneWidget);
    expect(find.text('Explore the app'), findsOneWidget);
    await userTap(tester, find.byKey(const Key('onboarding-primary')));

    // Straight to the push-up camera's explanation: no Train sheet, no goal,
    // no sign-in, no AI consent, no reminders (AC2).
    expect(find.byType(CameraPage), findsOneWidget);
    expect(find.byKey(const Key('first-workout-start')), findsNothing);
    expect(find.byKey(const Key('mode-free')), findsNothing);
    expect(find.widgetWithText(FilledButton, s.cameraContinue), findsOneWidget,
        reason: '5.1.1(iv) explanation unchanged');
    expect(fakes.cameraPrompts, 0, reason: 'no prompt before Continue');

    // (3) Continue → the (fake) OS prompt answers Allow → camera.
    await userTap(tester, find.widgetWithText(FilledButton, s.cameraContinue));
    expect(fakes.cameraPrompts, 1);
    for (var i = 0;
        i < 5 && find.byKey(const Key('qa-camera-preview')).evaluate().isEmpty;
        i++) {
      await settle(tester);
    }
    expect(find.byKey(const Key('qa-camera-preview')), findsOneWidget);
    expect(taps, lessThanOrEqualTo(3), reason: 'AC1: ≤ 3 taps to the camera');
    expect(fakes.notificationCalls.where((c) => c.contains('request')), isEmpty,
        reason: 'no notification prompt before the first rep');

    // Placement card for push-up on the camera, before "ready" (AC4).
    expect(find.byKey(const Key('placement-help-push_up')), findsOneWidget);

    // Get ready & start, then a stable pose through the 1.5 s + 3 s
    // countdown (real time), then one rep.
    await tester.tap(find.byKey(const Key('start-countdown')));
    await tester.pump();
    final workout = CameraPage.debugActiveWorkout!;
    await tester.runAsync(() async {
      for (var i = 0; i < 60 && !workout.acceptsReps; i++) {
        readyFrame(workout);
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      expect(workout.acceptsReps, isTrue, reason: 'countdown finished');
      final at = workout.elapsed;
      workout.acceptRep(
          RepObservation(
            startedAt: at,
            bottomAt: at,
            completedAt: at,
            bottomAngle: 90,
            topAngle: 160,
            leftBottomAngle: 90,
            rightBottomAngle: 92,
            sampleCount: 20,
            averagePoseConfidence: .9,
          ),
          at);
      await ActivationTimer.instance.flush();
    });
    await settle(tester);
    expect(workout.state.reps, 1);

    final raw = (await SharedPreferences.getInstance())
        .getString(ActivationTimer.prefsKey);
    final record = jsonDecode(raw!) as Map<String, dynamic>;
    expect(
        record.keys.toList(), ActivationMark.values.map((m) => m.key).toList(),
        reason: 'AC5: seven marks, in order');
    final times = record.values.cast<int>().toList();
    expect([...times]..sort(), times, reason: 'monotonic');
    expect(record['first_rep'], greaterThan(0));

    // Second launch: nothing is recorded again.
    await close(tester);
    ActivationTimer.resetForTest();
    ActivationTimer.instance.appOpened();
    await pumpAppKeepingPrefs(tester);
    expect(ActivationTimer.instance.active, isFalse);
    expect(
        (await SharedPreferences.getInstance())
            .getString(ActivationTimer.prefsKey),
        raw);
    await close(tester);
  });

  testWidgets('"Explore the app" goes Home without opening the camera',
      (tester) async {
    await pumpApp(tester);
    await tapText(tester, 'Skip');
    await tapText(tester, 'Explore the app');
    expect(find.byType(CameraPage), findsNothing);
    expect(fakes.cameraPrompts, 0);
    expect((await SharedPreferences.getInstance()).getBool('onboarding_v1'),
        isTrue);
    await close(tester);
  });
}
