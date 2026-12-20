import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../core/backend/backend_rpc.dart';
import '../../core/config/build_info.dart';
import '../workout/data/workout_record.dart';
import 'beta_clip.dart';

/// Upload queue for beta session videos (L-D72). A queued workout is moved
/// out of temp into app support, then uploaded in parts to Cloudflare R2
/// through presigned URLs from the `beta-upload` Edge Function. Parts that
/// R2 already has are skipped, so an upload resumes after a lost
/// connection or an app restart. By default it runs only on Wi-Fi while the
/// phone is charging; the tester can turn that off in Settings. Uploads run
/// while the app is open (the OS does not keep them going after it is closed);
/// the queue picks up again at the next start.

// ---------------------------------------------------------------- job

class BetaUploadJob {
  BetaUploadJob({
    required this.sessionId,
    required this.path,
    required this.bytes,
    required this.exerciseId,
    required this.sidecar,
    required this.createdAt,
    this.started = false,
    Map<int, String>? done,
    this.lastError,
  }) : done = done ?? {};

  final String sessionId;
  final String path;
  final int bytes;
  final String exerciseId;
  final Map<String, Object?> sidecar;
  final DateTime createdAt;

  /// The server has a row and a multipart upload for it.
  bool started;

  /// Part number → ETag of the parts sent.
  final Map<int, String> done;
  String? lastError;

  Map<String, Object?> toJson() => {
        'session_id': sessionId,
        'path': path,
        'bytes': bytes,
        'exercise_id': exerciseId,
        'sidecar': sidecar,
        'created_at': createdAt.toIso8601String(),
        'started': started,
        'done': {for (final e in done.entries) '${e.key}': e.value},
        'last_error': lastError,
      };

