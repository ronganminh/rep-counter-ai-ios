// E2E on an emulator / simulator (L-D74, docs/qa/E2E.md).
//
// The real app root, with only the native boundaries faked
// (support/app_harness.dart) and a replay camera (support/replay_camera.dart):
// recorded landmarks go through the app's own frame path, so the counts below
// come from the production counting code, untouched.
//
//   A  onboarding → first push-up → result with the clip's reps
//   B  Exercises → squat / crunch / jumping jack (beta) → reps > 0;
//      the same person holding still → 0; "Count wrong?" saved
//   C  History + plan + workout reminders on/off
//   D  email sign-in (fresh staging account) → Coach review → daily pick
//   E  beta video consent: decline → still trains; accept → a queued upload
//      on a fake server (no R2 traffic)
//   F  delete the account in the app
//
// D and F need a staging account (E2E_EMAIL / E2E_PASSWORD defines, created
// per run by tool/e2e_account.py) and are skipped without one.
//
// Run (device or simulator):
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/e2e/e2e_test.dart \
//     --dart-define-from-file=test/qa_journeys/staging_flags.json -d <id>

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rep_counter_app/app/app_tab_bar.dart';
import 'package:rep_counter_app/camera_page.dart';
import 'package:rep_counter_app/core/config/feature_flags.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/features/beta/beta_clip.dart';
import 'package:rep_counter_app/features/beta/beta_feedback.dart';
import 'package:rep_counter_app/features/beta/beta_upload.dart';
import 'package:rep_counter_app/features/plan/application/plan_repository.dart';
import 'package:rep_counter_app/features/plan/domain/local_date.dart';
import 'package:rep_counter_app/features/plan/domain/plan_templates.dart';
import 'package:rep_counter_app/features/plan/presentation/plan_overview_page.dart';
import 'package:rep_counter_app/features/plan/presentation/reminder_settings_page.dart';
import 'package:rep_counter_app/features/workout/presentation/history_page.dart';
import 'package:rep_counter_app/features/workout/presentation/result_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/app_harness.dart';
import 'support/e2e_clip.dart';
import 'support/fake_beta_upload.dart';
import 'support/pose_clips.g.dart';
import 'support/replay_camera.dart';
import 'support/synthetic_push_up.dart';

const _email = String.fromEnvironment('E2E_EMAIL');
const _password = String.fromEnvironment('E2E_PASSWORD');
const _shell = {'onboarding_v1': true, 'app_language': 'en'};

