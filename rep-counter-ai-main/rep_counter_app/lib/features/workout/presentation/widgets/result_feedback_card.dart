import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/i18n/locale_controller.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_typography.dart';
import '../../../../widgets/product_ui.dart';
import '../../../ai/ai_feedback_service.dart';
import '../../../ai/presentation/ai_consent.dart';
import '../../application/result_controller.dart';
import '../feedback_card.dart';

class ResultFeedbackCard extends StatelessWidget {
  const ResultFeedbackCard(
      {super.key, required this.controller, this.allowRefresh = true});
  final ResultController controller;
  final bool allowRefresh;

  Future<void> _requestWithConsent(BuildContext context) async {
    if (controller.busy) return;
    final allowed = await requestManualAiConsent(context);
    if (!allowed || !context.mounted || controller.busy) return;
    await controller.request(context.language);
  }

  @override
  Widget build(BuildContext context) {
    final c = controller, s = context.s;
    final loading = c.phase == ResultFeedbackPhase.loading;
    final unavailable = c.phase == ResultFeedbackPhase.unavailable;
    final hasError = c.phase == ResultFeedbackPhase.offline ||
        c.phase == ResultFeedbackPhase.error;
    final error = switch (c.failure) {
      AiFeedbackFailure.timeout => s.aiTimeout,
      AiFeedbackFailure.offline => s.aiOffline,
      AiFeedbackFailure.server => s.aiServerBusy,
      AiFeedbackFailure.notConfigured => s.aiNotConfigured,
      null => s.aiUnknownError,
    };
    return Container(
      key: const Key('result-feedback-card'),
      decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.accentBorder),
          boxShadow: const [
            BoxShadow(color: AppColors.accentTintSoft, spreadRadius: 4)
          ]),
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // AI1–AI4 header: source tag on the right ("AI" chip or the grey
        // quick-feedback tag).
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                  color: AppColors.accentTint,
                  borderRadius: BorderRadius.circular(10)),
              child: const Icon(LucideIcons.sparkles,
                  color: AppColors.accent, size: 18)),
          const SizedBox(width: 10),
          Expanded(
              child: Text(
                  context.tr('RepCoach AI nhận xét', 'RepCoach AI feedback'),
                  style: AppTypography.label16.copyWith(height: 1.25))),
          const SizedBox(width: 8),
          Flexible(
              child: Container(
                  key: const Key('feedback-source'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                      color: c.hasFeedback
                          ? AppColors.accentTint
                          : AppColors.surface3,
                      borderRadius: BorderRadius.circular(6)),
                  child: Text(
                      c.hasFeedback
                          ? context.tr('Nhận xét AI', 'AI feedback')
                          : context.tr('Nhận xét nhanh · trên máy',
                              'Quick feedback · on device'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: c.hasFeedback
                              ? AppColors.accent
                              : AppColors.text2)))),
        ]),
        const SizedBox(height: 16),
        if (loading) ...[
          LinearProgressIndicator(
              key: const Key('ai-loading'),
              minHeight: 3,
              borderRadius: BorderRadius.circular(999),
              backgroundColor: AppColors.surface3,
              value: MediaQuery.disableAnimationsOf(context) ? 0 : null),
          const SizedBox(height: 16),
          // AI1: skeleton of the ready card so the screen does not jump.
          if (!c.hasFeedback) ...[
            const _Skeleton(),
            const SizedBox(height: 16),
          ],
          Semantics(
              liveRegion: true,
              child: Text(
                  context.tr('AI đang đọc số liệu…',
                      'AI is reviewing your statistics…'),
                  style: AppTypography.body14
                      .copyWith(color: AppColors.textMuted))),
          const SizedBox(height: 16),
        ],
        if (hasError || unavailable) ...[
          _Notice(
              icon: c.phase == ResultFeedbackPhase.offline
                  ? LucideIcons.wifiOff
                  : LucideIcons.info,
              text: unavailable ? s.aiNotConfigured : error),
          const SizedBox(height: 16),
        ],
        // Existing feedback remains visible during refresh or network failure.
        if (c.hasFeedback)
          Text(c.record.aiFeedback!,
              key: const Key('ai-feedback-text'),
              style: AppTypography.title20.copyWith(height: 1.4))
        else if (!loading)
          FeedbackCard(record: c.record, embedded: true),
        if (c.saveFailed) ...[
          const SizedBox(height: 16),
          _Notice(
              icon: LucideIcons.info,
              text: context.tr(
                  'Đã nhận nhận xét nhưng chưa lưu được. Số liệu buổi tập vẫn còn; hãy thử lưu lại trước khi rời màn hình.',
                  'Feedback received but could not be saved. Your workout statistics are intact; retry saving before leaving.')),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              key: const Key('retry-feedback-save'),
              onPressed: c.busy ? null : c.retrySave,
              icon: const Icon(LucideIcons.save, size: 18),
              label: Text(context.tr('Thử lưu lại', 'Retry saving'))),
        ],
        if (c.saving) ...[
          const SizedBox(height: 12),
          Text(context.tr('Đang lưu nhận xét…', 'Saving feedback…'),
              style: const TextStyle(color: AppColors.text2)),
        ],
        if (c.configured &&
            !unavailable &&
            !c.saveFailed &&
            (allowRefresh || !c.hasFeedback || hasError)) ...[
          const SizedBox(height: 16),
          OutlinedButton.icon(
              key: const Key('ask-result-ai'),
              onPressed: c.busy ? null : () => _requestWithConsent(context),
              icon: Icon(
                  hasError ? LucideIcons.refreshCw : LucideIcons.sparkles,
                  size: 18),
              label: Text(hasError
                  ? s.retry
                  : c.hasFeedback
                      ? s.aiAskAgain
                      : context.tr('Nhận nhận xét AI', 'Get AI feedback'))),
        ],
        const SizedBox(height: 16),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(LucideIcons.shieldCheck,
              color: AppColors.success, size: 16),
          const SizedBox(width: 8),
          Expanded(
              child: Text(
                  context.tr(
                      'Chỉ gửi số liệu tổng hợp khi bạn yêu cầu hoặc đã bật AI tự động. AI không bao giờ nhận video.',
                      'Only aggregate statistics are sent when you request AI or enable automatic feedback. AI never receives video.'),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.text2, height: 1.4))),
        ]),
      ]),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
      liveRegion: true,
      child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: AppColors.warningTint,
              borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: AppColors.warningText, size: 18),
            const SizedBox(width: 8),
            Expanded(
                child: Text(text,
                    style: const TextStyle(
                        color: AppColors.warningText, height: 1.4))),
          ])));
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();
  @override
  Widget build(BuildContext context) {
    Widget bar(double widthFactor, {double height = 12}) =>
        FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: widthFactor,
            child: Container(
                height: height,
                decoration: BoxDecoration(
                    color: AppColors.surface3,
                    borderRadius: BorderRadius.circular(999))));
    return ExcludeSemantics(
        key: const Key('ai-skeleton'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          bar(.95, height: 14),
          const SizedBox(height: 10),
          bar(.7, height: 14),
          const SizedBox(height: 18),
          for (final w in [.75, .8, .65]) ...[
            Row(children: [
              Container(
                  width: 18,
                  height: 18,
                  decoration: const BoxDecoration(
                      color: AppColors.surface3, shape: BoxShape.circle)),
              const SizedBox(width: 10),
              Expanded(child: bar(w)),
            ]),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 4),
          Container(
              height: 62,
              decoration: BoxDecoration(
                  color: AppColors.surface2,
                  borderRadius: BorderRadius.circular(12))),
        ]));
  }
}
