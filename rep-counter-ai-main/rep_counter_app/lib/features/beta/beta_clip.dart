import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:disk_space_plus/disk_space_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/feature_flags.dart';
import '../workout/application/workout_ui_state.dart';

/// Beta session video (L-D72). Staging / TestFlight builds with
/// `ENABLE_BETA_CLIP_UPLOAD` record a whole camera workout, after the tester
/// opted in, and upload it to the beta bucket (Cloudflare R2) with the app's
/// count and the tester's count. Production builds never construct any of
/// this (the release gate requires the flag off).
abstract final class BetaClip {
  static const bool enabled =
      FeatureFlags.enableBetaClipUpload && FeatureFlags.enableAccounts;

  static const retentionDays = 30;
  static const maxPerDay = 3;

  /// No recording when the phone has less free space than this (PM).
  static const minFreeBytes = 2 * 1024 * 1024 * 1024;

  /// A recording stops (and is kept) when free space falls below this.
  static const stopFreeBytes = 500 * 1024 * 1024;
  static const diskCheckEvery = Duration(seconds: 60);

  /// Counting must keep at least this share of its usual frame rate while
  /// recording (PM: > 10 % drop → step down to 720p).
  static const minFpsShare = 0.9;
}

/// Recording quality. The camera plugin uses one resolution for the preview,
/// the frames the rep counter reads and the recording, so a beta session
/// also analyses frames at this resolution. The codec is the platform's
/// default for the resolution (HEVC or H.264); the plugin cannot choose it.
enum BetaClipQuality {
  fhd(ResolutionPreset.veryHigh, 4000000, '1080p'),
  hd(ResolutionPreset.high, 2500000, '720p');

  const BetaClipQuality(this.preset, this.videoBitrate, this.label);
  final ResolutionPreset preset;
  final int videoBitrate;
  final String label;
}

// ---------------------------------------------------------------- settings

enum BetaClipConsentState { unset, accepted, declined }

/// The tester's answer to the video consent screen, on this device.
class BetaClipConsent {
  const BetaClipConsent();

  static const key = 'beta_clip_consent_v2';

  Future<BetaClipConsentState> read() async {
    try {
      final v = (await SharedPreferences.getInstance()).getString(key);
      return BetaClipConsentState.values
              .where((s) => s.name == v)
              .firstOrNull ??
          BetaClipConsentState.unset;
    } catch (_) {
      return BetaClipConsentState.unset;
    }
  }

  Future<void> write(BetaClipConsentState s) async =>
      (await SharedPreferences.getInstance()).setString(key, s.name);
}

/// Per-device values the recorder learns: the quality step and the usual
/// counting frame rate (measured in workouts that were not recorded).
class BetaClipDevicePrefs {
  const BetaClipDevicePrefs();

  static const qualityKey = 'beta_clip_quality_v1';
  static const baselineKey = 'beta_clip_fps_baseline_v1';

  Future<BetaClipQuality> quality() async {
    try {
      final v = (await SharedPreferences.getInstance()).getString(qualityKey);
      return BetaClipQuality.values.where((q) => q.name == v).firstOrNull ??
          BetaClipQuality.fhd;
    } catch (_) {
      return BetaClipQuality.fhd;
    }
  }

  Future<void> setQuality(BetaClipQuality q) async =>
      (await SharedPreferences.getInstance()).setString(qualityKey, q.name);

  Future<double?> baseline() async {
    try {
      return (await SharedPreferences.getInstance()).getDouble(baselineKey);
    } catch (_) {
      return null;
    }
  }

  /// Keeps a running average so one odd workout does not decide alone.
  Future<void> addBaseline(double fps) async {
    if (fps <= 0) return;
    final p = await SharedPreferences.getInstance();
    final old = p.getDouble(baselineKey);
    await p.setDouble(
        baselineKey, old == null ? fps : (old * 0.7 + fps * 0.3));
  }
}

