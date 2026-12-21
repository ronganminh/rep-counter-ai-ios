import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:background_downloader/background_downloader.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../core/backend/backend_rpc.dart';
import '../../core/config/build_info.dart';
import '../../l10n/app_localizations.dart';
import '../workout/data/workout_record.dart';
import 'beta_clip.dart';

/// Upload queue for beta session videos (L-D72). A queued workout is moved
/// out of temp into app support, then uploaded in parts to Cloudflare R2
/// through presigned URLs from the `beta-upload` Edge Function. Parts that
/// R2 already has are skipped, so an upload resumes after a lost
/// connection or an app restart. By default it runs only on Wi-Fi while the
/// phone is charging; the tester can turn that off in Settings. Parts are
/// handed to the OS ([BackgroundPartTransfer]: a background URLSession on
/// iOS, WorkManager on Android), so they keep going while the app is
/// suspended or the screen is locked. The upload is completed, and the local
/// file deleted, only after the server confirms every part; if the tester
/// force-quits, the next start asks the server which parts are missing and
/// sends only those.

// ---------------------------------------------------------------- job

/// waiting: not started (conditions); uploading: parts with the OS;
/// sent: the server confirmed every part; error: needs Retry.
enum BetaJobState { waiting, uploading, sent, error }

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
    this.state = BetaJobState.waiting,
    this.partSize = 0,
    this.sentAt,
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
  BetaJobState state;

  /// Part size the server uses (0 until it said).
  int partSize;
  DateTime? sentAt;

  int get parts => partSize <= 0 ? 0 : (bytes + partSize - 1) ~/ partSize;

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
        'state': state.name,
        'part_size': partSize,
        'sent_at': sentAt?.toIso8601String(),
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
        state: BetaJobState.values
                .where((v) => v.name == j['state'])
                .firstOrNull ??
            (j['started'] == true
                ? BetaJobState.uploading
                : BetaJobState.waiting),
        partSize: (j['part_size'] as num?)?.toInt() ?? 0,
        sentAt: DateTime.tryParse('${j['sent_at']}'),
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
  final d = Directory(
      '${(await getApplicationSupportDirectory()).path}/beta_uploads');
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

// ---------------------------------------------------------------- parts

/// One part PUT to a presigned R2 URL.
@immutable
class BetaPartTask {
  const BetaPartTask({
    required this.sessionId,
    required this.n,
    required this.url,
    required this.path,
    required this.offset,
    required this.size,
    required this.wifiOnly,
  });
  final String sessionId;
  final int n;
  final String url;
  final String path;
  final int offset, size;
  final bool wifiOnly;

  String get id => betaPartId(sessionId, n);
}

String betaPartId(String sessionId, int n) => '$sessionId:$n';

enum BetaPartState { running, done, failed, canceled }

@immutable
class BetaPartEvent {
  const BetaPartEvent(this.sessionId, this.n, this.state,
      {this.progress, this.etag, this.error});
  final String sessionId;
  final int n;
  final BetaPartState state;
  final double? progress;
  final String? etag;
  final String? error;
}

/// Sends parts outside the app's own process: a background URLSession on
/// iOS (continues while the app is suspended or the screen is locked),
/// WorkManager on Android. Nothing here keeps the screen on.
abstract interface class BetaPartTransfer {
  /// Re-attaches to transfers from an earlier run; call once at start.
  Future<void> start();

  /// Ids ([BetaPartTask.id]) the OS still has queued or running.
  Future<Set<String>> active();
  Future<bool> enqueue(BetaPartTask task);
  Future<void> cancel(String sessionId);
  Stream<BetaPartEvent> get events;
}

const betaPartGroup = 'beta-videos';

class BackgroundPartTransfer implements BetaPartTransfer {
  BackgroundPartTransfer();

  final _events = StreamController<BetaPartEvent>.broadcast();
  bool _started = false;

  FileDownloader get _d => FileDownloader();

  static BetaPartEvent? _event(TaskUpdate u) {
    final i = u.task.taskId.lastIndexOf(':');
    if (i < 0 || u.task.group != betaPartGroup) return null;
    final session = u.task.taskId.substring(0, i);
    final n = int.tryParse(u.task.taskId.substring(i + 1));
    if (n == null) return null;
    if (u is TaskProgressUpdate) {
      if (u.progress < 0) return null;
      return BetaPartEvent(session, n, BetaPartState.running,
          progress: u.progress);
    }
    if (u is! TaskStatusUpdate) return null;
    switch (u.status) {
      case TaskStatus.complete:
        final etag = u.responseHeaders?['etag'];
        return etag == null
            ? BetaPartEvent(session, n, BetaPartState.failed, error: 'no_etag')
            : BetaPartEvent(session, n, BetaPartState.done, etag: etag);
      case TaskStatus.failed:
      case TaskStatus.notFound:
        return BetaPartEvent(session, n, BetaPartState.failed,
            error: u.responseStatusCode == null
                ? 'network'
                : 'part_${u.responseStatusCode}');
      case TaskStatus.canceled:
        return BetaPartEvent(session, n, BetaPartState.canceled);
      default:
        return BetaPartEvent(session, n, BetaPartState.running);
    }
  }

