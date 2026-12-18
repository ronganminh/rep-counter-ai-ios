import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/core/i18n/locale_controller.dart';
import 'package:rep_counter_app/features/legal/onboarding_page.dart';
import 'package:rep_counter_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/l10n.dart';

/// QA-09 / BR-02: the first onboarding page says what the camera counts
/// today (DN-2, L-D58: push-ups only in 2.0) and promises nothing that is not in the app.

const _expected = {
  AppLanguage.en: 'Push-ups are counted by your camera. '
      'Log other exercises by hand.',
  AppLanguage.vi: 'Hít đất được camera đếm giúp bạn. '
      'Các bài khác bạn tự ghi lại.',
};

void main() {
  for (final lang in AppLanguage.values) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('page 1 makes no promises (${lang.code} ${scale}x)',
          (tester) async {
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
            home: OnboardingPage(onDone: () {}),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(_expected[lang]!), findsOneWidget);
        final shown = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => (t.data ?? '').toLowerCase())
            .join('\n');
        for (final word in [
          'coming',
          'sắp có',
          'squat',
          'gập bụng',
          'curl',
          'cuốn tạ'
        ]) {
          expect(shown, isNot(contains(word)), reason: word);
        }
      });
    }
  }
}
