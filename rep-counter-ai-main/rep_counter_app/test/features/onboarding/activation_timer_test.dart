import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/exercise.dart';
import 'package:rep_counter_app/features/onboarding/application/activation_timer.dart';
import 'package:rep_counter_app/features/workout/application/workout_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../workout/workout_controller_test.dart'
    show FakeClock, observation, frame;

/// Monotonic stand-in the test can move forward.
class FakeWatch implements Stopwatch {
  int ms = 0;
  bool running = false;
  @override
  void start() => running = true;
  @override
  bool get isRunning => running;
  @override
  int get elapsedMilliseconds => ms;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fails the test if anything opens an HTTP connection.
class _NoNetwork extends HttpOverrides {
  int attempts = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts++;
    throw StateError('ActivationTimer must not use the network');
  }
}

/// ON-01 A (BR-04): seven on-device marks, first install only, no network.
void main() {
  late FakeWatch watch;
  late ActivationTimer timer;

  setUp(() {
    watch = FakeWatch();
    timer = ActivationTimer(stopwatch: watch);
  });

  Future<Map<String, dynamic>> saved() async {
    await timer.flush();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(ActivationTimer.prefsKey);
    return raw == null ? {} : jsonDecode(raw) as Map<String, dynamic>;
  }

  test('records the seven marks once, in order, from app_open', () async {
    final net = _NoNetwork();
    await HttpOverrides.runZoned(() async {
      SharedPreferences.setMockInitialValues({});
      timer.appOpened();
      await timer.load();
      expect(timer.active, isTrue);

      final clock = FakeClock();
      final workout = WorkoutController(
          requireCountdown: false, profile: pushUp, clock: clock);
      final recorder = ActivationRecorder(workout, timer: timer);

      var t = 0;
      for (final m in [
        ActivationMark.onboardingDone,
        ActivationMark.cameraExplainerShown,
        ActivationMark.cameraPermissionResult,
        ActivationMark.cameraPreview,
      ]) {
        watch.ms = t += 4000;
        timer.mark(m);
      }
      // A second onboarding_done (e.g. language change) changes nothing.
      watch.ms = 99000;
      timer.mark(ActivationMark.onboardingDone);

      watch.ms = t += 4000;
      workout.cameraStarted();
      frame(workout); // placement ready
      watch.ms = t += 4000;
      clock.elapsed = const Duration(seconds: 2);
      workout.acceptRep(observation(2), clock.elapsed);
      watch.ms = t += 4000;
      clock.elapsed = const Duration(seconds: 4);
      workout.acceptRep(observation(4), clock.elapsed);

      final record = await saved();
      expect(record.keys.toList(),
          ActivationMark.values.map((m) => m.key).toList());
      expect(record, {
        'app_open': 0,
        'onboarding_done': 4000,
        'camera_explainer_shown': 8000,
        'camera_permission_result': 12000,
        'camera_preview': 16000,
        'placement_ready': 20000,
        'first_rep': 24000,
      });
      final values = record.values.cast<int>().toList();
      expect([...values]..sort(), values, reason: 'monotonic order');
      recorder.dispose();
      workout.dispose();
    }, createHttpClient: net.createHttpClient);
    expect(net.attempts, 0);
  });

  test('a second launch records nothing and keeps the first record', () async {
    SharedPreferences.setMockInitialValues({
      ActivationTimer.prefsKey: jsonEncode({'app_open': 0, 'first_rep': 48000}),
      'onboarding_v1': true,
    });
    timer.appOpened();
    await timer.load();
    expect(timer.active, isFalse);
    watch.ms = 1000;
    timer.mark(ActivationMark.onboardingDone);
    timer.mark(ActivationMark.firstRep);
    expect(timer.marks, isEmpty);
    expect(await saved(), {'app_open': 0, 'first_rep': 48000});
  });

  test('an existing user upgrading (onboarding done, no record) is not timed',
      () async {
    SharedPreferences.setMockInitialValues({'onboarding_v1': true});
    timer.appOpened();
    await timer.load();
    timer.mark(ActivationMark.firstRep);
    expect(timer.active, isFalse);
    expect(await saved(), isEmpty);
  });

  test('marks made before prefs load are kept on a first install', () async {
    SharedPreferences.setMockInitialValues({});
    timer.appOpened();
    watch.ms = 300;
    timer.mark(ActivationMark.onboardingDone);
    await timer.load();
    expect(await saved(), {'app_open': 0, 'onboarding_done': 300});
  });

  test('without app_open (CI replay, tests) nothing is recorded', () async {
    SharedPreferences.setMockInitialValues({});
    await timer.load();
    timer.mark(ActivationMark.firstRep);
    expect(timer.active, isFalse);
    expect(await saved(), isEmpty);
  });

  test('read() and format() give the diag line in mark order', () async {
    SharedPreferences.setMockInitialValues({
      ActivationTimer.prefsKey: jsonEncode(
          {'first_rep': 48100, 'app_open': 0, 'onboarding_done': 12300}),
    });
    final record = await ActivationTimer.read();
    expect(record.map((e) => e.$1).toList(), [
      ActivationMark.appOpen,
      ActivationMark.onboardingDone,
      ActivationMark.firstRep,
    ]);
    expect(ActivationTimer.format(record),
        'onboarding done 12.3s · first rep 48.1s');
  });

  test('the timer source has no network or analytics code', () {
    final src =
        File('lib/features/onboarding/application/activation_timer.dart')
            .readAsStringSync();
    for (final banned in [
      'package:http',
      'dart:io',
      'supabase',
      'HttpClient',
      'analytics',
      'firebase',
    ]) {
      expect(src.contains(banned), isFalse, reason: banned);
    }
  });

  test('the display switch defaults to off for store builds', () {
    final flags =
        File('lib/features/onboarding/application/activation_timer.dart')
            .readAsStringSync();
    expect(flags,
        contains("'SHOW_ACTIVATION_TIMER',\n          defaultValue: false"));
  });

  test('clear removes the saved record', () async {
    SharedPreferences.setMockInitialValues(
        {ActivationTimer.prefsKey: '{"app_open":0,"first_rep":4000}'});
    final prefs = await SharedPreferences.getInstance();
    expect(await ActivationTimer.read(prefs: prefs), isNotEmpty);
    await ActivationTimer.clear(prefs: prefs);
    expect(await ActivationTimer.read(prefs: prefs), isEmpty);
  });
}