  @override
  Future<void> start() async {
    if (_started) return;
    _started = true;
    final l = _strings();
    _d.configureNotificationForGroup(
      betaPartGroup,
      running: TaskNotification(l.betaUploadNotifRunningTitle,
          l.betaUploadNotifRunningBody('{numFinished}', '{numTotal}')),
      complete: TaskNotification(
          l.betaUploadNotifDoneTitle, l.betaUploadNotifDoneBody),
      error: TaskNotification(
          l.betaUploadNotifErrorTitle, l.betaUploadNotifErrorBody),
      progressBar: true,
      groupNotificationId: betaPartGroup,
    );
    _d.updates.listen((u) {
      final e = _event(u);
      if (e != null) _events.add(e);
    });
    await _d.trackTasksInGroup(betaPartGroup, markDownloadedComplete: false);
    await _d.resumeFromBackground();
  }

  @override
  Future<Set<String>> active() async => {
        for (final t in await _d.allTasks(group: betaPartGroup)) t.taskId,
      };

  @override
  Future<bool> enqueue(BetaPartTask t) {
    final dir = File(t.path).parent.path;
    return _d.enqueue(UploadTask(
      taskId: t.id,
      url: t.url,
      filename: File(t.path).uri.pathSegments.last,
      directory: dir,
      baseDirectory: BaseDirectory.root,
      httpRequestMethod: 'PUT',
      post: 'binary',
      mimeType: 'video/mp4',
      headers: {'Range': 'bytes=${t.offset}-${t.offset + t.size - 1}'},
      group: betaPartGroup,
      updates: Updates.statusAndProgress,
      requiresWiFi: t.wifiOnly,
      retries: 3,
    ));
  }

  @override
  Future<void> cancel(String sessionId) async {
    final ids = [
      for (final t in await _d.allTasks(group: betaPartGroup))
        if (t.taskId.startsWith('$sessionId:')) t.taskId,
    ];
    if (ids.isNotEmpty) await _d.cancelTasksWithIds(ids);
  }

  @override
  Stream<BetaPartEvent> get events => _events.stream;
}

AppLocalizations _strings() {
  try {
    return lookupAppLocalizations(
        Locale(PlatformDispatcher.instance.locale.languageCode));
  } catch (_) {
    return lookupAppLocalizations(const Locale('en'));
  }
}

/// Asks for notification permission (for upload progress and the finished
/// or failed notice). Called when the tester turns beta videos on.
Future<void> requestBetaUploadNotifications() async {
  try {
    final p = FileDownloader().permissions;
    if (await p.status(PermissionType.notifications) !=
        PermissionStatus.granted) {
      await p.request(PermissionType.notifications);
    }
  } catch (_) {}
}

/// Whether uploads may start now.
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
      {this.jobs = const [],
      this.progress = const {},
      this.nearlyFull = false});
  final List<BetaUploadJob> jobs;

  /// Session id → 0..1 for sessions being sent.
  final Map<String, double> progress;
  final bool nearlyFull;

  Iterable<BetaUploadJob> get open =>
      jobs.where((j) => j.state != BetaJobState.sent);
  int get pending => open.length;
  bool get uploading => jobs.any((j) => j.state == BetaJobState.uploading);
  bool get full => jobs.any((j) => j.lastError == 'storage_full');
  String? get lastError => open.map((j) => j.lastError).nonNulls.firstOrNull;
}

class BetaUploader {
  BetaUploader({
    required this.api,
    required this.signedIn,
    this.store = const BetaUploadStore(),
    BetaUploadConditions? conditions,
    BetaPartTransfer? transfer,
    Future<Directory> Function()? dir,
  })  : conditions = conditions ?? DeviceUploadConditions(),
        transfer = transfer ?? BackgroundPartTransfer(),
        _dir = dir ?? betaUploadDirectory;

  static BetaUploader? _instance;

