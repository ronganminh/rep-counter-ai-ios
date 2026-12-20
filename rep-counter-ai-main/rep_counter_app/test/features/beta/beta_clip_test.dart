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
import 'package:rep_counter_app/features/workout/application/workout_ui_state.dart';
import 'package:rep_counter_app/features/workout/data/workout_record.dart';
import 'package:rep_counter_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/l10n.dart';

final _contract = jsonDecode(
        File('../../supabase/contracts/beta_clips.json').readAsStringSync())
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

class _Backend implements BetaClipBackend {
  _Backend({this.userId = 'u1', this.failRpc});
  @override
  final String? userId;
  final BackendException? failRpc;
  final uploads = <String>[];
  final removed = <String>[];
  final rpcs = <(String, Map<String, Object?>)>[];
  bool rowsDeleted = false;

  @override
  Future<void> upload(String objectPath, File file) async =>
      uploads.add(objectPath);
  @override
  Future<void> removeFiles(List<String> objectPaths) async =>
      removed.addAll(objectPaths);
  @override
  Future<Object?> rpc(String function, Map<String, Object?> params) async {
    rpcs.add((function, params));
    if (failRpc case final BackendException e) throw e;
    return {'id': params['p_id']};
  }

  @override
  Future<List<Map<String, Object?>>> myClips() async => [
        {'storage_path': 'u1/a.mp4'},
        {'storage_path': 'u1/b.mp4'},
      ];
  @override
  Future<void> deleteMyRows() async => rowsDeleted = true;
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

Future<BuildInfo?> _build() async =>
    const BuildInfo(version: '2.0.0', buildNumber: '23');

void main() {
  late Directory tmp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('beta_clip_test');
  });
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('store build: clip upload is off', () {
    expect(FeatureFlags.enableBetaClipUpload, isFalse);
    expect(BetaClip.enabled, isFalse);
  }, skip: FeatureFlags.enableBetaClipUpload);

  test('limits match the contract', () {
    final b = _contract['bucket'] as Map<String, dynamic>;
    expect(BetaClip.bucket, b['id']);
    expect(BetaClip.maxBytes, b['file_size_limit']);
    expect(BetaClip.maxPerDay, b['daily_uploads']);
    expect(BetaClip.retentionDays, b['retention_days']);
    expect(newClipId(), matches(RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });

  test('frame rate meter', () {
    final clock = _Clock();
    final m = FrameRateMeter(clock: clock.call);
    for (var i = 0; i < 90; i++) {
      m.tick();
      clock.advance(const Duration(milliseconds: 33));
    }
    expect(m.over(const Duration(seconds: 2)), closeTo(30, 1.5));
    final from = clock.now;
    for (var i = 0; i < 20; i++) {
      clock.advance(const Duration(milliseconds: 100));
      m.tick();
    }
    expect(m.since(from), closeTo(10, 0.5));
  });

  group('recorder', () {
    late _Clock clock;
    late ValueNotifier<WorkoutUiPhase> phase;
    late _Camera cam;
    late List<CameraImage?> frames;

    BetaClipRecorder recorder({bool allowed = true}) => BetaClipRecorder(
          exerciseId: 'squat',
          workout: phase,
          phase: () => phase.value,
          camera: () => cam,
          onFrame: frames.add,
          allowed: Future.value(allowed),
          clock: clock.call,
          dir: () async => tmp,
          maxDuration: const Duration(seconds: 30),
          fpsCheckAfter: const Duration(milliseconds: 20),
        );

    void frames30(BetaClipRecorder r, Duration d) {
      for (var t = Duration.zero; t < d; t += const Duration(milliseconds: 33)) {
        r.meter.tick();
        clock.advance(const Duration(milliseconds: 33));
      }
    }

    setUp(() {
      clock = _Clock();
      phase = ValueNotifier(WorkoutUiPhase.positioning);
      cam = _Camera(tmp);
      frames = [];
    });

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 60));

    test('no consent: never records', () async {
      final r = recorder(allowed: false);
      phase.value = WorkoutUiPhase.countdown;
      phase.value = WorkoutUiPhase.active;
      await settle();
      expect(cam.calls, isEmpty);
      expect(r.takeClip(), isNull);
      r.dispose();
    });

    test('records from the countdown to the first rest, frames unchanged',
        () async {
      final r = recorder();
      frames30(r, const Duration(seconds: 3));
      phase.value = WorkoutUiPhase.countdown;
      await Future<void>.delayed(Duration.zero);
      expect(cam.calls, ['start']);
      // The recording streams through the same callback to the counter.
      cam.streamTo!(_FakeImage());
      expect(frames, hasLength(1));
      frames30(r, const Duration(seconds: 3));
      phase.value = WorkoutUiPhase.active;
      clock.advance(const Duration(seconds: 20));
      phase.value = WorkoutUiPhase.resting;
      await settle();
      expect(cam.calls, ['start', 'stop', 'resume']);
      final clip = r.takeClip()!;
      expect(clip.exerciseId, 'squat');
      expect(clip.path, '${tmp.path}/${clip.id}.mp4');
      expect(File(clip.path).existsSync(), isTrue);
      expect(clip.fpsBefore, closeTo(30, 1.5));
      expect(r.skipped, isNull);
      // One clip per workout: the second set is not recorded.
      phase.value = WorkoutUiPhase.active;
      await settle();
      expect(cam.calls, ['start', 'stop', 'resume']);
      r.dispose();
      expect(File(clip.path).existsSync(), isTrue, reason: 'handed over');
    });

    test('frame rate drops more than 10 %: stop, drop the file, keep counting',
        () async {
      final r = recorder();
      frames30(r, const Duration(seconds: 3));
      phase.value = WorkoutUiPhase.countdown;
      await Future<void>.delayed(Duration.zero);
      // 3 s at 20 fps while recording.
      for (var i = 0; i < 60; i++) {
        clock.advance(const Duration(milliseconds: 50));
        r.meter.tick();
      }
      await settle();
      expect(cam.calls, ['start', 'stop', 'resume']);
      expect(r.skipped, BetaClipSkip.fpsDrop);
      expect(r.takeClip(), isNull);
      expect(tmp.listSync(), isEmpty, reason: 'raw file deleted');
      r.dispose();
    });

    test('released camera keeps the clip; dispose deletes an unclaimed one',
        () async {
      final r = recorder();
      frames30(r, const Duration(seconds: 3));
      phase.value = WorkoutUiPhase.countdown;
      await Future<void>.delayed(Duration.zero);
      frames30(r, const Duration(seconds: 2));
      await r.beforeRelease(cam);
      expect(cam.calls, ['start', 'stop']);
      expect(tmp.listSync(), hasLength(1));
      r.dispose();
      await settle();
      expect(tmp.listSync(), isEmpty);
    });
  });

  group('send', () {
    Future<BetaClipFile> clip({int bytes = 2000}) async {
      final id = newClipId();
      final f = File('${tmp.path}/$id.mp4');
      final raf = await f.open(mode: FileMode.write);
      await raf.setPosition(bytes - 1);
      await raf.writeByte(1);
      await raf.close();
      return BetaClipFile(
          id: id,
          path: f.path,
          exerciseId: 'squat',
          duration: const Duration(seconds: 20),
          fpsBefore: 29.97,
          fpsDuring: 28.04);
    }

    test('uploads to <user>/<id>.mp4, then the contract row; file deleted',
        () async {
      final c = await clip();
      final b = _Backend();
      final r = await sendBetaClip(c,
          appReps: 12,
          userReps: 10,
          cameraAngle: 'front',
          backend: b,
          wifi: () async => true,
          buildInfo: _build);
      expect(r, BetaClipSendResult.sent);
      expect(b.uploads, ['u1/${c.id}.mp4']);
      final (name, params) = b.rpcs.single;
      final fn = _contract['functions'][name] as Map<String, dynamic>;
      expect(params.keys.toList(), fn['params']);
      expect(params['p_size_bytes'], 2000);
      expect(params['p_duration_ms'], 20000);
      expect(params['p_fps_before'], 30.0);
      expect(params['p_fps_during'], 28.0);
      expect(params['p_app_version'], '2.0.0+23');
      expect(File(c.path).existsSync(), isFalse);
    });

    test('Wi-Fi only by default', () async {
      final c = await clip();
      final b = _Backend();
      expect(
          await sendBetaClip(c,
              appReps: 1, userReps: 1, backend: b, wifi: () async => false),
          BetaClipSendResult.needsWifi);
      expect(b.uploads, isEmpty);
      expect(
          await sendBetaClip(c,
              appReps: 1,
              userReps: 1,
              allowMobileData: true,
              backend: b,
              wifi: () async => false,
              buildInfo: _build),
          BetaClipSendResult.sent);
    });

    test('over 15 MB is refused before any upload', () async {
      final c = await clip(bytes: BetaClip.maxBytes + 1);
      final b = _Backend();
      expect(
          await sendBetaClip(c,
              appReps: 1, userReps: 1, backend: b, wifi: () async => true),
          BetaClipSendResult.tooLarge);
      expect(b.uploads, isEmpty);
      expect(File(c.path).existsSync(), isTrue);
    });

    test('signed out, daily limit, failure keep the file', () async {
      final c = await clip();
      expect(
          await sendBetaClip(c,
              appReps: 1,
              userReps: 1,
              backend: _Backend(userId: null),
              wifi: () async => true),
          BetaClipSendResult.notSignedIn);
      expect(
          await sendBetaClip(c,
              appReps: 1,
              userReps: 1,
              backend: _Backend(failRpc: const BackendException('54000')),
              wifi: () async => true,
              buildInfo: _build),
          BetaClipSendResult.dailyLimit);
      expect(
          await sendBetaClip(c,
              appReps: 1,
              userReps: 1,
              backend: _Backend(failRpc: const BackendException('network')),
              wifi: () async => true,
              buildInfo: _build),
          BetaClipSendResult.failed);
      expect(File(c.path).existsSync(), isTrue);
    });

    test('delete my clips: files, then rows', () async {
      final b = _Backend();
      expect(await deleteMyBetaClips(backend: b), isTrue);
      expect(b.removed, ['u1/a.mp4', 'u1/b.mp4']);
      expect(b.rowsDeleted, isTrue);
    });
  });

  group('screens', () {
    Widget app(Widget child, AppLanguage lang,
            {double scale = 1, bool page = false}) =>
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
            home: page ? child : Scaffold(body: ListView(children: [child])),
          ),
        );

    for (final lang in AppLanguage.values) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('consent ${lang.code} x$scale: equal buttons, both answers',
            (t) async {
          await t.pumpWidget(app(const SizedBox(), lang));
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

    testWidgets('result: fps drop note', (t) async {
      await t.pumpWidget(app(
          BetaClipResultCard(record: _rec(), skipped: BetaClipSkip.fpsDrop),
          AppLanguage.vi));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('beta-clip-fps-drop')), findsOneWidget);
    });

    testWidgets('result: send with counts; mobile data asks first',
        (t) async {
      late BetaClipFile c;
      await t.runAsync(() async {
        final f = File('${tmp.path}/x.mp4')..writeAsBytesSync([1, 2, 3]);
        c = BetaClipFile(
            id: newClipId(),
            path: f.path,
            exerciseId: 'squat',
            duration: const Duration(seconds: 18),
            fpsBefore: 30,
            fpsDuring: 29);
      });
      final sent = <(int, int, String?, bool)>[];
      await t.pumpWidget(app(
          BetaClipResultCard(
            record: _rec(),
            clip: c,
            send: (clip,
                {required appReps,
                required userReps,
                cameraAngle,
                allowMobileData = false}) async {
              sent.add((appReps, userReps, cameraAngle, allowMobileData));
              return allowMobileData
                  ? BetaClipSendResult.sent
                  : BetaClipSendResult.needsWifi;
            },
          ),
          AppLanguage.en));
      await t.pumpAndSettle();
      expect(find.text('Send this clip to improve rep counting'),
          findsOneWidget);
      await t.tap(find.byKey(const Key('beta-clip-send')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('beta-your-count')), '11');
      await t.tap(find.byKey(const Key('beta-angle-front')));
      await t.pump();
      await t.tap(find.byKey(const Key('beta-send')));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.byKey(const Key('beta-clip-mobile')));
      await t.pumpAndSettle();
      expect(sent, [(12, 11, 'front', false), (12, 11, 'front', true)]);
      expect(find.text('Clip sent. Thank you!'), findsOneWidget);
      expect(find.byKey(const Key('beta-clip-send-card')), findsNothing);
    });

    testWidgets('result: leaving without sending deletes the file', (t) async {
      late File f;
      late BetaClipFile c;
      await t.runAsync(() async {
        f = File('${tmp.path}/y.mp4')..writeAsBytesSync([1]);
        c = BetaClipFile(
            id: newClipId(),
            path: f.path,
            exerciseId: 'squat',
            duration: const Duration(seconds: 5),
            fpsBefore: 30,
            fpsDuring: 30);
      });
      await t.pumpWidget(
          app(BetaClipResultCard(record: _rec(), clip: c), AppLanguage.en));
      await t.pumpWidget(const SizedBox());
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(f.existsSync(), isFalse);
    });

    testWidgets('settings: switch withdraws, delete reports', (t) async {
      await const BetaClipConsent().write(BetaClipConsentState.accepted);
      var deleted = 0;
      await t.pumpWidget(app(
          BetaClipSettingsSection(deleteAll: () async {
            deleted++;
            return true;
          }),
          AppLanguage.vi));
      await t.pumpAndSettle();
      final sw = find.byKey(const Key('beta-clip-switch'));
      expect(t.widget<SwitchListTile>(sw).value, isTrue);
      await t.tap(sw);
      await t.pumpAndSettle();
      expect(await const BetaClipConsent().read(),
          BetaClipConsentState.declined);
      await t.tap(find.byKey(const Key('beta-clip-delete')));
      await t.pumpAndSettle();
      expect(deleted, 1);
      expect(find.text('Đã xoá các clip của bạn.'), findsOneWidget);
    });
  });
}

class _FakeImage implements CameraImage {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
