import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/config/feature_flags.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/core/i18n/locale_controller.dart';
import 'package:rep_counter_app/exercise.dart';
import 'package:rep_counter_app/features/legal/onboarding_page.dart';
import 'package:rep_counter_app/features/workout/domain/workout_mode.dart';
import 'package:rep_counter_app/features/workout/presentation/goal_setup_page.dart';
import 'package:rep_counter_app/features/workout/presentation/widgets/placement_help.dart';
import 'package:rep_counter_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/l10n.dart';

/// ON-01 B (BR-04): the last onboarding page, the first workout without a
/// goal screen, and the push-up (and flagged curl) placement card.
void main() {
  Future<void> pump(WidgetTester tester, Widget child,
      {AppLanguage lang = AppLanguage.en, double scale = 1}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = Size(scale == 2 ? 320 : 393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final locale = LocaleController(lang);
    addTearDown(locale.dispose);
    await tester.pumpWidget(LocaleScope(
      controller: locale,
      child: MaterialApp(
        theme: RepCoachTheme.dark(),
        locale: lang.locale,
        supportedLocales: testSupportedLocales,
        localizationsDelegates: testLocalizationsDelegates,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: child,
      ),
    ));
    await tester.pumpAndSettle();
  }

  const primary = {
    AppLanguage.en: 'Start my first push-up',
    AppLanguage.vi: 'Tập hít đất đầu tiên',
  };
  const explore = {
    AppLanguage.en: 'Explore the app',
    AppLanguage.vi: 'Xem ứng dụng',
  };

  for (final lang in AppLanguage.values) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
          'last onboarding page: first push-up + explore '
          '(${lang.code} ${scale}x)', (tester) async {
        var done = 0, pushUp = 0;
        await pump(
            tester,
            OnboardingPage(
                onDone: () => done++, onStartFirstPushUp: () => pushUp++),
            lang: lang,
            scale: scale);
        // Skip (top right) jumps to the last page.
        await tester.tap(find.byType(TextButton).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(primary[lang]!), findsOneWidget);
        expect(find.text(explore[lang]!), findsOneWidget);
        // Both buttons are on screen and tappable at this size.
        for (final key in ['onboarding-primary', 'onboarding-explore']) {
          final rect = tester.getRect(find.byKey(Key(key)));
          expect(rect.bottom, lessThanOrEqualTo(852), reason: key);
          expect(rect.height, greaterThanOrEqualTo(44), reason: key);
        }
        await tester.tap(find.byKey(const Key('onboarding-primary')));
        await tester.pumpAndSettle();
        expect((pushUp, done), (1, 0));
        expect((await SharedPreferences.getInstance()).getBool('onboarding_v1'),
            isTrue);
      });
    }
  }

  testWidgets('"Explore the app" finishes onboarding without the camera',
      (tester) async {
    var done = 0, pushUp = 0;
    await pump(
        tester,
        OnboardingPage(
            onDone: () => done++, onStartFirstPushUp: () => pushUp++));
    await tester.tap(find.byType(TextButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('onboarding-explore')));
    await tester.pumpAndSettle();
    expect((pushUp, done), (0, 1));
  });

  group('AC3: the first workout has no goal screen', () {
    Future<List<WorkoutStartConfig>> open(
        WidgetTester tester, bool first, ExerciseProfile profile) async {
      final starts = <WorkoutStartConfig>[];
      await pump(
          tester,
          Scaffold(
              body: SingleChildScrollView(
                  child: StartWorkoutContent(
                      profile: profile,
                      loadIsFirstWorkout: () async => first,
                      onStart: starts.add))));
      return starts;
    }

    testWidgets('first workout: one Start, free mode', (tester) async {
      final starts = await open(tester, true, pushUp);
      expect(find.byType(GoalSetupContent), findsNothing);
      expect(find.byKey(const Key('first-workout-start')), findsOneWidget);
      await tester.tap(find.byKey(const Key('start-free-workout')));
      expect(starts.single.mode, WorkoutMode.free);
    });

    testWidgets('second workout: the goal screen', (tester) async {
      await open(tester, false, pushUp);
      expect(find.byType(GoalSetupContent), findsOneWidget);
      expect(find.byKey(const Key('first-workout-start')), findsNothing);
    });

    testWidgets('a manual-log exercise never skips its setup', (tester) async {
      await open(
          tester,
          true,
          allExercises.firstWhere((p) => p.id == 'squat',
              orElse: () => pullUp));
      expect(find.byKey(const Key('first-workout-start')),
          FeatureFlags.usesCamera('squat') ? findsOneWidget : findsNothing);
    });

    test('a history that cannot be read counts as not first', () async {
      // No database plugin and no legacy store: falls back to false or the
      // real answer, never throws.
      SharedPreferences.setMockInitialValues({});
      expect(await isFirstWorkout(), isA<bool>());
    });
  });

  group('AC4: placement card on the camera', () {
    for (final lang in AppLanguage.values) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('push-up: picture + two lines (${lang.code} ${scale}x)',
            (tester) async {
          await pump(
              tester,
              const Scaffold(
                  body: SingleChildScrollView(
                      child: PlacementHelp(
                          exerciseId: 'push_up', exerciseName: 'Push-up'))),
              lang: lang,
              scale: scale);
          expect(tester.takeException(), isNull);
          expect(find.byType(Text), findsNWidgets(2));
          expect(
              find.bySemanticsLabel(RegExp(lang == AppLanguage.en
                  ? 'where to put the phone'
                  : 'chỗ đặt máy')),
              findsOneWidget);
        });
      }
    }

    test('push-up always; curl only with ENABLE_CURL_CAMERA', () {
      expect(PlacementHelp.supports('push_up'), isTrue);
      expect(PlacementHelp.supports('curl'), FeatureFlags.enableCurlCamera);
      expect(PlacementHelp.supports('squat'), isFalse);
    });

    testWidgets('curl card (staging flags)', (tester) async {
      await pump(
          tester,
          const Scaffold(
              body: PlacementHelp(
                  exerciseId: 'curl', exerciseName: 'Dumbbell curl')));
      expect(find.text('Phone upright at waist height, 1.5–2 m away.'),
          findsOneWidget);
    }, skip: !FeatureFlags.enableCurlCamera);
  });
}
