import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/backend/backend_rpc.dart';
import 'package:rep_counter_app/core/config/build_info.dart';
import 'package:rep_counter_app/core/config/feature_flags.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/core/i18n/locale_controller.dart';
import 'package:rep_counter_app/features/beta/beta_clip.dart';
import 'package:rep_counter_app/features/beta/beta_clip_ui.dart';
import 'package:rep_counter_app/features/beta/beta_upload.dart';
import 'package:rep_counter_app/features/workout/application/workout_ui_state.dart';
import 'package:rep_counter_app/features/workout/data/workout_record.dart';
import 'package:rep_counter_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/l10n.dart';

final _contract = jsonDecode(
        File('../../supabase/contracts/beta_sessions.json').readAsStringSync())
    as Map<String, dynamic>;

class _Clock {
  DateTime now = DateTime(2026, 12, 20, 9);
  DateTime call() => now;
  void advance(Duration d) => now = now.add(d);
}

class _Camera implements BetaClipCamera {
  _Camera(this.dir);
  final Directory dir;
  final calls = <String>[];
  bool _recording = false;
  void Function(CameraImage)? streamTo;

  @override
  bool get isRecording => _recording;

  @override
  Future<void> startRecording(void Function(CameraImage) onFrame) async {
    calls.add('start');
    _recording = true;
    streamTo = onFrame;
  }

  @override
  Future<String> stopRecording() async {
    calls.add('stop');
    _recording = false;
    final f = File('${dir.path}/raw_${calls.length}.mp4');
    await f.writeAsBytes(List.filled(1000, 1));
    return f.path;
  }

  @override
  Future<void> resumeStream(void Function(CameraImage) onFrame) async {
    calls.add('resume');
    streamTo = onFrame;
  }
}

WorkoutRecord _rec() => WorkoutRecord(
      id: 'w1',
      exerciseId: 'squat',
      exerciseName: 'squat',
      startedAt: DateTime(2026, 12, 20, 9),
      durationSeconds: 60,
      reps: 12,
      sets: 1,
      targetReps: null,
      poseFrames: 0,
      readyFrames: 0,
      lostFrames: 0,
    );

BetaClipFile _clip(String path, {bool fpsDrop = false}) => BetaClipFile(
      id: newClipId(),
      path: path,
      exerciseId: 'squat',
      duration: const Duration(minutes: 7, seconds: 10),
      quality: BetaClipQuality.fhd,
      fpsBaseline: 28.04,
      fpsDuring: 27.51,
      fpsDrop: fpsDrop,
    );

// ---------------------------------------------------------------- fakes

class _Api implements BetaUploadApi {
  _Api({this.partSize = 4, this.batch = 100});
  final int partSize, batch;
  final calls = <Map<String, Object?>>[];
  final have = <int, String>{}; // what "R2" holds
  int bytes = 0;
  bool nearlyFull = false;
  BackendException? failStart;

  Map<String, Object?> _parts() {
    final n = (bytes + partSize - 1) ~/ partSize;
    final missing = [
      for (var i = 1; i <= n; i++)
        if (!have.containsKey(i)) i
    ];
    return {
      'upload_id': 'up1',
      'part_size': partSize,
      'parts': [
        for (final i in missing.take(batch))
          {
            'n': i,
            'size': i < n ? partSize : bytes - partSize * (n - 1),
            'url': 'https://r2.test/p$i',
          },
      ],
      'done': [
        for (final e in have.entries) {'n': e.key, 'etag': e.value},
      ],
      'more': missing.length > batch,
      'storage_nearly_full': nearlyFull,
      'expires_in': 21600,
    };
  }

  @override
  Future<Map<String, Object?>> call(Map<String, Object?> body) async {
    calls.add(body);
    switch (body['action']) {
      case 'start':
        if (failStart case final BackendException e) throw e;
        bytes = body['bytes']! as int;
        have.clear();
        return _parts();
      case 'resume':
        return _parts();
      case 'complete':
        return {'ok': true, 'bytes': bytes};
      case 'delete_all':
        return {'deleted': 2};
    }
    throw const BackendException('invalid_request');
  }
}

