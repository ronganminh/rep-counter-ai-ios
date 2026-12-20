import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/backend/backend_rpc.dart';
import 'package:rep_counter_app/core/config/build_info.dart';
import 'package:rep_counter_app/core/config/feature_flags.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/core/i18n/locale_controller.dart';
import 'package:rep_counter_app/features/beta/beta_feedback.dart';
import 'package:rep_counter_app/features/workout/data/workout_record.dart';
import 'package:rep_counter_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/l10n.dart';

WorkoutRecord _rec({String exercise = 'push_up', bool manual = false}) =>
    WorkoutRecord(
      id: 'w1',
      exerciseId: exercise,
      exerciseName: exercise,
      startedAt: DateTime(2026, 12, 20, 9),
      durationSeconds: 60,
      reps: 12,
      sets: 1,
      targetReps: null,
      poseFrames: 0,
      readyFrames: 0,
      lostFrames: 0,
      manual: manual,
    );

class _Rpc implements BackendRpc {
  _Rpc({this.fail});
  final BackendException? fail;
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Future<Object?> rpc(String function, Map<String, Object?> params) async {
    calls.add((function, params));
    if (fail case final BackendException e) throw e;
    return {'id': 1};
  }

  @override
  Future<Object?> invoke(String function, Map<String, Object?> body) =>
      throw UnimplementedError();
  @override
  Future<void> upsert(String table, Map<String, Object?> row) =>
      throw UnimplementedError();
  @override
  Future<List<Map<String, Object?>>> select(
          String table, Map<String, Object> where) =>
      throw UnimplementedError();
}

final _entry = BetaFeedbackEntry(
  exerciseId: 'squat',
  appReps: 12,
  userReps: 10,
  cameraAngle: 'front',
  createdAt: DateTime.utc(2026, 12, 20, 9),
);