void main() {
  final binding = ensureQaBinding();
  late PluginFakes fakes;
  late ReplayRig rig;
  const s = S.en;

  useDeviceView = binding is IntegrationTestWidgetsFlutterBinding;

  setUp(() {
    fakes = PluginFakes(binding.defaultBinaryMessenger, withCamera: true)
      ..install();
    rig = ReplayRig(binding.defaultBinaryMessenger)..install();
  });
  tearDown(() => fakes.uninstall());

  /// Screenshot of the current screen (device runs; saved by the driver).
  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pump();
    // ignore: avoid_print
    print('E2E-STEP $name');
    final b = binding;
    if (b is! IntegrationTestWidgetsFlutterBinding) return;
    if (Platform.isAndroid) {
      // The plugin's Android capture stalls the run on the emulator; the
      // runner (tool/ci_e2e.sh) takes this one with `adb screencap` when it
      // sees the line above.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 700)));
      return;
    }
    await b
        .takeScreenshot(name)
        .timeout(const Duration(seconds: 20), onTimeout: () => <int>[]);
  }

  /// Taps the first of [keys] that is on screen.
  Future<void> tapAny(WidgetTester tester, List<String> keys) async {
    for (var round = 0; round < 4; round++) {
      for (final k in keys) {
        if (find.byKey(Key(k)).evaluate().isNotEmpty) {
          await tapKey(tester, k);
          return;
        }
      }
      await settle(tester);
    }
    fail('none of $keys on screen');
  }

  /// Camera gate → Continue (fake OS prompt allows) → camera preview.
  Future<void> openCamera(WidgetTester tester) async {
    final cont = find.widgetWithText(FilledButton, s.cameraContinue);
    if (await anyAppears(tester, [cont])) {
      await reveal(tester, cont.first);
      await settle(tester);
      // On the iPhone simulator the button sits under the home indicator
      // area and a synthetic tap can miss it: press it directly.
      tester.widget<FilledButton>(cont.first).onPressed!();
      await settle(tester);
    }
    for (var i = 0;
        i < 8 && find.byKey(const Key('start-countdown')).evaluate().isEmpty;
        i++) {
      await settle(tester);
    }
    expect(find.byKey(const Key('start-countdown')), findsOneWidget);
  }

  /// Get ready → the clip (looped) through the countdown → the clip, or with
  /// [still] the last countdown pose held 12 s. Returns the reps counted.
  Future<int> train(WidgetTester tester, E2eClip clip, String step,
      {bool still = false}) async {
    await shot(tester, '$step-1-camera');
    await tester.tap(find.byKey(const Key('start-countdown')));
    await tester.pump();
    final workout = CameraPage.debugActiveWorkout!;
    final last = await rig.lead(tester, clip, () => workout.acceptsReps);
    expect(workout.acceptsReps, isTrue,
        reason: '${clip.name}: countdown finished on the first pose');
    final played = still ? clip.hold(last) : clip;
    final before = rig.detections;
    await rig.play(tester, played);
    expect(rig.detections - before, greaterThan(played.tMs.length ~/ 3),
        reason: 'frames reached the pose detector through the app');
    await settle(tester);
    await shot(tester, '$step-2-counted');
    return workout.state.reps;
  }

  /// Leaves the camera through the exit dialog: Save → result page.
  Future<void> saveWorkout(WidgetTester tester, String step) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
    await tapText(tester, s.finishSave);
    for (var i = 0; i < 8 && find.byType(ResultPage).evaluate().isEmpty; i++) {
      await settle(tester);
    }
    expect(find.byType(ResultPage), findsOneWidget);
    await shot(tester, '$step-3-result');
  }

  /// Leaves the camera without saving (0 reps: no confirmation).
  Future<void> leaveWorkout(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
    if (find.text(s.finishDiscard).evaluate().isNotEmpty) {
      await tapText(tester, s.finishDiscard);
    }
    for (var i = 0;
        i < 4 && find.byType(CameraPage).evaluate().isNotEmpty;
        i++) {
      await settle(tester);
    }
  }

  Finder tab(String label) =>
      find.descendant(of: find.byType(AppTabBar), matching: find.text(label));

  /// Back to the tab shell from a pushed page.
  Future<void> toShell(WidgetTester tester) async {
    for (var i = 0; i < 5 && tab('Home').evaluate().isEmpty; i++) {
      await systemBack(tester);
    }
    expect(tab('Home'), findsOneWidget, reason: 'back on the tab shell');
    // A snack bar ("Thanks! Your count was saved.") can cover the next tap.
    for (final m in tester.stateList<ScaffoldMessengerState>(
        find.byType(ScaffoldMessenger))) {
      m.clearSnackBars();
    }
    await settle(tester);
  }

  /// Exercises tab → [id] → Start → (goal sheet) free workout → camera.
  Future<void> openExercise(WidgetTester tester, String id) async {
    await toShell(tester);
    await tester.tap(tab('Exercises'));
    await settle(tester);
    await tapKey(tester, 'exercise-$id');
    await tapKey(tester, 'exercise-start');
    // First workout: one Start; later: the goal sheet, free mode.
    if (!await anyAppears(tester, [find.byKey(const Key('first-workout-start'))]) &&
        find.byKey(const Key('mode-free')).evaluate().isNotEmpty) {
      await tapKey(tester, 'mode-free');
    }
    await tapKey(tester, 'start-free-workout');
    await openCamera(tester);
  }

  testWidgets('A: onboarding → first push-up → result with the reps',
      (tester) async {
    await pumpApp(tester);
    await shot(tester, 'A-0-onboarding');
    await tapText(tester, 'Skip');
    await tapKey(tester, 'onboarding-primary');
    expect(find.byType(CameraPage), findsOneWidget);
    await openCamera(tester);
    final clip = syntheticPushUp();
    final reps = await train(tester, clip, 'A');
    expect(reps, inInclusiveRange(clip.expectedReps - 1, clip.expectedReps),
        reason: 'push-up clip: ${clip.expectedReps} reps');
    await saveWorkout(tester, 'A');
    expect(find.text('$reps'), findsWidgets, reason: 'reps on the result');
    await closeApp(tester);
  });

  testWidgets(
      'B: beta exercises count on a real clip, 0 when holding still, '
      '"Count wrong?" saved', (tester) async {
    if (!FeatureFlags.enableBetaExercises) {
      markTestSkipped('ENABLE_BETA_EXERCISES is off in this build');
      return;
    }
    await pumpApp(tester, prefs: _shell);
    for (final MapEntry(key: id, value: raw) in e2eBetaClips.entries) {
      final clip = raw.portrait();
      // Holding still first: 0 reps, leave without saving.
      await openExercise(tester, id);
      final still = await train(tester, clip, 'B-$id-still', still: true);
      expect(still, 0, reason: '$id: a person holding still counts 0');
      await leaveWorkout(tester);

      await openExercise(tester, id);
      final reps = await train(tester, clip, 'B-$id');
      expect(reps, greaterThan(0), reason: '$id: ${clip.name}');
      expect(
          reps, inInclusiveRange(clip.expectedReps - 1, clip.expectedReps + 1),
          reason: '$id: ${clip.expectedReps} reps on ${clip.name}');
      await saveWorkout(tester, 'B-$id');

      // Count wrong? → the tester's number → saved on this device.
      await tapKey(tester, 'beta-count-wrong');
      await tester.enterText(
          find.byKey(const Key('beta-your-count')), '${clip.expectedReps}');
      await tester.pump();
      await shot(tester, 'B-$id-4-count-wrong');
      await tapKey(tester, 'beta-send');
      final saved = await tester.runAsync(() => BetaFeedbackStore().all());
      expect(saved!.where((e) => e.exerciseId == id), isNotEmpty,
          reason: '$id: report kept locally');
      await tapKey(tester, 'result-done');
    }
    await closeApp(tester);
  });

  testWidgets('C: history, plan and workout reminders on / off',
      (tester) async {
    fakes.notificationsGranted = true;
    SharedPreferences.setMockInitialValues(Map.of(_shell));
    final now = DateTime.now();
    await tester.runAsync(() => PlanRepository(now: () => now).activate(
        PlanTemplates.beginnerPlan(
            id: 'e2e-plan',
            startDate: LocalDate.of(now).startOfWeek,
            timezone: now.timeZoneName,
            now: now)));
    await pumpAppKeepingPrefs(tester);

    // History (workouts saved by A/B on a device run; the page either way).
    await tester.tap(tab('Progress'));
    await settle(tester);
    await shot(tester, 'C-1-progress');
    await tapKey(tester, 'open-history-list');
    expect(find.byType(HistoryPage), findsOneWidget);
    await shot(tester, 'C-2-history');
    await systemBack(tester);
    await tester.tap(tab('Home'));
    await settle(tester);

    // Plan overview.
    await tapKey(tester, 'plan-home-card');
    expect(find.byType(PlanOverviewPage), findsOneWidget);
    await shot(tester, 'C-3-plan');

    // Reminders: Continue → (fake) OS allows → switch on, then off.
    await tapKey(tester, 'plan-menu');
    await tapText(tester, 'Workout reminders');
    expect(find.byType(ReminderSettingsPage), findsOneWidget);
    if (find.byKey(const Key('reminder-enable')).evaluate().isNotEmpty) {
      await tapKey(tester, 'reminder-enable');
    }
    if (!Platform.isAndroid && !Platform.isIOS) {
      // The host has no notifications plugin: the OS answer is unknown.
      await closeApp(tester);
      return;
    }
    final toggle = find.byKey(const Key('reminder-toggle'));
    expect(await anyAppears(tester, [toggle]), isTrue,
        reason: 'reminder settings after the OS allowed notifications');
    bool on() => tester.widget<SwitchListTile>(toggle).value;
    final first = on();
    await tapKey(tester, 'reminder-toggle');
    expect(on(), !first);
    await shot(tester, 'C-4-reminders-${on() ? 'on' : 'off'}');
    await tapKey(tester, 'reminder-toggle');
    expect(on(), first);
    await shot(tester, 'C-5-reminders-${on() ? 'on' : 'off'}');
    await closeApp(tester);
  });

  testWidgets(
      'E: beta video consent: decline → still trains; accept → upload '
      'queued on a fake server', (tester) async {
    if (!BetaClip.enabled) {
      markTestSkipped('ENABLE_BETA_CLIP_UPLOAD is off in this build');
      return;
    }
    final server = FakeBetaUploadApi();
    BetaUploader.instance = BetaUploader(
        api: server,
        signedIn: () => true,
        conditions: HeldConditions(),
        transfer: IdleTransfer(),
        dir: () => Directory.systemTemp.createTemp('e2e-beta-'));
    addTearDown(() => BetaUploader.instance = null);
    await pumpApp(tester, prefs: _shell);

    // A first workout, so the result page offers the video program.
    await openExercise(tester, 'push_up');
    final clip = syntheticPushUp(reps: 2);
    expect(await train(tester, clip, 'E-1'), greaterThan(0));
    await saveWorkout(tester, 'E-1');
    await tapKey(tester, 'beta-clip-learn');
    await shot(tester, 'E-2-consent');
    await tapKey(tester, 'beta-clip-decline');
    expect(await const BetaClipConsent().read(), BetaClipConsentState.declined);
    await tapKey(tester, 'result-done');

    // Declined: training is unchanged.
    await openExercise(tester, 'push_up');
    expect(await train(tester, clip, 'E-3-declined'), greaterThan(0));
    await saveWorkout(tester, 'E-3-declined');
    await tapKey(tester, 'result-done');

    // Accept in Settings › beta videos.
    await tester.tap(tab('Profile'));
    await settle(tester);
    await tapKey(tester, 'profile-settings');
    await tapKey(tester, 'beta-clip-switch');
    if (find.byKey(const Key('beta-clip-accept')).evaluate().isNotEmpty) {
      await shot(tester, 'E-4-consent-again');
      await tapKey(tester, 'beta-clip-accept');
    }
    expect(await const BetaClipConsent().read(), BetaClipConsentState.accepted);

    // A recorded session handed to the uploader → one job, waiting for
    // Wi-Fi + charging, nothing sent to the fake server yet.
    final result = await tester.runAsync(
        () => queueFakeSession(BetaUploader.instance!, exerciseId: 'push_up'));
    expect(result, BetaQueueResult.queued);
    await tapKey(tester, 'beta-videos-open');
    expect(find.byKey(const Key('beta-video-$fakeSessionId')), findsOneWidget);
    await shot(tester, 'E-5-beta-videos');
    expect(server.calls.where((c) => c['action'] == 'complete'), isEmpty);
    await closeApp(tester);
  });

  testWidgets(
      'D + F: email sign-in → Coach review → daily pick → delete account',
      (tester) async {
    if (_email.isEmpty || _password.isEmpty || !FeatureFlags.enableAccounts) {
      markTestSkipped('no staging test account (E2E_EMAIL / E2E_PASSWORD)');
      return;
    }
    await pumpApp(tester, prefs: _shell);
    await tester.tap(tab('Profile'));
    await settle(tester);
    await tapKey(tester, 'profile-sign-in');
    await tapKey(tester, 'auth-sign-in');
    await tester.enterText(find.byKey(const Key('auth-email')), _email);
    await tester.enterText(find.byKey(const Key('auth-password')), _password);
    await shot(tester, 'D-1-sign-in');
    await tapKey(tester, 'auth-submit');
    for (var i = 0;
        i < 20 &&
            find.byKey(const Key('profile-account-card')).evaluate().isEmpty;
        i++) {
      await settle(tester);
      if (find.byKey(const Key('auth-submit')).evaluate().isEmpty &&
          find.byKey(const Key('profile-account-card')).evaluate().isEmpty) {
        await tester.tap(tab('Profile'));
      }
    }
    expect(find.byKey(const Key('profile-account-card')), findsOneWidget,
        reason: 'signed in on staging');
    await shot(tester, 'D-2-signed-in');

    // A workout, then the Coach review: three lines, or the offline fallback.
    await openExercise(tester, 'push_up');
    expect(
        await train(tester, syntheticPushUp(reps: 3), 'D-3'), greaterThan(0));
    await saveWorkout(tester, 'D-3');
    await tapAny(tester, ['coach-review-open', 'ask-result-ai']);
    if (find.byKey(const Key('coach-consent-accept')).evaluate().isNotEmpty) {
      await tapKey(tester, 'coach-consent-accept');
    }
    if (find.byKey(const Key('coach-review-get')).evaluate().isNotEmpty) {
      await tapKey(tester, 'coach-review-get');
    }
    final lines = find.byKey(const Key('coach-review-line-2'));
    final fallback = find.byKey(const Key('coach-review-fallback-label'));
    for (var i = 0;
        i < 30 && lines.evaluate().isEmpty && fallback.evaluate().isEmpty;
        i++) {
      await settle(tester);
    }
    expect(
        lines.evaluate().isNotEmpty || fallback.evaluate().isNotEmpty, isTrue,
        reason: 'three review lines or the offline fallback');
    await shot(tester, 'D-4-coach-review');
    await toShell(tester);

    // Daily pick on Home.
    await tester.tap(tab('Home'));
    await settle(tester);
    expect(
        await anyAppears(tester, [
          find.byKey(const Key('coach-pick')),
          find.byKey(const Key('coach-pick-no-data')),
          find.byKey(const Key('coach-pick-skipped')),
        ]),
        isTrue,
        reason: 'daily pick card');
    await shot(tester, 'D-5-daily-pick');

    // F: delete the account in the app.
    await tester.tap(tab('Profile'));
    await settle(tester);
    await tapKey(tester, 'profile-delete-account');
    await tester.enterText(find.byType(TextField).last, 'delete');
    await tester.pump();
    await tapKey(tester, 'delete-confirm');
    for (var i = 0;
        i < 20 && find.byKey(const Key('delete-done')).evaluate().isEmpty;
        i++) {
      await settle(tester);
    }
    expect(find.byKey(const Key('delete-done')), findsOneWidget,
        reason: 'account deleted on staging');
    await shot(tester, 'F-1-deleted');
    await tapKey(tester, 'delete-done');
    await closeApp(tester);
  });
}
