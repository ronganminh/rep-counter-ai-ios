import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../core/backend/backend_rpc.dart';
import '../../core/config/build_info.dart';
import '../../core/config/feature_flags.dart';
import '../workout/application/workout_ui_state.dart';

/// Beta clip upload (L-D72). Staging / TestFlight builds with
/// `ENABLE_BETA_CLIP_UPLOAD` can record the first set of a camera workout and,
/// if the tester opted in and taps Send, upload it with the app's count and
/// the tester's count. Production builds never construct any of this.
abstract final class BetaClip {
  static const bool enabled =
      FeatureFlags.enableBetaClipUpload && FeatureFlags.enableAccounts;

  static const bucket = 'beta-clips';
  static const maxBytes = 15 * 1024 * 1024;
  static const maxPerDay = 20;
  static const retentionDays = 30;

  /// Longest clip: the first set, stopped at rest or after this.
  static const maxDuration = Duration(seconds: 60);

  /// Video bit rate while recording. At 1 Mbit/s a 60 s clip is about
  /// 7.5 MB. The camera's frame rate and resolution are not touched: the
  /// rep counter keeps exactly the frames it has today.
  static const videoBitrate = 1000000;

  /// Recording stops (and the file is dropped) when the analysed frame rate
  /// falls below this share of the rate before recording (PM: > 10 % drop).
  static const minFpsShare = 0.9;
}

// ---------------------------------------------------------------- consent

enum BetaClipConsentState { unset, accepted, declined }

/// The tester's answer to the clip consent screen, on this device.
class BetaClipConsent {
  const BetaClipConsent();