class _Conditions implements BetaUploadConditions {
  bool allowed = true;
  bool? lastWifiCharging;
  @override
  Future<bool> ok({required bool wifiAndCharging}) async {
    lastWifiCharging = wifiAndCharging;
    return allowed;
  }

  @override
  Stream<void> get changes => const Stream.empty();
}

void main() {
  late Directory tmp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('beta_clip_test');
  });
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('store build: video upload is off', () {
    expect(FeatureFlags.enableBetaClipUpload, isFalse);
    expect(BetaClip.enabled, isFalse);
    expect(BetaUploader.instance, isNull);
  }, skip: FeatureFlags.enableBetaClipUpload);

  test('limits match the contract', () {
    final l = _contract['limits'] as Map<String, dynamic>;
    expect(BetaClip.maxPerDay, l['sessions_per_user_per_day']);
    expect(BetaClipQuality.fhd.videoBitrate, 4000000);
    expect(BetaClipQuality.fhd.preset, ResolutionPreset.veryHigh);
    expect(BetaClipQuality.hd.preset, ResolutionPreset.high);
    expect(BetaClip.minFreeBytes, 2 * 1024 * 1024 * 1024);
    expect(newClipId(), matches(RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });

  test('median frame rate ignores empty samples', () {
    expect(medianFps([]), isNull);
    expect(medianFps([0, 0]), isNull);
    expect(medianFps([30, 10, 20]), 20);
    expect(medianFps([30, 10, 20, 0, 40]), 25);
  });

  group('recorder', () {
    late _Clock clock;
    late ValueNotifier<WorkoutUiPhase> phase;
    late _Camera cam;
    late List<CameraImage?> frames;
    late bool takes;

    BetaClipRecorder recorder({bool allowed = true, int? free}) =>
        BetaClipRecorder(
          exerciseId: 'squat',
          workout: phase,
          phase: () => phase.value,
          camera: () => cam,
          onFrame: frames.add,
          takesFrame: () => takes,
          allowed: Future.value(allowed),
          freeBytes: (_) async => free ?? 50 * 1024 * 1024 * 1024,
          clock: clock.call,
          dir: () async => tmp,
        );

    /// [fps] counted frames for [d] of an active set.
    void set(BetaClipRecorder r, double fps,
        {Duration d = const Duration(seconds: 4)}) {
      phase.value = WorkoutUiPhase.active;
      final step = Duration(microseconds: (1e6 / fps).round());
      for (var t = Duration.zero; t < d; t += step) {
        r.frame(_FakeImage());
        clock.advance(step);
      }
    }

    setUp(() {
      clock = _Clock();
      phase = ValueNotifier(WorkoutUiPhase.positioning);
      cam = _Camera(tmp);
      frames = [];
      takes = true;
    });

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 60));

    test('no consent: keeps medium, never records, learns the usual rate',
        () async {
      final r = recorder(allowed: false);
      expect(await r.quality, isNull);
      phase.value = WorkoutUiPhase.countdown;
      set(r, 30);
      phase.value = WorkoutUiPhase.resting;
      set(r, 30);
      phase.value = WorkoutUiPhase.done;
      await settle();
      expect(cam.calls, isEmpty);
      expect(r.takeClip(), isNull);
      expect(await const BetaClipDevicePrefs().baseline(), closeTo(30, 1));
      r.dispose();
    });

    test('frames the counter drops are not counted, all are passed on', () {
      final r = recorder(allowed: false);
      takes = false;
      r.frame(_FakeImage());
      r.frame(_FakeImage());
      expect(frames, hasLength(2));
      expect(r.meter.over(const Duration(seconds: 1)), 0);
      r.dispose();
    });

    test('records the whole workout through rests, frames unchanged',
        () async {
      await const BetaClipDevicePrefs().addBaseline(30);
      final r = recorder();
      expect(await r.quality, BetaClipQuality.fhd);
      phase.value = WorkoutUiPhase.countdown;
      await settle();
      expect(cam.calls, ['start']);
      cam.streamTo!(_FakeImage());
      expect(frames, hasLength(1));
      set(r, 29);
      phase.value = WorkoutUiPhase.resting;
      await settle();
      expect(cam.calls, ['start'], reason: 'rest does not stop it');
      set(r, 29);
      clock.advance(const Duration(minutes: 5));
      phase.value = WorkoutUiPhase.ending;
      await settle();
      expect(cam.calls, ['start', 'stop']);
      final clip = r.takeClip()!;
      expect(clip.path, '${tmp.path}/${clip.id}.mp4');
      expect(File(clip.path).existsSync(), isTrue);
      expect(clip.quality, BetaClipQuality.fhd);
      expect(clip.fpsDrop, isFalse);
      expect(clip.duration, greaterThan(const Duration(minutes: 5)));
      expect(await const BetaClipDevicePrefs().quality(), BetaClipQuality.fhd);
      r.dispose();
      expect(File(clip.path).existsSync(), isTrue, reason: 'handed over');
    });

    test('counting more than 10 % slower: flagged, next time 720p', () async {
      await const BetaClipDevicePrefs().addBaseline(30);
      final r = recorder();
      await r.quality;
      phase.value = WorkoutUiPhase.countdown;
      await settle();
      set(r, 24);
      phase.value = WorkoutUiPhase.done;
      await settle();
      final clip = r.takeClip()!;
      expect(clip.fpsDrop, isTrue);
      expect(clip.fpsDuring, closeTo(24, 1));
      expect(await const BetaClipDevicePrefs().quality(), BetaClipQuality.hd);
      final next = recorder();
      expect(await next.quality, BetaClipQuality.hd);
      r.dispose();
      next.dispose();
    });

    test('less than 2 GB free: no recording, says why', () async {
      final r = recorder(free: 1024 * 1024 * 1024);
      expect(await r.quality, isNull);
      expect(r.skipped, BetaClipSkip.lowDisk);
      phase.value = WorkoutUiPhase.countdown;
      await settle();
      expect(cam.calls, isEmpty);
      r.dispose();
    });

    test('released camera keeps the video; dispose deletes an unclaimed one',
        () async {
      final r = recorder();
      await r.quality;
      phase.value = WorkoutUiPhase.countdown;
      await settle();
      await r.beforeRelease(cam);
      expect(cam.calls, ['start', 'stop']);
      expect(tmp.listSync(), hasLength(1));
      r.dispose();
      await settle();
      expect(tmp.listSync(), isEmpty);
    });
  });

  group('upload queue', () {
    late _Api api;
    late _Conditions cond;
    late Directory queueDir;
    late List<(String, int, int)> puts;
    var failPart = 0;

    BetaUploader uploader({bool signedIn = true}) => BetaUploader(
          api: api,
          signedIn: () => signedIn,
          conditions: cond,
          dir: () async => queueDir,
          put: (url, file, offset, size) async {
            if (failPart > 0 && url.endsWith('p$failPart')) {
              failPart = 0;
              throw const SocketException('lost');
            }
            final bytes =
                (await file.readAsBytes()).sublist(offset, offset + size);
            puts.add((url, offset, bytes.length));
            final n = int.parse(url.split('/p').last);
            api.have[n] = '"e$n"';
            return '"e$n"';
          },
        );

    Future<BetaClipFile> recorded(int bytes) async {
      final f = File('${tmp.path}/raw_${newClipId()}.mp4')
        ..writeAsBytesSync(List.generate(bytes, (i) => i % 251));
      return _clip(f.path);
    }

    setUp(() async {
      api = _Api();
      cond = _Conditions();
      queueDir = await Directory('${tmp.path}/queue').create();
      puts = [];
      failPart = 0;
    });

    test('queues with the counts, uploads every part, completes, cleans up',
        () async {
      final u = uploader();
      final clip = await recorded(10);
      final r = await u.enqueue(clip,
          record: _rec(), userReps: 11, cameraAngle: 'front');
      expect(r, BetaQueueResult.queued);
      expect(File(clip.path).existsSync(), isFalse, reason: 'moved');
      await u.idle();
      final start = api.calls.first;
      expect(start['action'], 'start');
      expect(start['bytes'], 10);
      final side = start['sidecar']! as Map<String, Object?>;
      expect(side['app_reps'], 12);
      expect(side['user_reps'], 11);
      expect(side['camera_angle'], 'front');
      expect(side['resolution'], '1080p');
      expect(side['fps_baseline'], 28.0);
      expect(side['fps_during'], 27.5);
      expect(
          side.keys.toSet(),
          {...(_contract['sidecar_fields'] as List).cast<String>(),
            'stopped_low_disk'});
      expect(puts.map((p) => (p.$2, p.$3)), [(0, 4), (4, 4), (8, 2)]);
      expect(api.calls.last, {
        'action': 'complete',
        'session_id': clip.id,
        'parts': [
          {'n': 1, 'etag': '"e1"'},
          {'n': 2, 'etag': '"e2"'},
          {'n': 3, 'etag': '"e3"'},
        ],
      });
      expect(await const BetaUploadStore().load(), isEmpty);
      expect(queueDir.listSync(), isEmpty);
      expect(u.status.value.pending, 0);
    });

    test('waits for Wi-Fi and charging (tester can turn it off)', () async {
      cond.allowed = false;
      final u = uploader();
      await u.enqueue(await recorded(5), record: _rec(), userReps: 12);
      await u.idle();
      expect(api.calls, isEmpty);
      expect(cond.lastWifiCharging, isTrue);
      expect(u.status.value.pending, 1);
      await const BetaUploadStore().setWifiAndCharging(false);
      cond.allowed = true;
      u.kick();
      await u.idle();
      expect(cond.lastWifiCharging, isFalse);
      expect(u.status.value.pending, 0);
    });

    test('a lost part resumes with the parts R2 already has', () async {
      failPart = 2;
      final u = uploader();
      await u.enqueue(await recorded(10), record: _rec(), userReps: 12);
      await u.idle();
      expect(u.status.value.pending, 1);
      expect(u.status.value.lastError, 'network');
      // Restart: a new uploader reads the stored queue.
      final again = uploader();
      again.kick();
      await again.idle();
      expect(api.calls.where((c) => c['action'] == 'resume'), hasLength(1));
      expect(puts.map((p) => p.$1),
          ['https://r2.test/p1', 'https://r2.test/p2', 'https://r2.test/p3']);
      expect(api.calls.last['action'], 'complete');
      expect(await const BetaUploadStore().load(), isEmpty);
    });

    test('long workouts come in batches of URLs', () async {
      api = _Api(partSize: 2, batch: 2);
      final u = uploader();
      await u.enqueue(await recorded(9), record: _rec(), userReps: 12);
      await u.idle();
      expect(puts, hasLength(5));
      expect(api.calls.where((c) => c['action'] == 'resume'), hasLength(2));
      expect(api.calls.last['action'], 'complete');
    });

    test('storage nearly full and full are shown, the video waits', () async {
      api.nearlyFull = true;
      final u = uploader();
      await u.enqueue(await recorded(3), record: _rec(), userReps: 12);
      await u.idle();
      expect(await const BetaUploadStore().nearlyFull(), isTrue);
      api.failStart = const BackendException('storage_full', status: 507);
      await u.enqueue(await recorded(3), record: _rec(), userReps: 12);
      await u.idle();
      expect(u.status.value.full, isTrue);
      expect(u.status.value.pending, 1);
    });

    test('not signed in: nothing queued; delete all clears server and phone',
        () async {
      expect(
          await uploader(signedIn: false)
              .enqueue(await recorded(3), record: _rec(), userReps: 1),
          BetaQueueResult.notSignedIn);
      cond.allowed = false;
      final u = uploader();
      await u.enqueue(await recorded(3), record: _rec(), userReps: 12);
      await u.idle();
      expect(queueDir.listSync(), hasLength(1));
      expect(await u.deleteAll(), isTrue);
      expect(api.calls.last, {'action': 'delete_all'});
      expect(queueDir.listSync(), isEmpty);
      expect(await const BetaUploadStore().load(), isEmpty);
    });
  });

  test('sidecar holds no account data', () async {
    final s = await betaSidecar(_clip('/x.mp4'),
        record: _rec(),
        userReps: 10,
        buildInfo: () async =>
            const BuildInfo(version: '2.0.0', buildNumber: '22'),
        deviceModel: () async => 'iPhone15,2');
    expect(s['app_version'], '2.0.0+22');
    expect(s['device_model'], 'iPhone15,2');
    expect(jsonEncode(s), isNot(matches(RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+'))));
  });

  group('screens', () {
    Widget app(Widget child, AppLanguage lang, {double scale = 1}) =>
        LocaleScope(
          controller: LocaleController(lang),
          child: MaterialApp(
            theme: RepCoachTheme.dark(),
            locale: Locale(lang.code),
            supportedLocales: testSupportedLocales,
            localizationsDelegates: testLocalizationsDelegates,
            builder: (context, c) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: c!),
            home: Scaffold(body: ListView(children: [child])),
          ),
        );

    for (final lang in AppLanguage.values) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('consent ${lang.code} x$scale: equal buttons, both answers',
            (t) async {
          for (final (key, want) in [
            ('beta-clip-decline', BetaClipConsentState.declined),
            ('beta-clip-accept', BetaClipConsentState.accepted),
          ]) {
            await t.pumpWidget(app(const SizedBox(), lang, scale: scale));
            t.state<NavigatorState>(find.byType(Navigator)).push(
                MaterialPageRoute<void>(
                    builder: (_) => const BetaClipConsentPage()));
            await t.pumpAndSettle();
            final a = find.byKey(const Key('beta-clip-accept'));
            final d = find.byKey(const Key('beta-clip-decline'));
            await t.scrollUntilVisible(d, 200,
                scrollable: find.byType(Scrollable).last);
            expect(t.getSize(a), t.getSize(d));
            await t.tap(find.byKey(Key(key)));
            await t.pumpAndSettle();
            expect(await const BetaClipConsent().read(), want);
            expect(t.takeException(), isNull);
          }
        });
      }
    }

    testWidgets('consent text: whole workout, face, 30 days (EN)', (t) async {
      await t.pumpWidget(app(const SizedBox(), AppLanguage.en));
      t.state<NavigatorState>(find.byType(Navigator)).push(
          MaterialPageRoute<void>(builder: (_) => const BetaClipConsentPage()));
      await t.pumpAndSettle();
      expect(find.textContaining('whole workout'), findsOneWidget);
      expect(find.textContaining('your face'), findsOneWidget);
      expect(find.textContaining('deleted after 30 days'), findsOneWidget);
      expect(find.textContaining('Only the RepCoach development team'),
          findsOneWidget);
    });

    testWidgets('result: offer only before an answer', (t) async {
      await t.pumpWidget(app(BetaClipResultCard(record: _rec()), AppLanguage.en));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('beta-clip-offer')), findsOneWidget);
      await const BetaClipConsent().write(BetaClipConsentState.declined);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(BetaClipResultCard(record: _rec()), AppLanguage.en));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('beta-clip-offer')), findsNothing);
    });

    testWidgets('result: low disk note (VI)', (t) async {
      await t.pumpWidget(app(
          BetaClipResultCard(record: _rec(), skipped: BetaClipSkip.lowDisk),
          AppLanguage.vi));
      await t.pumpAndSettle();
      expect(find.text('Không quay: điện thoại còn dưới 2 GB trống.'),
          findsOneWidget);
    });

    testWidgets('result: queue with counts; nearly full and fps notes',
        (t) async {
      late BetaClipFile c;
      await t.runAsync(() async {
        await const BetaUploadStore().setNearlyFull(true);
        final f = File('${tmp.path}/x.mp4')..writeAsBytesSync([1, 2, 3]);
        c = _clip(f.path, fpsDrop: true);
      });
      final queued = <(int, String?)>[];
      await t.pumpWidget(app(
          BetaClipResultCard(
            record: _rec(),
            clip: c,
            enqueue: (clip,
                {required record, required userReps, cameraAngle}) async {
              queued.add((userReps, cameraAngle));
              return BetaQueueResult.queued;
            },
          ),
          AppLanguage.vi));
      await t.pumpAndSettle();
      expect(find.text('Gửi buổi tập này để cải thiện đếm rep'), findsOneWidget);
      expect(find.textContaining('8 phút'), findsOneWidget);
      expect(
          find.text(
              'Kho video beta đã gần đầy. Video mới có thể không tải lên được.'),
          findsOneWidget);
      expect(find.byKey(const Key('beta-clip-fps-drop')), findsOneWidget);
      await t.tap(find.byKey(const Key('beta-clip-send')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('beta-your-count')), '11');
      await t.tap(find.byKey(const Key('beta-angle-front')));
      await t.pump();
      await t.tap(find.byKey(const Key('beta-send')));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(queued, [(11, 'front')]);
      expect(find.byKey(const Key('beta-clip-send-card')), findsNothing);
    });

    testWidgets('result: leaving without sending deletes the file', (t) async {
      late File f;
      late BetaClipFile c;
      await t.runAsync(() async {
        f = File('${tmp.path}/y.mp4')..writeAsBytesSync([1]);
        c = _clip(f.path);
      });
      await t.pumpWidget(
          app(BetaClipResultCard(record: _rec(), clip: c), AppLanguage.en));
      await t.pumpWidget(const SizedBox());
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(f.existsSync(), isFalse);
    });

    testWidgets('settings: consent, Wi-Fi + charging, delete', (t) async {
      late BetaUploader u;
      final api = _Api();
      await t.runAsync(() async {
        await const BetaClipConsent().write(BetaClipConsentState.accepted);
        u = BetaUploader(
            api: api,
            signedIn: () => true,
            conditions: _Conditions()..allowed = false,
            dir: () async => tmp);
      });
      await t.pumpWidget(
          app(BetaClipSettingsSection(uploader: u), AppLanguage.vi));
      await t.pumpAndSettle();
      final sw = find.byKey(const Key('beta-clip-switch'));
      expect(t.widget<SwitchListTile>(sw).value, isTrue);
      await t.tap(sw);
      await t.pumpAndSettle();
      expect(await const BetaClipConsent().read(),
          BetaClipConsentState.declined);
      final wc = find.byKey(const Key('beta-clip-wifi-charging'));
      expect(t.widget<SwitchListTile>(wc).value, isTrue);
      await t.tap(wc);
      await t.pumpAndSettle();
      expect(await const BetaUploadStore().wifiAndCharging(), isFalse);
      await t.tap(find.byKey(const Key('beta-clip-delete')));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pumpAndSettle();
      expect(api.calls.last, {'action': 'delete_all'});
      expect(find.text('Đã xoá các video của bạn.'), findsOneWidget);
    });
  });
}

class _FakeImage implements CameraImage {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