  static BetaUploadJob? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return BetaUploadJob(
        sessionId: j['session_id'] as String,
        path: j['path'] as String,
        bytes: (j['bytes'] as num).toInt(),
        exerciseId: j['exercise_id'] as String,
        sidecar: (j['sidecar'] as Map).cast<String, Object?>(),
        createdAt: DateTime.parse(j['created_at'] as String),
        started: j['started'] == true,
        done: {
          for (final e in ((j['done'] as Map?) ?? const {}).entries)
            int.parse('${e.key}'): '${e.value}',
        },
        lastError: j['last_error'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

class BetaUploadStore {
  const BetaUploadStore();

  static const key = 'beta_upload_queue_v1';
  static const wifiChargingKey = 'beta_upload_wifi_charging_v1';
  static const nearlyFullKey = 'beta_upload_nearly_full_v1';

  Future<List<BetaUploadJob>> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(key);
      if (raw == null) return [];
      return [
        for (final j in jsonDecode(raw) as List)
          if (BetaUploadJob.fromJson(j) case final BetaUploadJob job) job,
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<BetaUploadJob> jobs) async =>
      (await SharedPreferences.getInstance())
          .setString(key, jsonEncode([for (final j in jobs) j.toJson()]));

  /// Wi-Fi and charging only (default on).
  Future<bool> wifiAndCharging() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(wifiChargingKey) ??
          true;
    } catch (_) {
      return true;
    }
  }

  Future<void> setWifiAndCharging(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(wifiChargingKey, v);

  Future<bool> nearlyFull() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(nearlyFullKey) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setNearlyFull(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(nearlyFullKey, v);
}

/// Queued videos (app support, kept across restarts until sent or deleted).
Future<Directory> betaUploadDirectory() async {
  final d =
      Directory('${(await getApplicationSupportDirectory()).path}/beta_uploads');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

// ---------------------------------------------------------------- transport

/// The `beta-upload` function; [BackendException.code] is its `error`.
abstract interface class BetaUploadApi {
  Future<Map<String, Object?>> call(Map<String, Object?> body);
}

class SupabaseBetaUploadApi implements BetaUploadApi {
  SupabaseBetaUploadApi(sb.SupabaseClient client)
      : _rpc = SupabaseBackendRpc(client),
        _client = client;
  final BackendRpc _rpc;
  final sb.SupabaseClient _client;

  bool get signedIn => _client.auth.currentUser != null;

  @override
  Future<Map<String, Object?>> call(Map<String, Object?> body) async {
    final r = await _rpc.invoke('beta-upload', body);
    if (r is Map) return r.cast<String, Object?>();
    throw const BackendException('bad_response');
  }
}

/// PUTs one part of a file to a presigned URL; returns the ETag.
typedef PartPut = Future<String> Function(
    String url, File file, int offset, int size);

Future<String> httpPartPut(String url, File file, int offset, int size) async {
  final raf = await file.open();
  final List<int> bytes;
  try {
    await raf.setPosition(offset);
    bytes = await raf.read(size);
  } finally {
    await raf.close();
  }
  if (bytes.length != size) throw const BackendException('file_changed');
  final r = await http
      .put(Uri.parse(url), body: bytes)
      .timeout(const Duration(minutes: 5));
  final etag = r.headers['etag'];
  if (r.statusCode != 200 || etag == null) {
    throw BackendException('part_${r.statusCode}');
  }
  return etag;
}

/// Whether uploads may run now.
abstract interface class BetaUploadConditions {
  Future<bool> ok({required bool wifiAndCharging});
  Stream<void> get changes;
}

class DeviceUploadConditions implements BetaUploadConditions {
  final _battery = Battery();
  final _net = Connectivity();

  @override
  Future<bool> ok({required bool wifiAndCharging}) async {
    try {
      final n = await _net.checkConnectivity();
      if (n.every((c) => c == ConnectivityResult.none)) return false;
      if (!wifiAndCharging) return true;
      if (!n.contains(ConnectivityResult.wifi) &&
          !n.contains(ConnectivityResult.ethernet)) {
        return false;
      }
      final b = await _battery.batteryState;
      return b == BatteryState.charging || b == BatteryState.full;
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<void> get changes => StreamGroupLite.merge([
        _net.onConnectivityChanged.map((_) {}),
        _battery.onBatteryStateChanged.map((_) {}),
      ]);
}

/// Merges a few broadcast streams without pulling in package:async.
abstract final class StreamGroupLite {
  static Stream<void> merge(List<Stream<void>> streams) {
    late final StreamController<void> c;
    final subs = <StreamSubscription<void>>[];
    c = StreamController<void>.broadcast(
      onListen: () {
        for (final s in streams) {
          subs.add(s.listen(c.add, onError: (_) {}));
        }
      },
      onCancel: () {
        for (final s in subs) {
          s.cancel();
        }
        subs.clear();
      },
    );
    return c.stream;
  }
}

// ---------------------------------------------------------------- uploader

enum BetaQueueResult { queued, notSignedIn, failed }

@immutable
class BetaUploadStatus {
  const BetaUploadStatus(
      {this.pending = 0,
      this.uploading = false,
      this.nearlyFull = false,
      this.full = false,
      this.lastError});
  final int pending;
  final bool uploading, nearlyFull, full;
  final String? lastError;
}

class BetaUploader {
  BetaUploader({
    required this.api,
    required this.signedIn,
    this.store = const BetaUploadStore(),
    BetaUploadConditions? conditions,
    this.put = httpPartPut,
    Future<Directory> Function()? dir,
  })  : conditions = conditions ?? DeviceUploadConditions(),
        _dir = dir ?? betaUploadDirectory;

  static BetaUploader? _instance;

  /// The app's uploader (beta builds, signed in), or null.
  static BetaUploader? get instance {
    if (!BetaClip.enabled) return null;
    if (_instance != null) return _instance;
    try {
      final client = sb.Supabase.instance.client;
      final api = SupabaseBetaUploadApi(client);
      return _instance =
          BetaUploader(api: api, signedIn: () => api.signedIn);
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static set instance(BetaUploader? u) => _instance = u;

  final BetaUploadApi api;
  final bool Function() signedIn;
  final BetaUploadStore store;
  final BetaUploadConditions conditions;
  final PartPut put;
  final Future<Directory> Function() _dir;

  final status = ValueNotifier(const BetaUploadStatus());
  StreamSubscription<void>? _watch;
  Future<void>? _running;

  /// Moves [clip] into the queue with the tester's count and starts the
  /// queue. The temp file is gone afterwards either way.
  Future<BetaQueueResult> enqueue(
    BetaClipFile clip, {
    required WorkoutRecord record,
    required int userReps,
    String? cameraAngle,
  }) async {
    if (!signedIn()) return BetaQueueResult.notSignedIn;
    try {
      final dir = await _dir();
      final target = '${dir.path}/${clip.id}.mp4';
      await File(clip.path)
          .rename(target)
          .catchError((_) => File(clip.path).copy(target));
      if (clip.path != target) await clip.delete();
      final bytes = await File(target).length();
      final jobs = await store.load();
      jobs.add(BetaUploadJob(
        sessionId: clip.id,
        path: target,
        bytes: bytes,
        exerciseId: clip.exerciseId,
        sidecar: await betaSidecar(clip,
            record: record, userReps: userReps, cameraAngle: cameraAngle),
        createdAt: DateTime.now(),
      ));
      await store.save(jobs);
      kick();
      return BetaQueueResult.queued;
    } catch (e) {
      debugPrint('beta upload enqueue: $e');
      await clip.delete();
      return BetaQueueResult.failed;
    }
  }

  /// Runs the queue if allowed now; listens for network and charger changes.
  void kick() {
    _watch ??= conditions.changes.listen((_) => kick());
    _running ??= _drain().whenComplete(() => _running = null);
  }

  /// Waits for the current run (tests).
  Future<void> idle() async => _running;

  Future<void> refreshStatus({bool? uploading, String? error}) async {
    final jobs = await store.load();
    status.value = BetaUploadStatus(
      pending: jobs.length,
      uploading: uploading ?? status.value.uploading,
      nearlyFull: await store.nearlyFull(),
      full: jobs.any((j) => j.lastError == 'storage_full'),
      lastError: error ?? jobs.map((j) => j.lastError).nonNulls.firstOrNull,
    );
  }

  Future<void> _drain() async {
    try {
      while (true) {
        final jobs = await store.load();
        if (jobs.isEmpty || !signedIn()) break;
        if (!await conditions.ok(
            wifiAndCharging: await store.wifiAndCharging())) {
          break;
        }
        await refreshStatus(uploading: true);
        final job = jobs.first;
        final outcome = await _upload(job);
        final now = await store.load();
        final i = now.indexWhere((j) => j.sessionId == job.sessionId);
        if (outcome == null) {
          if (i >= 0) now.removeAt(i);
          await _deleteQuietly(job.path);
          await store.save(now);
          continue;
        }
        if (i >= 0) now[i] = job..lastError = outcome;
        await store.save(now);
        // Stop on anything that will not change by retrying right away.
        break;
      }
    } catch (e) {
      debugPrint('beta upload: $e');
    } finally {
      await refreshStatus(uploading: false);
    }
  }

  /// Uploads [job]; null when done, else the error code (job stays queued).
  Future<String?> _upload(BetaUploadJob job) async {
    final file = File(job.path);
    if (!await file.exists()) return null; // deleted meanwhile: drop it.
    try {
      var r = await api.call(job.started
          ? {'action': 'resume', 'session_id': job.sessionId}
          : {
              'action': 'start',
              'session_id': job.sessionId,
              'bytes': job.bytes,
              'exercise_id': job.exerciseId,
              'sidecar': job.sidecar,
            });
      job.started = true;
      await _persist(job);
      while (true) {
        await store.setNearlyFull(r['storage_nearly_full'] == true);
        for (final d in (r['done'] as List? ?? const [])) {
          if (d is Map) job.done[(d['n'] as num).toInt()] = '${d['etag']}';
        }
        final partSize = (r['part_size'] as num).toInt();
        for (final p in (r['parts'] as List? ?? const [])) {
          if (p is! Map) continue;
          final n = (p['n'] as num).toInt();
          if (job.done.containsKey(n)) continue;
          final size = (p['size'] as num).toInt();
          job.done[n] =
              await put(p['url'] as String, file, (n - 1) * partSize, size);
          await _persist(job);
        }
        if (r['more'] != true) break;
        r = await api.call({'action': 'resume', 'session_id': job.sessionId});
      }
      final parts = job.done.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      await api.call({
        'action': 'complete',
        'session_id': job.sessionId,
        'parts': [
          for (final e in parts) {'n': e.key, 'etag': e.value},
        ],
      });
      return null;
    } on BackendException catch (e) {
      if (e.code == 'not_found') {
        // The server dropped it (expired reservation): start over.
        job
          ..started = false
          ..done.clear();
      }
      if (e.code == 'storage_full') await store.setNearlyFull(true);
      return e.code;
    } catch (e) {
      debugPrint('beta upload part: $e');
      return 'network';
    }
  }

  Future<void> _persist(BetaUploadJob job) async {
    final jobs = await store.load();
    final i = jobs.indexWhere((j) => j.sessionId == job.sessionId);
    if (i < 0) return;
    jobs[i] = job;
    await store.save(jobs);
  }

  /// Settings › Delete my videos: everything on the server, then the queue.
  Future<bool> deleteAll() async {
    try {
      await api.call({'action': 'delete_all'});
    } on BackendException {
      return false;
    }
    final jobs = await store.load();
    for (final j in jobs) {
      await _deleteQuietly(j.path);
    }
    await store.save([]);
    await store.setNearlyFull(false);
    await refreshStatus();
    return true;
  }
}

Future<void> _deleteQuietly(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}

/// The JSON stored next to the video (no name, e-mail or account data; the
/// object key holds the user id).
Future<Map<String, Object?>> betaSidecar(
  BetaClipFile clip, {
  required WorkoutRecord record,
  required int userReps,
  String? cameraAngle,
  Future<BuildInfo?> Function() buildInfo = BuildInfo.load,
  Future<String?> Function() deviceModel = betaDeviceModel,
}) async {
  final info = await buildInfo();
  double? r1(double? v) => v == null ? null : (v * 10).roundToDouble() / 10;
  return {
    'exercise_id': clip.exerciseId,
    'set_reps': record.setReps,
    'app_reps': record.reps,
    'user_reps': userReps,
    'camera_angle': cameraAngle,
    'duration_ms': clip.duration.inMilliseconds,
    'resolution': clip.quality.label,
    'video_bitrate': clip.quality.videoBitrate,
    'fps_baseline': r1(clip.fpsBaseline),
    'fps_during': r1(clip.fpsDuring),
    'fps_drop': clip.fpsDrop,
    'stopped_low_disk': clip.stoppedLowDisk,
    'device_model': await deviceModel(),
    'os_version': _os(),
    'platform': _platform(),
    'app_version': info == null ? null : '${info.version}+${info.buildNumber}',
  };
}

/// The phone model without a plugin: `uname().machine` on iOS (e.g.
/// "iPhone15,2"), the build properties on Android.
Future<String?> betaDeviceModel() async {
  try {
    if (Platform.isIOS) return _iosMachine();
    if (Platform.isAndroid) {
      Future<String> prop(String k) async =>
          '${(await Process.run('getprop', [k])).stdout}'.trim();
      final m = '${await prop('ro.product.manufacturer')} '
              '${await prop('ro.product.model')}'
          .trim();
      return m.isEmpty ? null : m;
    }
  } catch (_) {}
  return null;
}

// Darwin `struct utsname`: five fields of 256 bytes; machine is the last.
const _utsField = 256;

String? _iosMachine() {
  final uname = ffi.DynamicLibrary.process().lookupFunction<
      ffi.Int32 Function(ffi.Pointer<ffi.Uint8>),
      int Function(ffi.Pointer<ffi.Uint8>)>('uname');
  final buf = _alloc(_utsField * 5);
  try {
    if (uname(buf) != 0) return null;
    final bytes = <int>[];
    for (var i = _utsField * 4; i < _utsField * 5; i++) {
      final b = buf[i];
      if (b == 0) break;
      bytes.add(b);
    }
    return bytes.isEmpty ? null : String.fromCharCodes(bytes);
  } finally {
    _free(buf);
  }
}

final _malloc = ffi.DynamicLibrary.process().lookupFunction<
    ffi.Pointer<ffi.Uint8> Function(ffi.IntPtr),
    ffi.Pointer<ffi.Uint8> Function(int)>('malloc');
final _freeFn = ffi.DynamicLibrary.process().lookupFunction<
    ffi.Void Function(ffi.Pointer<ffi.Uint8>),
    void Function(ffi.Pointer<ffi.Uint8>)>('free');
ffi.Pointer<ffi.Uint8> _alloc(int n) => _malloc(n);
void _free(ffi.Pointer<ffi.Uint8> p) => _freeFn(p);

String? _os() {
  try {
    return Platform.operatingSystemVersion;
  } catch (_) {
    return null;
  }
}

String? _platform() {
  try {
    if (Platform.isIOS) return 'ios';
    if (Platform.isAndroid) return 'android';
  } catch (_) {}
  return null;
}