Future<BuildInfo?> _build() async =>
    const BuildInfo(version: '2.0.0', buildNumber: '22');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('flags (store build: ENABLE_BETA_EXERCISES off)', () {
    test('off by default: no beta badge, no "Count wrong?"', () {
      expect(FeatureFlags.enableBetaExercises, isFalse);
      for (final id in FeatureFlags.betaExerciseIds) {
        expect(FeatureFlags.isBeta(id), isFalse, reason: id);
        expect(FeatureFlags.cameraExerciseIds, isNot(contains(id)));
      }
      expect(BetaFeedback.offerFor(_rec()), isFalse);
    }, skip: FeatureFlags.enableBetaExercises);

    test('beta ids are squat, crunch (situp) and jumping jack', () {
      expect(FeatureFlags.betaExerciseIds, {'squat', 'situp', 'jumping_jack'});
    });

    test('with the flag on, only camera workouts offer "Count wrong?"', () {
      expect(BetaFeedback.offerFor(_rec()), isTrue);
      expect(BetaFeedback.offerFor(_rec(manual: true)), isFalse);
      expect(BetaFeedback.offerFor(_rec(exercise: 'lunge')), isFalse);
    }, skip: !FeatureFlags.enableBetaExercises);
  });

  group('contract', () {
    final contract = jsonDecode(
        File('../../supabase/contracts/beta_feedback.json').readAsStringSync())
        as Map<String, dynamic>;

    test('the app sends exactly the contract params', () async {
      final rpc = _Rpc();
      await BetaFeedbackApi(rpc)
          .send(_entry, appVersion: '2.0.0+22', platform: 'ios');
      final (name, params) = rpc.calls.single;
      final fn = contract['functions'][name] as Map<String, dynamic>;
      expect(params.keys.toList(), fn['params']);
      expect(params['p_exercise_id'], 'squat');
      expect(params['p_app_reps'], 12);
      expect(params['p_user_reps'], 10);
      expect(params['p_camera_angle'], 'front');
    });

    test('camera angles match the contract', () {
      expect(BetaFeedback.cameraAngles, contract['camera_angles']);
    });
  });

  group('submit', () {
    test('keeps the report on this device and sends it', () async {
      final rpc = _Rpc();
      await submitBetaFeedback(_entry,
          api: BetaFeedbackApi(rpc), buildInfo: _build);
      final kept = await BetaFeedbackStore().all();
      expect(kept.single.toJson(), _entry.toJson());
      expect(rpc.calls.single.$2['p_app_version'], '2.0.0+22');
    });

    test('signed out or offline: no error, the local copy stays', () async {
      for (final e in const [
        BackendException('28000'),
        BackendException('network'),
      ]) {
        SharedPreferences.setMockInitialValues({});
        await submitBetaFeedback(_entry,
            api: BetaFeedbackApi(_Rpc(fail: e)), buildInfo: _build);
        expect(await BetaFeedbackStore().all(), hasLength(1), reason: e.code);
      }
    });

    test('the device keeps at most the newest [limit] reports', () async {
      final store = BetaFeedbackStore(limit: 3);
      for (var i = 0; i < 5; i++) {
        await store.add(BetaFeedbackEntry(
            exerciseId: 'squat',
            appReps: i,
            userReps: i,
            createdAt: DateTime.utc(2026, 12, 20)));
      }
      expect([for (final e in await store.all()) e.appReps], [2, 3, 4]);
    });

    test('a corrupt local value reads as empty', () async {
      SharedPreferences.setMockInitialValues({BetaFeedbackStore.key: '{'});
      expect(await BetaFeedbackStore().all(), isEmpty);
    });
  });

  group('sheet', () {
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
            home: Scaffold(body: child),
          ),
        );

    for (final (lang, button, title, counted) in [
      (AppLanguage.en, 'Count wrong?', 'How many reps did you do?',
          'The app counted 12'),
      (AppLanguage.vi, 'Đếm sai?', 'Bạn tập được bao nhiêu rep?',
          'App đếm được 12'),
    ]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('${lang.code} x$scale: count, angle, send', (t) async {
          final sent = <BetaFeedbackEntry>[];
          await t.pumpWidget(app(
              BetaCountWrongButton(
                  record: _rec(exercise: 'squat'),
                  submit: (e) async => sent.add(e)),
              lang,
              scale: scale));
          expect(find.text(button), findsOneWidget);
          await t.tap(find.byKey(const Key('beta-count-wrong')));
          await t.pumpAndSettle();
          expect(find.text(title), findsOneWidget);
          expect(find.text(counted), findsOneWidget);

          FilledButton send() =>
              t.widget<FilledButton>(find.byKey(const Key('beta-send')));
          expect(send().onPressed, isNull, reason: 'no count yet');

          await t.enterText(find.byKey(const Key('beta-your-count')), '10');
          await t.ensureVisible(find.byKey(const Key('beta-angle-side')));
          await t.tap(find.byKey(const Key('beta-angle-side')));
          await t.pump();
          await t.ensureVisible(find.byKey(const Key('beta-send')));
          await t.tap(find.byKey(const Key('beta-send')));
          await t.pumpAndSettle();

          expect(sent.single.exerciseId, 'squat');
          expect(sent.single.appReps, 12);
          expect(sent.single.userReps, 10);
          expect(sent.single.cameraAngle, 'side');
          expect(find.text(title), findsNothing);
          expect(t.takeException(), isNull);
        });
      }
    }

    testWidgets('the angle is optional and can be cleared', (t) async {
      final sent = <BetaFeedbackEntry>[];
      await t.pumpWidget(app(
          BetaCountWrongButton(
              record: _rec(), submit: (e) async => sent.add(e)),
          AppLanguage.en));
      await t.tap(find.byKey(const Key('beta-count-wrong')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('beta-your-count')), '0');
      await t.tap(find.byKey(const Key('beta-angle-front')));
      await t.pump();
      await t.tap(find.byKey(const Key('beta-angle-front')));
      await t.pump();
      await t.tap(find.byKey(const Key('beta-send')));
      await t.pumpAndSettle();
      expect(sent.single.userReps, 0);
      expect(sent.single.cameraAngle, isNull);
    });
  });
}