/// Free bytes on the volume that holds [path], or null when unknown.
Future<int?> freeDiskBytes(String path) async {
  try {
    final mb = await DiskSpacePlus().getFreeDiskSpaceForPath(path);
    return mb == null ? null : (mb * 1024 * 1024).round();
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------- frame rate

/// Counts frames the rep counter takes (not the ones it drops while busy).
class FrameRateMeter {
  FrameRateMeter({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final _times = <DateTime>[];

  void tick() {
    final now = _clock();
    _times.add(now);
    final cut = now.subtract(const Duration(seconds: 10));
    while (_times.isNotEmpty && _times.first.isBefore(cut)) {
      _times.removeAt(0);
    }
  }

  /// Frames per second over the last [window] (0 when unknown).
  double over(Duration window) {
    final from = _clock().subtract(window);
    final n = _times.where((t) => !t.isBefore(from)).length;
    return n / (window.inMilliseconds / 1000);
  }
}

/// The median of the frame-rate samples taken at the end of each active
/// stretch (a set), so rests and the countdown do not dilute it.
double? medianFps(List<double> samples) {
  final s = samples.where((v) => v > 0).toList()..sort();
  if (s.isEmpty) return null;
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

// ---------------------------------------------------------------- recorder

/// The camera calls the recorder needs. [CameraController] in the app.
abstract interface class BetaClipCamera {
  /// Switches the image stream to a recording that streams the same frames.
  Future<void> startRecording(void Function(CameraImage) onFrame);

  /// Stops recording; returns the file. The image stream stops with it.
  Future<String> stopRecording();

  /// Restarts the plain image stream after a recording.
  Future<void> resumeStream(void Function(CameraImage) onFrame);

  bool get isRecording;
}

class CameraControllerClipCamera implements BetaClipCamera {
  CameraControllerClipCamera(this._c);
  final CameraController _c;

  @override
  bool get isRecording => _c.value.isRecordingVideo;

  @override
  Future<void> startRecording(void Function(CameraImage) onFrame) async {
    if (_c.value.isStreamingImages) await _c.stopImageStream();
    await _c.startVideoRecording(onAvailable: onFrame);
  }

  @override
  Future<String> stopRecording() async => (await _c.stopVideoRecording()).path;

  @override
  Future<void> resumeStream(void Function(CameraImage) onFrame) async {
    if (!_c.value.isStreamingImages && !_c.value.isRecordingVideo) {
      await _c.startImageStream(onFrame);
    }
  }
}

/// A recorded workout, kept on this device until it is queued for upload or
/// the result screen closes.
class BetaClipFile {
  BetaClipFile({
    required this.id,
    required this.path,
    required this.exerciseId,
    required this.duration,
    required this.quality,
    this.fpsBaseline,
    this.fpsDuring,
    this.fpsDrop = false,
    this.stoppedLowDisk = false,
  });

  final String id;
  final String path;
  final String exerciseId;
  final Duration duration;
  final BetaClipQuality quality;
  final double? fpsBaseline, fpsDuring;
  final bool fpsDrop;
  final bool stoppedLowDisk;

  Future<void> delete() => _deleteQuietly(path);
}

/// Why no video was kept, shown on the result screen of a beta build.
enum BetaClipSkip { lowDisk, failed }

/// Records a whole camera workout, from the countdown (so the stream switch
/// happens before the first rep) to the end. It never touches the rep
/// counter: frames go to the same callback before, during and after the
/// recording. It also measures the counting frame rate: workouts that are
/// not recorded set the device's usual rate; a recorded workout more than
/// 10 % below it steps this device down to 720p for the next ones.
class BetaClipRecorder {
  BetaClipRecorder({
    required this.exerciseId,
    required Listenable workout,
    required WorkoutUiPhase Function() phase,
    required this.camera,
    required this.onFrame,
    required this.takesFrame,
    Future<bool>? allowed,
    BetaClipDevicePrefs prefs = const BetaClipDevicePrefs(),
    Future<int?> Function(String path) freeBytes = freeDiskBytes,
    FrameRateMeter? meter,
    DateTime Function()? clock,
    Future<Directory> Function()? dir,
  })  : _workout = workout,
        _phase = phase,
        _prefs = prefs,
        _freeBytes = freeBytes,
        _clock = clock ?? DateTime.now,
        meter = meter ?? FrameRateMeter(clock: clock),
        _dir = dir ?? betaClipDirectory {
    _workout.addListener(_changed);
    quality = _decide(allowed ??
        const BetaClipConsent()
            .read()
            .then((s) => s == BetaClipConsentState.accepted));
  }

  final String exerciseId;
  final Listenable _workout;
  final WorkoutUiPhase Function() _phase;
  final BetaClipDevicePrefs _prefs;
  final Future<int?> Function(String path) _freeBytes;

  /// The current camera, or null while it is released.
  final BetaClipCamera? Function() camera;

  /// The page's frame handler (`CameraPage._onFrame`), passed through as is.
  final void Function(CameraImage) onFrame;

  /// True when the page will analyse the next frame (not busy, accepting).
  final bool Function() takesFrame;
  final FrameRateMeter meter;
  final DateTime Function() _clock;
  final Future<Directory> Function() _dir;

  /// The quality to open the camera with, or null to keep today's settings
  /// (no consent, low disk, or any error). Resolved before the camera opens.
  late final Future<BetaClipQuality?> quality;
  BetaClipQuality? _quality;
  double? _baseline;

  Future<void> _op = Future.value();
  bool _done = false;
  DateTime? _startedAt;
  WorkoutUiPhase? _last;
  final _samples = <double>[];
  Timer? _disk;
  bool _lowDiskStop = false;
  BetaClipFile? _clip;
  BetaClipSkip? skipped;

  Future<BetaClipQuality?> _decide(Future<bool> allowed) async {
    try {
      _baseline = await _prefs.baseline();
      if (!await allowed) return null;
      final dir = await _dir();
      final free = await _freeBytes(dir.path);
      if (free != null && free < BetaClip.minFreeBytes) {
        skipped = BetaClipSkip.lowDisk;
        return null;
      }
      return _quality = await _prefs.quality();
    } catch (e) {
      debugPrint('beta clip setup: $e');
      return null;
    }
  }

  /// The callback to give the image stream: counts a frame the counter will
  /// take, then hands every frame to [onFrame] unchanged.
  void frame(CameraImage image) {
    if (takesFrame()) meter.tick();
    onFrame(image);
  }

  bool get recording => _startedAt != null;

  static const _ends = {
    WorkoutUiPhase.ending,
    WorkoutUiPhase.saving,
    WorkoutUiPhase.done,
    WorkoutUiPhase.aborted,
  };

  void _changed() {
    final p = _phase();
    final was = _last;
    _last = p;
    // A set just ended: sample the counting rate of its last seconds.
    if (was == WorkoutUiPhase.active && p != WorkoutUiPhase.active) {
      _samples.add(meter.over(const Duration(seconds: 3)));
    }
    if (_done) return;
    if (_ends.contains(p)) {
      _done = true;
      if (recording) {
        _run(() => _stop());
      } else if (_quality == null && p != WorkoutUiPhase.aborted) {
        final m = medianFps(_samples);
        if (m != null) unawaited(_prefs.addBaseline(m));
      }
      return;
    }
    if (_quality != null &&
        !recording &&
        (p == WorkoutUiPhase.countdown || p == WorkoutUiPhase.active)) {
      _run(_start);
    }
  }

  void _run(Future<void> Function() f) => _op = _op.then((_) => f());

  Future<void> _start() async {
    if (_done || recording) return;
    final cam = camera();
    if (cam == null || cam.isRecording) return;
    try {
      await cam.startRecording(frame);
      _startedAt = _clock();
    } catch (e) {
      debugPrint('beta clip start: $e');
      _done = true;
      skipped = BetaClipSkip.failed;
      try {
        await cam.resumeStream(frame);
      } catch (_) {}
      return;
    }
    _disk = Timer.periodic(BetaClip.diskCheckEvery, (_) async {
      final free = await _freeBytes((await _dir()).path);
      if (free != null && free < BetaClip.stopFreeBytes && recording) {
        _lowDiskStop = true;
        _run(() => _stop(resume: true));
      }
    });
  }

  Future<void> _stop({bool resume = false, BetaClipCamera? on}) async {
    final from = _startedAt;
    if (from == null) return;
    _disk?.cancel();
    _startedAt = null;
    _done = true;
    final duration = _clock().difference(from);
    final cam = on ?? camera();
    if (cam == null || !cam.isRecording) return;
    try {
      final path = await cam.stopRecording();
      if (resume) await cam.resumeStream(frame);
      final id = newClipId();
      final dir = await _dir();
      final target = '${dir.path}/$id.mp4';
      await File(path).rename(target).catchError((_) => File(path).copy(target));
      if (path != target) await _deleteQuietly(path);
      final during = medianFps(_samples);
      final base = _baseline;
      final drop = during != null &&
          base != null &&
          during < base * BetaClip.minFpsShare;
      final q = _quality ?? BetaClipQuality.hd;
      if (drop && q == BetaClipQuality.fhd) {
        await _prefs.setQuality(BetaClipQuality.hd);
      }
      _clip = BetaClipFile(
        id: id,
        path: target,
        exerciseId: exerciseId,
        duration: duration,
        quality: q,
        fpsBaseline: base,
        fpsDuring: during,
        fpsDrop: drop,
        stoppedLowDisk: _lowDiskStop,
      );
    } catch (e) {
      debugPrint('beta clip stop: $e');
      skipped ??= BetaClipSkip.failed;
      try {
        if (resume) await cam.resumeStream(frame);
      } catch (_) {}
    }
  }

  /// Stops a recording before [cam] is released (backgrounded, end of
  /// workout). Keeps the file.
  Future<void> beforeRelease(BetaClipCamera cam) {
    _run(() => _stop(on: cam));
    return _op;
  }

  /// The recorded workout, handed to the result screen (once).
  BetaClipFile? takeClip() {
    final c = _clip;
    _clip = null;
    return c;
  }

  /// Leaving without a result screen: an unclaimed video is deleted.
  void dispose() {
    _workout.removeListener(_changed);
    _disk?.cancel();
    _done = true;
    final c = _clip;
    _clip = null;
    if (c != null) unawaited(c.delete());
  }
}

Future<void> _deleteQuietly(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}

/// Where recordings wait for the result screen (app temp). Files older than
/// a day are left-overs (crash, killed app) and are removed whenever a
/// recorder is created. Queued uploads live elsewhere ([betaUploadDirectory]).
Future<Directory> betaClipDirectory() async {
  final d = Directory('${Directory.systemTemp.path}/beta_clips');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

Future<void> cleanStaleBetaClips(
    {Duration olderThan = const Duration(days: 1)}) async {
  try {
    final d = await betaClipDirectory();
    final cut = DateTime.now().subtract(olderThan);
    await for (final f in d.list()) {
      if (f is File && (await f.lastModified()).isBefore(cut)) {
        await _deleteQuietly(f.path);
      }
    }
  } catch (_) {}
}

String newClipId() {
  final r = math.Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}
