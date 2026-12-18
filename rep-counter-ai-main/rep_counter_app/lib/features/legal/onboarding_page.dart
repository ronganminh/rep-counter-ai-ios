import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../onboarding/application/activation_timer.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../../widgets/product_ui.dart';
import '../onboarding/presentation/onboarding_art.dart';
import 'legal_page.dart';
import '../../core/i18n/l10n.dart';

class OnboardingPage extends StatefulWidget {
  const OnboardingPage(
      {super.key, required this.onDone, this.onStartFirstPushUp});
  final VoidCallback onDone;

  /// ON-01 B: the last page's main button. Saves onboarding, then opens the
  /// push-up camera for a free workout (no Home, Train sheet or goal screen).
  /// Without it the main button behaves like [onDone].
  final VoidCallback? onStartFirstPushUp;
  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _controller = PageController();
  int _page = 0;
  bool _saving = false;
  Future<void> _finish({bool startPushUp = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool('onboarding_v1', true)) {
        throw StateError('Could not save');
      }
      ActivationTimer.instance.mark(ActivationMark.onboardingDone);
      if (!mounted) return;
      final start = widget.onStartFirstPushUp;
      startPushUp && start != null ? start() : widget.onDone();
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(context.l10n.legacyOnboardingPageCouldNotSavePlease)));
      }
    }
  }

  void _skipToLast() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(2);
    } else {
      _controller.animateToPage(2,
          duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
          body: SafeArea(
              child: Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 12, 4),
            child: Row(children: [
              const Expanded(child: RepCoachWordmark()),
              if (_page < 2)
                TextButton(
                    // ON-01 B: Skip goes to the last page, where the first
                    // push-up is one tap away (and "Explore the app" too).
                    onPressed: _saving ? null : _skipToLast,
                    child: Text(context.l10n.legacyOnboardingPageSkip,
                        style: const TextStyle(color: AppColors.text2))),
              if (_page == 2) const SizedBox(height: 48),
            ])),
        Expanded(
            child: PageView(
                controller: _controller,
                onPageChanged: (value) => setState(() => _page = value),
                children: [
              _IntroPage(
                  art: Column(children: [
                    Text('12',
                        textScaler: TextScaler.noScaling,
                        style: AppTypography.hero
                            .copyWith(fontSize: 168, color: AppColors.accent)),
                    const SizedBox(height: 12),
                    Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(30)),
                        child: Text(
                            context.l10n.legacyOnboardingPageLiveRepCounting,
                            style: const TextStyle(
                                fontSize: 13, color: AppColors.text2))),
                    const Expanded(child: OnboardingArt()),
                  ]),
                  title: context.tr('Điện thoại đếm rep.\nAI chấm và nhận xét.',
                      'Your phone counts.\nAI coaches.'),
                  // QA-09 / BR-02 (DN-2 = B): what the camera counts today.
                  body: Text(context.l10n.onboardingCameraCountsBody,
                      style: AppTypography.body16
                          .copyWith(color: AppColors.text2))),
              _IntroPage(
                  art: Container(
                      decoration: BoxDecoration(
                          color: AppColors.surface,
                          border: Border.all(color: AppColors.border),
                          borderRadius: BorderRadius.circular(16)),
                      child: Stack(children: [
                        const Positioned.fill(child: OnboardingArt(side: true)),
                        Positioned(
                            top: 14,
                            left: 14,
                            right: 14,
                            child: Text(
                                context.l10n.legacyOnboardingPageSideView,
                                style: AppTypography.caption12
                                    .copyWith(color: AppColors.text2))),
                        Positioned(
                            left: 12,
                            top: 100,
                            right: 12,
                            child: Text(
                                context.l10n
                                    .legacyOnboardingPageFrontCameraPortrait,
                                style: const TextStyle(
                                    fontSize: 12, color: AppColors.accent))),
                        const Positioned(
                            bottom: 8,
                            left: 40,
                            child: Text('~1–1.5 m',
                                style: TextStyle(fontSize: 12))),
                      ])),
                  title: context.l10n.legacyOnboardingPagePlacePhoneFrontFront,
                  titleSize: 34,
                  body: Column(children: [
                    _Tip(LucideIcons.smartphone,
                        context.l10n.legacyOnboardingPagePhoneUprightAboutM),
                    _Tip(LucideIcons.userRound,
                        context.l10n.legacyOnboardingPageKeepShouldersArmsHips),
                    _Tip(
                        LucideIcons.sun,
                        context.l10n
                            .legacyOnboardingPageGoodLightingClearBackground),
                  ])),
              _IntroPage(
                  art: const PrivacyArt(),
                  title: context.tr('Bạn kiểm soát\ndữ liệu của mình.',
                      'Your data.\nYour control.'),
                  body: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Card(
                            child: Column(children: [
                          _Tip(
                              LucideIcons.videoOff,
                              context.l10n
                                  .legacyOnboardingPageCameraImagesProcessedDevice,
                              privacy: true),
                          const Divider(),
                          _Tip(
                              LucideIcons.wifiOff,
                              context.l10n
                                  .legacyOnboardingPageCountRepsWithoutInternet,
                              privacy: true),
                          const Divider(),
                          _Tip(
                              LucideIcons.sparkles,
                              context.l10n
                                  .legacyOnboardingPageAiReceivesWorkoutStatistics,
                              privacy: true),
                        ])),
                        const SizedBox(height: 8),
                        Text(
                            context.l10n
                                .legacyOnboardingPageExerciseWithinLimitsStop,
                            style: const TextStyle(
                                color: AppColors.text3, fontSize: 12)),
                        Wrap(alignment: WrapAlignment.center, children: [
                          for (final kind in LegalKind.values)
                            TextButton(
                                onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                        builder: (_) => LegalPage(kind: kind))),
                                child: Text(kind == LegalKind.privacy
                                    ? context.l10n.legacyOnboardingPagePrivacy
                                    : context.l10n.legacyOnboardingPageTerms)),
                        ]),
                      ])),
            ])),
        Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
            child: Column(children: [
              Semantics(
                  label: context.tr(
                      'Trang ${_page + 1} trên 3', 'Page ${_page + 1} of 3'),
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(
                          3,
                          (i) => AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              height: 8,
                              width: i == _page ? 24 : 8,
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              decoration: BoxDecoration(
                                  color: i == _page
                                      ? AppColors.accent
                                      : AppColors.track,
                                  borderRadius: BorderRadius.circular(8)))))),
              const SizedBox(height: 24),
              FilledButton(
                  onPressed: _saving
                      ? null
                      : () {
                          if (_page == 2) {
                            _finish(startPushUp: true);
                          } else {
                            _controller.nextPage(
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : const Duration(milliseconds: 280),
                                curve: Curves.easeOut);
                          }
                        },
                  key: const Key('onboarding-primary'),
                  child: Text(_page == 2
                      ? context.l10n.onboardingStartFirstPushUp
                      : context.l10n.commonContinue)),
              if (_page == 2)
                TextButton(
                    key: const Key('onboarding-explore'),
                    onPressed: _saving ? null : _finish,
                    child: Text(context.l10n.onboardingExploreApp)),
            ])),
      ])));
}

class _IntroPage extends StatelessWidget {
  const _IntroPage(
      {required this.art,
      required this.title,
      required this.body,
      this.titleSize = 40});
  final Widget art, body;
  final String title;
  final double titleSize;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      SizedBox(
                          height: (box.maxHeight * .60).clamp(260, 410),
                          child: ExcludeSemantics(child: art)),
                      Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(title,
                                    style: AppTypography.display40
                                        .copyWith(fontSize: titleSize)),
                                const SizedBox(height: 12),
                                body,
                              ])),
                    ])),
          ));
}

class _Tip extends StatelessWidget {
  const _Tip(this.icon, this.text, {this.privacy = false});
  final IconData icon;
  final String text;
  final bool privacy;
  @override
  Widget build(BuildContext context) => Padding(
      padding: EdgeInsets.symmetric(
          horizontal: privacy ? 16 : 0, vertical: privacy ? 14 : 6),
      child: Row(children: [
        Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12)),
            child: Icon(icon,
                size: 22,
                color: privacy && icon != LucideIcons.sparkles
                    ? AppColors.success
                    : AppColors.accent)),
        const SizedBox(width: 12),
        Expanded(
            child:
                Text(text, style: const TextStyle(fontSize: 15, height: 1.4))),
      ]));
}
