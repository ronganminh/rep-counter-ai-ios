import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appFlavor;
import 'package:shared_preferences/shared_preferences.dart';

import '../../workout/application/workout_controller.dart';

/// The seven steps from opening a fresh install to the first counted rep
/// (BR-04 / ON-01 A). Kept in this order on screen and in tests.
enum ActivationMark {
  appOpen('app_open'),
  onboardingDone('onboarding_done'),
  cameraExplainerShown('camera_explainer_shown'),
  cameraPermissionResult('camera_permission_result'),
  cameraPreview('camera_preview'),
  placementReady('placement_ready'),
  firstRep('first_rep');

  const ActivationMark(this.key);
  final String key;
}

/// Measures how long a brand new user takes to reach their first rep.
///
/// - Only on the first install: a process that starts with onboarding already
///   done, or with an earlier record, records nothing.
/// - Times come from a monotonic [Stopwatch] started at [appOpened], in ms.
///   The clock starts when Dart's `main()` runs, so it leaves out the native
///   cold start (about 0.5-2 s before Dart runs); the real tap-to-first-rep
///   time is a little longer than the record.
/// - Only one app process is measured: if the app is closed after onboarding
///   and opened again, the next launch sees `onboarding_v1` and records
///   nothing more, so a record without `first_rep` is expected, not a bug.
/// - Each mark is recorded once; the record lives only in
///   SharedPreferences (`activation_v1`). Nothing is sent anywhere: the class
///   has no network code and no other part of the app reads the key except
///   the diag line in Settings › About (`SHOW_ACTIVATION_TIMER`).
class ActivationTimer {
  ActivationTimer({Stopwatch? stopwatch})
      : _stopwatch = stopwatch ?? Stopwatch();

  static ActivationTimer instance = ActivationTimer();

  /// A fresh timer, as after a process start (journeys and tests).
  @visibleForTesting
  static void resetForTest() => instance = ActivationTimer();

  static const prefsKey = 'activation_v1';

  /// Shows the timings in Settings › About. Off in store builds; on in the
  /// `diag` flavor or with `--dart-define=SHOW_ACTIVATION_TIMER=true`.
  static bool get visible =>
      const bool.fromEnvironment('SHOW_ACTIVATION_TIMER',
          defaultValue: false) ||
      appFlavor == 'diag';

  final Stopwatch _stopwatch;
  final Map<ActivationMark, int> _marks = {};

  /// null until [load] decides; true only on the first install.
  bool? _active;
  Future<void> _queue = Future.value();

  /// Read-only copy of the marks recorded in this process.
  Map<ActivationMark, int> get marks => Map.unmodifiable(_marks);
  bool get active => _active ?? false;

  /// Call first thing in `main()`: starts the clock at `app_open` = 0.
  void appOpened() {
    if (_stopwatch.isRunning || _marks.isNotEmpty) return;
    _stopwatch.start();
    _marks[ActivationMark.appOpen] = 0;
  }

  /// Decides once whether this run is the first install. Marks made before
  /// this completes are kept in memory and saved if it is.
  Future<void> load({SharedPreferences? prefs}) async {
    if (_active != null) return;
    final p = prefs ?? await SharedPreferences.getInstance();
    if (_active != null) return;
    final firstInstall =
        !(p.getBool('onboarding_v1') ?? false) && !p.containsKey(prefsKey);
    _active = firstInstall && _marks.containsKey(ActivationMark.appOpen);
    if (!_active!) {
      _marks.clear();
      return;
    }
    _save(p);
  }

  /// Records [mark] the first time it happens in this run.
  void mark(ActivationMark mark) {
    if (_active == false || !_stopwatch.isRunning) return;
    if (_marks.containsKey(mark)) return;
    _marks[mark] = _stopwatch.elapsedMilliseconds;
    if (_active == true) _save();
  }

  void _save([SharedPreferences? prefs]) {
    final snapshot = {
      for (final m in ActivationMark.values)
        if (_marks.containsKey(m)) m.key: _marks[m],
    };
    _queue = _queue.then((_) async {
      try {
        final p = prefs ?? await SharedPreferences.getInstance();
        await p.setString(prefsKey, jsonEncode(snapshot));
      } catch (error) {
        debugPrint('activation timer: $error');
      }
    });
  }

  /// Waits for pending writes (tests).
  @visibleForTesting
  Future<void> flush() => _queue;

  /// Removes the saved record ("Delete data" in Settings).
  static Future<void> clear({SharedPreferences? prefs}) async {
    final p = prefs ?? await SharedPreferences.getInstance();
    await p.remove(prefsKey);
  }

  /// The saved record, in [ActivationMark] order; empty if none.
  static Future<List<(ActivationMark, int)>> read(
      {SharedPreferences? prefs}) async {
    final p = prefs ?? await SharedPreferences.getInstance();
    final raw = p.getString(prefsKey);
    if (raw == null) return const [];
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return [
        for (final m in ActivationMark.values)
          if (map[m.key] is int) (m, map[m.key] as int),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// One line for Settings › About, e.g. `onboarding 12.3s · … · first rep 48.1s`.
  static String format(List<(ActivationMark, int)> record) => record
      .where((e) => e.$1 != ActivationMark.appOpen)
      .map((e) =>
          '${e.$1.key.replaceAll('_', ' ')} ${(e.$2 / 1000).toStringAsFixed(1)}s')
      .join(' · ');
}

/// Marks `placement_ready` and `first_rep` from the workout's read-only
/// [WorkoutUiState] (like the F-4 draft recorder): it never touches the
/// camera frames, pose handling or the rep counter.
class ActivationRecorder {
  ActivationRecorder(this._controller, {ActivationTimer? timer})
      : _timer = timer ?? ActivationTimer.instance {
    _controller.addListener(_changed);
  }

  final WorkoutController _controller;
  final ActivationTimer _timer;
  bool _placement = false, _rep = false;

  void _changed() {
    final s = _controller.state;
    if (!_placement && s.placementReady) {
      _placement = true;
      _timer.mark(ActivationMark.placementReady);
    }
    if (!_rep && s.reps > 0) {
      _rep = true;
      _timer.mark(ActivationMark.firstRep);
      dispose();
    }
  }

  void dispose() => _controller.removeListener(_changed);
}