  static const key = 'beta_clip_consent_v1';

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

// ---------------------------------------------------------------- frame rate

/// Counts analysed frames (the camera image stream) to compare the frame
/// rate before and during recording.
class FrameRateMeter {
  FrameRateMeter({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final _times = <DateTime>[];

  void tick() {
    final now = _clock();
    _times.add(now);
    // Keep 10 s, enough for both windows.
    final cut = now.subtract(const Duration(seconds: 10));
    while (_times.isNotEmpty && _times.first.isBefore(cut)) {
      _times.removeAt(0);
    }
  }

  /// Frames per second over the last [window] (0 when unknown).
  double over(Duration window) {
    final now = _clock();
    final from = now.subtract(window);
    final n = _times.where((t) => !t.isBefore(from)).length;
    return n / (window.inMilliseconds / 1000);
  }

  /// Frames per second since [from].
  double since(DateTime from) {
    final now = _clock();
    final ms = now.difference(from).inMilliseconds;
    if (ms <= 0) return 0;
    final n = _times.where((t) => !t.isBefore(from)).length;
    return n / (ms / 1000);
  }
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

/// A recorded set, kept on this device until it is sent or the result
/// screen closes.
class BetaClipFile {
  BetaClipFile({
    required this.id,
    required this.path,
    required this.exerciseId,
    required this.duration,
    required this.fpsBefore,
    required this.fpsDuring,
  });

  final String id;
  final String path;
  final String exerciseId;
  final Duration duration;
  final double fpsBefore, fpsDuring;

  Future<void> delete() async {
    try {
      await File(path).delete();
    } catch (_) {}
  }
}

/// Why no clip was kept, shown on the result screen of a beta build.
enum BetaClipSkip { fpsDrop, failed }

/// Records the first set of a camera workout, from the countdown (so the
/// stream switch happens before the first rep) to the first rest, the end,
/// or [BetaClip.maxDuration]. It never touches the rep counter: the frames
/// go to the same callback, before, during and after the recording.
class BetaClipRecorder {
  BetaClipRecorder({
    required this.exerciseId,
    required Listenable workout,
    required WorkoutUiPhase Function() phase,
    required this.camera,
    required this.onFrame,
    Future<bool>? allowed,
    FrameRateMeter? meter,
    DateTime Function()? clock,
    Future<Directory> Function()? dir,
    this.maxDuration = BetaClip.maxDuration,
    this.fpsCheckAfter = const Duration(seconds: 3),
  })  : _workout = workout,
        _phase = phase,
        _clock = clock ?? DateTime.now,
        meter = meter ?? FrameRateMeter(clock: clock),
        _dir = dir ?? betaClipDirectory,
        _allowed = allowed ??
            const BetaClipConsent()
                .read()
                .then((s) => s == BetaClipConsentState.accepted) {
    _workout.addListener(_changed);
  }

  /// The tester accepted the clip consent (checked before recording).
  final Future<bool> _allowed;

  final String exerciseId;
  final Listenable _workout;
  final WorkoutUiPhase Function() _phase;

  /// The current camera, or null while it is released.
  final BetaClipCamera? Function() camera;

  /// The page's frame handler (`CameraPage._onFrame`), passed through as is.
  final void Function(CameraImage) onFrame;
  final FrameRateMeter meter;
  final DateTime Function() _clock;
  final Future<Directory> Function() _dir;
  final Duration maxDuration, fpsCheckAfter;

  Future<void> _op = Future.value();
  bool _done = false;
  DateTime? _startedAt;
  double _fpsBefore = 0;
  Timer? _cap, _check;
  BetaClipFile? _clip;
  BetaClipSkip? skipped;

  /// The callback to give the image stream: counts the frame, then hands it
  /// to [onFrame] unchanged.
  void frame(CameraImage image) {
    meter.tick();
    onFrame(image);
  }

  bool get recording => _startedAt != null;

  void _changed() {
    if (_done) return;
    final p = _phase();
    if (!recording &&
        (p == WorkoutUiPhase.countdown || p == WorkoutUiPhase.active)) {
      _run(_start);
    } else if (recording &&
        const {
          WorkoutUiPhase.resting,
          WorkoutUiPhase.ending,
          WorkoutUiPhase.saving,
          WorkoutUiPhase.done,
          WorkoutUiPhase.aborted,
        }.contains(p)) {
      _run(() => _stop(resume: p == WorkoutUiPhase.resting));
    }
  }

  void _run(Future<void> Function() f) => _op = _op.then((_) => f());

  Future<void> _start() async {
    if (_done || recording) return;
    if (!await _allowed) {
      _done = true;
      return;
    }
    final cam = camera();
    if (cam == null || cam.isRecording) return;
    _fpsBefore = meter.over(const Duration(seconds: 3));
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
    _cap = Timer(maxDuration, () => _run(() => _stop(resume: true)));
    _check = Timer(fpsCheckAfter, () => _run(_checkFps));
  }

  Future<void> _checkFps() async {
    final from = _startedAt;
    if (from == null || _fpsBefore <= 0) return;
    if (meter.since(from) < _fpsBefore * BetaClip.minFpsShare) {
      skipped = BetaClipSkip.fpsDrop;
      await _stop(resume: true, keep: false);
    }
  }

  Future<void> _stop(
      {required bool resume, bool keep = true, BetaClipCamera? on}) async {
    final from = _startedAt;
    if (from == null) return;
    _cap?.cancel();
    _check?.cancel();
    _startedAt = null;
    _done = true;
    final duration = _clock().difference(from);
    final fpsDuring = meter.since(from);
    final cam = on ?? camera();
    if (cam == null || !cam.isRecording) return;
    try {
      final path = await cam.stopRecording();
      if (resume) await cam.resumeStream(frame);
      if (!keep) {
        await _deleteQuietly(path);
        return;
      }
      final id = newClipId();
      final dir = await _dir();
      final target = '${dir.path}/$id.mp4';
      await File(path).rename(target).catchError((_) => File(path).copy(target));
      if (path != target) await _deleteQuietly(path);
      _clip = BetaClipFile(
          id: id,
          path: target,
          exerciseId: exerciseId,
          duration: duration,
          fpsBefore: _fpsBefore,
          fpsDuring: fpsDuring);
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
    _run(() => _stop(resume: false, on: cam));
    return _op;
  }

  /// The recorded clip, handed to the result screen (once).
  BetaClipFile? takeClip() {
    final c = _clip;
    _clip = null;
    return c;
  }

  /// Leaving without a result screen: an unclaimed clip is deleted.
  void dispose() {
    _workout.removeListener(_changed);
    _cap?.cancel();
    _check?.cancel();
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

/// Where clips wait (app temp). Files older than an hour are left-overs
/// (crash, killed app) and are removed whenever a recorder is created.
Future<Directory> betaClipDirectory() async {
  final d = Directory('${Directory.systemTemp.path}/beta_clips');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

Future<void> cleanStaleBetaClips(
    {Duration olderThan = const Duration(hours: 1)}) async {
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

// ---------------------------------------------------------------- upload

enum BetaClipSendResult {
  sent,
  needsWifi,
  tooLarge,
  dailyLimit,
  notSignedIn,
  failed,
}

/// Storage and RPC calls for an upload; Supabase in the app, fakes in tests.
abstract interface class BetaClipBackend {
  String? get userId;
  Future<void> upload(String objectPath, File file);
  Future<void> removeFiles(List<String> objectPaths);
  Future<Object?> rpc(String function, Map<String, Object?> params);
  Future<List<Map<String, Object?>>> myClips();
  Future<void> deleteMyRows();
}

class SupabaseBetaClipBackend implements BetaClipBackend {
  SupabaseBetaClipBackend(this._client) : _rpc = SupabaseBackendRpc(_client);
  final sb.SupabaseClient _client;
  final BackendRpc _rpc;

  @override
  String? get userId => _client.auth.currentUser?.id;

  @override
  Future<void> upload(String objectPath, File file) async {
    try {
      await _client.storage.from(BetaClip.bucket).upload(objectPath, file,
          fileOptions:
              const sb.FileOptions(contentType: 'video/mp4', upsert: false));
    } on sb.StorageException catch (e) {
      throw BackendException(e.statusCode ?? 'storage');
    } on SocketException {
      throw const BackendException('network');
    }
  }

  @override
  Future<void> removeFiles(List<String> objectPaths) async {
    if (objectPaths.isEmpty) return;
    try {
      await _client.storage.from(BetaClip.bucket).remove(objectPaths);
    } on sb.StorageException catch (e) {
      throw BackendException(e.statusCode ?? 'storage');
    } on SocketException {
      throw const BackendException('network');
    }
  }

  @override
  Future<Object?> rpc(String function, Map<String, Object?> params) =>
      _rpc.rpc(function, params);

  @override
  Future<List<Map<String, Object?>>> myClips() async {
    final id = userId;
    if (id == null) return const [];
    return _rpc.select('beta_clips', {'user_id': id});
  }

  @override
  Future<void> deleteMyRows() async {
    final id = userId;
    if (id == null) return;
    try {
      await _client.from('beta_clips').delete().eq('user_id', id);
    } on sb.PostgrestException catch (e) {
      throw BackendException(e.code ?? 'unknown');
    } on SocketException {
      throw const BackendException('network');
    }
  }
}

BetaClipBackend? createBetaClipBackend() {
  if (!BetaClip.enabled) return null;
  try {
    return SupabaseBetaClipBackend(sb.Supabase.instance.client);
  } catch (_) {
    return null;
  }
}

Future<bool> onWifi() async {
  try {
    final r = await Connectivity().checkConnectivity();
    return r.contains(ConnectivityResult.wifi) ||
        r.contains(ConnectivityResult.ethernet);
  } catch (_) {
    return false;
  }
}

String? _platform() {
  try {
    if (Platform.isIOS) return 'ios';
    if (Platform.isAndroid) return 'android';
  } catch (_) {}
  return null;
}

/// Uploads [clip] (file, then metadata row). Wi-Fi only unless
/// [allowMobileData]. The local file is deleted once sent.
Future<BetaClipSendResult> sendBetaClip(
  BetaClipFile clip, {
  required int appReps,
  required int userReps,
  String? cameraAngle,
  bool allowMobileData = false,
  BetaClipBackend? backend,
  Future<bool> Function() wifi = onWifi,
  Future<BuildInfo?> Function() buildInfo = BuildInfo.load,
}) async {
  final b = backend ?? createBetaClipBackend();
  final user = b?.userId;
  if (b == null || user == null) return BetaClipSendResult.notSignedIn;
  if (!allowMobileData && !await wifi()) return BetaClipSendResult.needsWifi;
  final file = File(clip.path);
  final int size;
  try {
    size = await file.length();
  } catch (_) {
    return BetaClipSendResult.failed;
  }
  if (size <= 0) return BetaClipSendResult.failed;
  if (size > BetaClip.maxBytes) return BetaClipSendResult.tooLarge;
  final objectPath = '$user/${clip.id}.mp4';
  try {
    await b.upload(objectPath, file);
    final info = await buildInfo();
    await b.rpc('beta_clip_add', {
      'p_id': clip.id,
      'p_exercise_id': clip.exerciseId,
      'p_app_reps': appReps,
      'p_user_reps': userReps,
      'p_camera_angle': cameraAngle,
      'p_duration_ms': clip.duration.inMilliseconds,
      'p_size_bytes': size,
      'p_fps_before': _round1(clip.fpsBefore),
      'p_fps_during': _round1(clip.fpsDuring),
      'p_app_version':
          info == null ? null : '${info.version}+${info.buildNumber}',
      'p_platform': _platform(),
    });
  } on BackendException catch (e) {
    if (e.code == '54000') return BetaClipSendResult.dailyLimit;
    // The storage policy refuses the 21st file of the day with a 403.
    if (e.code == '403') return BetaClipSendResult.dailyLimit;
    if (e.notSignedIn) return BetaClipSendResult.notSignedIn;
    return BetaClipSendResult.failed;
  }
  await clip.delete();
  return BetaClipSendResult.sent;
}

double _round1(double v) => (v * 10).roundToDouble() / 10;

/// Settings › Beta clips › Delete my clips: every file in my folder, then
/// my rows. Returns false when something could not be deleted.
Future<bool> deleteMyBetaClips({BetaClipBackend? backend}) async {
  final b = backend ?? createBetaClipBackend();
  if (b == null || b.userId == null) return false;
  try {
    final rows = await b.myClips();
    await b.removeFiles([
      for (final r in rows)
        if (r['storage_path'] case final String p) p,
    ]);
    await b.deleteMyRows();
    return true;
  } on BackendException {
    return false;
  }
}