  /// The app's uploader (beta builds), or null.
  static BetaUploader? get instance {
    if (!BetaClip.enabled) return null;
    if (_instance != null) return _instance;
    try {
      final client = sb.Supabase.instance.client;
      final api = SupabaseBetaUploadApi(client);
      return _instance = BetaUploader(api: api, signedIn: () => api.signedIn);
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
  final BetaPartTransfer transfer;
  final Future<Directory> Function() _dir;

  final status = ValueNotifier(const BetaUploadStatus());
  final Map<String, Map<int, double>> _partProgress = {};
  StreamSubscription<void>? _watch;
  StreamSubscription<BetaPartEvent>? _parts;
  Future<void>? _running;
  bool _again = false;
  Future<void>? _started;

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

  /// Attaches to background transfers once, then syncs the queue. Safe to
  /// call often (app start, Settings, camera page).
  void kick() {
    _watch ??= conditions.changes.listen((_) => kick());
    _started ??= _start();
    if (_running != null) {
      _again = true;
      return;
    }
    _running = _started!.then((_) => _drain()).whenComplete(() {
      _running = null;
      if (_again) {
        _again = false;
        kick();
      }
    });
  }

  Future<void> _start() async {
    _parts = transfer.events.listen(_onPart);
    try {
      await transfer.start();
    } catch (e) {
      debugPrint('beta upload start: $e');
    }
  }

  /// Waits until the queue is quiet (tests).
  Future<void> idle() async {
    while (_running != null) {
      await _running;
    }
  }

  @visibleForTesting
  Future<void> dispose() async {
    await _watch?.cancel();
    await _parts?.cancel();
  }

  Future<void> refreshStatus() async {
    final jobs = await store.load();
    status.value = BetaUploadStatus(
      jobs: List.unmodifiable(jobs),
      progress: {
        for (final j in jobs)
          if (j.state == BetaJobState.uploading) j.sessionId: _progress(j),
      },
      nearlyFull: await store.nearlyFull(),
    );
  }

  double _progress(BetaUploadJob j) {
    if (j.bytes <= 0 || j.partSize <= 0) return 0;
    var sent = 0.0;
    final running = _partProgress[j.sessionId] ?? const {};
    for (var n = 1; n <= j.parts; n++) {
      final size =
          n < j.parts ? j.partSize : j.bytes - j.partSize * (j.parts - 1);
      if (j.done.containsKey(n)) {
        sent += size;
      } else {
        sent += size * (running[n] ?? 0);
      }
    }
    return (sent / j.bytes).clamp(0, 1).toDouble();
  }

  Future<void> _onPart(BetaPartEvent e) async {
    switch (e.state) {
      case BetaPartState.running:
        if (e.progress != null) {
          (_partProgress[e.sessionId] ??= {})[e.n] = e.progress!;
          await refreshStatus();
        }
      case BetaPartState.done:
        _partProgress[e.sessionId]?.remove(e.n);
        var all = false;
        await _update(e.sessionId, (j) {
          j.done[e.n] = e.etag!;
          all = j.parts > 0 && j.done.length >= j.parts;
        });
        // Every part in: ask the server to check and complete.
        if (all) kick();
      case BetaPartState.failed:
        _partProgress[e.sessionId]?.remove(e.n);
        await transfer.cancel(e.sessionId);
        await _update(e.sessionId, (j) {
          j
            ..state = BetaJobState.error
            ..lastError = e.error ?? 'network';
        });
      case BetaPartState.canceled:
        _partProgress[e.sessionId]?.remove(e.n);
        await refreshStatus();
    }
  }

  Future<void> _update(String id, void Function(BetaUploadJob) f) async {
    final jobs = await store.load();
    final i = jobs.indexWhere((j) => j.sessionId == id);
    if (i >= 0) {
      f(jobs[i]);
      await store.save(jobs);
    }
    await refreshStatus();
  }

  Future<void> _drain() async {
    try {
      final jobs = await store.load();
      // Sent videos stay listed until the server has deleted them.
      final cutoff =
          DateTime.now().subtract(const Duration(days: BetaClip.retentionDays));
      jobs.removeWhere((j) =>
          j.state == BetaJobState.sent &&
          (j.sentAt?.isBefore(cutoff) ?? false));
      await store.save(jobs);
      if (!signedIn()) return;
      final allowed =
          await conditions.ok(wifiAndCharging: await store.wifiAndCharging());
      for (final job in jobs) {
        if (job.state == BetaJobState.sent || job.state == BetaJobState.error) {
          continue;
        }
        // Parts already handed to the OS keep going whatever the charger
        // says; new parts wait for the conditions.
        if (!allowed && job.state == BetaJobState.waiting) continue;
        final outcome = await _sync(job, enqueueMore: allowed);
        if (outcome == 'storage_full' || outcome == 'daily_limit') {
          job
            ..state = BetaJobState.error
            ..lastError = outcome;
        } else if (outcome != null) {
          job.lastError = outcome; // network: try again on the next kick.
        }
        await _persist(job);
      }
    } catch (e) {
      debugPrint('beta upload: $e');
    } finally {
      await refreshStatus();
    }
  }

  /// One pass for [job]: asks the server which parts R2 has (the source of
  /// truth), hands the missing ones to the OS, and completes the upload
  /// when nothing is missing. Null when fine, else an error code.
  Future<String?> _sync(BetaUploadJob job, {required bool enqueueMore}) async {
    final file = File(job.path);
    if (!await file.exists()) {
      job
        ..state = BetaJobState.error
        ..lastError = 'file_missing';
      return null;
    }
    try {
      final active = await transfer.active();
      final wifiOnly = await store.wifiAndCharging();
      final missing = <int>{};
      var after = 0;
      Map<String, Object?> r;
      if (!job.started) {
        if (!enqueueMore) return null;
        r = await api.call({
          'action': 'start',
          'session_id': job.sessionId,
          'bytes': job.bytes,
          'exercise_id': job.exerciseId,
          'sidecar': job.sidecar,
        });
        job
          ..started = true
          ..state = BetaJobState.uploading;
        await _persist(job);
      } else {
        r = await api.call({'action': 'resume', 'session_id': job.sessionId});
      }
      while (true) {
        await store.setNearlyFull(r['storage_nearly_full'] == true);
        job.partSize = (r['part_size'] as num).toInt();
        for (final d in (r['done'] as List? ?? const [])) {
          if (d is Map) job.done[(d['n'] as num).toInt()] = '${d['etag']}';
        }
        for (final p in (r['parts'] as List? ?? const [])) {
          if (p is! Map) continue;
          final n = (p['n'] as num).toInt();
          after = n;
          missing.add(n);
          job.done.remove(n); // R2 does not have it after all.
          final id = betaPartId(job.sessionId, n);
          if (active.contains(id) || !enqueueMore) continue;
          await transfer.enqueue(BetaPartTask(
            sessionId: job.sessionId,
            n: n,
            url: p['url'] as String,
            path: job.path,
            offset: (n - 1) * job.partSize,
            size: (p['size'] as num).toInt(),
            wifiOnly: wifiOnly,
          ));
        }
        if (r['more'] != true) break;
        r = await api.call({
          'action': 'resume',
          'session_id': job.sessionId,
          'after_part': after,
        });
      }
      if (missing.isNotEmpty) {
        job.state = BetaJobState.uploading;
        return null;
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
      // The server confirmed every part: only now is the local copy gone.
      await _deleteQuietly(job.path);
      _partProgress.remove(job.sessionId);
      job
        ..state = BetaJobState.sent
        ..sentAt = DateTime.now()
        ..lastError = null;
      return null;
    } on BackendException catch (e) {
      if (e.code == 'not_found') {
        // The server dropped it (expired reservation): start over.
        job
          ..started = false
          ..state = BetaJobState.waiting
          ..done.clear();
      }
      if (e.code == 'storage_full') await store.setNearlyFull(true);
      return e.code;
    } catch (e) {
      debugPrint('beta upload sync: $e');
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

  /// Error → try again from the parts R2 is missing.
  Future<void> retry(String sessionId) async {
    await _update(sessionId, (j) {
      j
        ..state = j.started ? BetaJobState.uploading : BetaJobState.waiting
        ..lastError = null;
    });
    kick();
  }

  /// Stops a waiting or running upload and forgets it: background parts,
  /// the server copy and the local file.
  Future<bool> cancel(String sessionId) => _drop(sessionId);

  /// Removes a sent video from the server (and the list).
  Future<bool> delete(String sessionId) => _drop(sessionId);

  Future<bool> _drop(String sessionId) async {
    await transfer.cancel(sessionId);
    final jobs = await store.load();
    final job = jobs.where((j) => j.sessionId == sessionId).firstOrNull;
    if (job == null) return true;
    if (job.started) {
      try {
        await api.call({'action': 'abort', 'session_id': sessionId});
      } on BackendException catch (e) {
        if (e.code != 'not_found') return false;
      } catch (_) {
        return false;
      }
    }
    await _deleteQuietly(job.path);
    _partProgress.remove(sessionId);
    jobs.removeWhere((j) => j.sessionId == sessionId);
    await store.save(jobs);
    await refreshStatus();
    return true;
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
      await transfer.cancel(j.sessionId);
      await _deleteQuietly(j.path);
    }
    _partProgress.clear();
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
