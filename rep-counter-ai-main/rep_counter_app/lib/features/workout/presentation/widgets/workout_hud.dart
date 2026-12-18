import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/i18n/l10n.dart';
import '../../../../core/i18n/locale_controller.dart';
import '../../../../placement.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_motion.dart';
import '../../../../theme/app_typography.dart';
import '../../../../widgets/product_ui.dart';
import '../../application/workout_ui_state.dart';
import '../../domain/workout_mode.dart';
import 'placement_help.dart';
import 'rep_feedback_pill.dart';

String workoutTime(Duration time) =>
    '${(time.inSeconds ~/ 60).toString().padLeft(2, '0')}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';

class WorkoutHud extends StatelessWidget {
  const WorkoutHud(
      {super.key,
      required this.state,
      required this.exerciseName,
      required this.hint,
      required this.onExit,
      required this.onPause,
      required this.onResume,
      required this.onFinish,
      required this.onCalibrate,
      required this.onHelp,
      required this.goalBanner,
      required this.onDismissGoal,
      this.diagnosticAction,
      this.onStart,
      this.voiceEnabled = true,
      this.showRepFeedback = true,
      this.onToggleVoice,
      this.challengeBestReps});
  final WorkoutUiState state;
  final String exerciseName, hint;
  final VoidCallback onExit,
      onPause,
      onResume,
      onFinish,
      onCalibrate,
      onHelp,
      onDismissGoal;
  final bool goalBanner;
  final Widget? diagnosticAction;
  final VoidCallback? onStart, onToggleVoice;
  final bool voiceEnabled;
  final bool showRepFeedback;
  final int? challengeBestReps;
  @override
  Widget build(BuildContext context) {
    final paused = state.phase == WorkoutUiPhase.paused;
    if (state.isTimedChallenge &&
        state.sessionStarted &&
        state.countdown == null &&
        !state.isCalibrating) {
      return _TimedChallengeHud(
        state: state,
        exerciseName: exerciseName,
        voiceEnabled: voiceEnabled,
        showRepFeedback: showRepFeedback,
        challengeBestReps: challengeBestReps,
        diagnosticAction: diagnosticAction,
        onToggleVoice: onToggleVoice,
        onExit: onExit,
        onPause: onPause,
        onResume: onResume,
        onFinish: onFinish,
      );
    }
    final positioning = !state.sessionStarted && !state.isCalibrating;
    final active = !paused &&
        !positioning &&
        !state.isCalibrating &&
        state.countdown == null;
    // A2: while counting is held (pose lost) the counter and progress go grey.
    final held = active && !state.placementReady;
    final goal = state.goal;
    final counterColor = paused
        ? AppColors.accent
        : held
            ? AppColors.text3
            : goal != null && state.reps == goal
                ? AppColors.success
                : AppColors.accent;
    final free = state.mode == WorkoutMode.free && goal == null;
    return Column(children: [
      if (goal != null)
        Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: LinearProgressIndicator(
                value: state.goalProgress,
                minHeight: 4,
                backgroundColor: _hudTrack,
                color: held
                    ? AppColors.text3
                    : state.goalReachedOnce
                        ? AppColors.success
                        : AppColors.accent,
                borderRadius: BorderRadius.circular(999))),
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 0),
          child: Row(children: [
            Expanded(
                child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _HudPill(
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(LucideIcons.shieldCheck,
                          size: 15, color: AppColors.success),
                      const SizedBox(width: 6),
                      Flexible(
                          child: Text(context.tr('Xử lý trên máy', 'On-device'),
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.caption12.copyWith(
                                  letterSpacing: 0, color: AppColors.text))),
                    ])))),
            const SizedBox(width: 8),
            _GlassIconButton(
                key: const Key('toggle-workout-voice'),
                tooltip: context.tr(
                    voiceEnabled ? 'Tắt giọng đọc' : 'Bật giọng đọc',
                    voiceEnabled ? 'Mute voice' : 'Enable voice'),
                onPressed: onToggleVoice,
                color: voiceEnabled ? AppColors.accent : AppColors.text,
                icon: voiceEnabled ? LucideIcons.volume2 : LucideIcons.volumeX),
            if (diagnosticAction != null) diagnosticAction!,
            if (active)
              _GlassIconButton(
                  tooltip: context.s.hudCalibrateShort,
                  onPressed: onCalibrate,
                  icon: LucideIcons.slidersHorizontal),
            _GlassIconButton(
                tooltip: context.s.hudHelp,
                onPressed: onHelp,
                icon: LucideIcons.circleHelp),
            _GlassIconButton(
                tooltip: context.tr('Đóng', 'Close'),
                onPressed: onExit,
                icon: LucideIcons.x),
          ])),
      Expanded(
          child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(children: [
                const SizedBox(height: 10),
                _InfoLine(
                    time: workoutTime(state.elapsed),
                    set:
                        '${context.tr('Set', 'Set')} ${state.completedSets + 1}',
                    exerciseName: exerciseName,
                    extra: free && active
                        ? context.l10n.legacyGoalSetupFree
                        : null),
                if (paused) ...[
                  const SizedBox(height: 20),
                  _HudPill(
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(LucideIcons.pause,
                        size: 14, color: AppColors.text),
                    const SizedBox(width: 6),
                    Text(context.tr('Đã tạm dừng', 'Paused'),
                        style: AppTypography.body14
                            .copyWith(color: AppColors.text)),
                  ])),
                ],
                if (state.countdown != null) ...[
                  const SizedBox(height: 32),
                  Semantics(
                      liveRegion: !voiceEnabled,
                      label: '${state.countdown}',
                      child: ExcludeSemantics(
                          child: Text('${state.countdown}',
                              key: const Key('countdown-number'),
                              textScaler: TextScaler.noScaling,
                              style: AppTypography.hero.copyWith(
                                  fontSize: 240,
                                  color: AppColors.accent,
                                  shadows: _counterShadow)))),
                  const SizedBox(height: 24),
                  Text(context.tr('Giữ tư thế', 'Hold your position'),
                      style: AppTypography.title22),
                  const SizedBox(height: 12),
                  Text(
                      context.tr('Chưa tính rep và thời gian tập',
                          'Reps and workout time have not started'),
                      textAlign: TextAlign.center,
                      style: AppTypography.body16
                          .copyWith(color: AppColors.textMuted)),
                ] else if (state.isCalibrating) ...[
                  const SizedBox(height: 20),
                  Text(
                      context.tr('Làm vài rep tự nhiên',
                          'Move through a few natural reps'),
                      textAlign: TextAlign.center,
                      style: AppTypography.display40),
                  const SizedBox(height: 12),
                  Text(
                      context.tr('${state.calibrationSamples} mẫu đã thu',
                          '${state.calibrationSamples} samples collected'),
                      style: AppTypography.body16
                          .copyWith(color: AppColors.accent)),
                  const SizedBox(height: 12),
                  Text(
                      context.tr(
                          'Khi đã lên xuống đủ biên độ, bấm hoàn tất hiệu chỉnh.',
                          'After moving through your full range, finish calibration.'),
                      textAlign: TextAlign.center,
                      style: AppTypography.body16),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: onCalibrate,
                      child: Text(context.s.hudCalibrateStop)),
                  const SizedBox(height: 12),
                  Text(
                      context.tr('Rep hiệu chỉnh không tính vào buổi tập.',
                          'Calibration reps do not count toward the workout.'),
                      textAlign: TextAlign.center,
                      style: AppTypography.body14
                          .copyWith(color: AppColors.textMuted)),
                ] else if (positioning && !paused) ...[
                  const SizedBox(height: 24),
                  Text(context.tr('VÀO VỊ TRÍ', 'GET IN POSITION'),
                      textAlign: TextAlign.center,
                      style: AppTypography.display40),
                  const SizedBox(height: 16),
                  // ON-01 B: picture + two lines for the camera exercises.
                  if (PlacementHelp.supports(state.exerciseId))
                    PlacementHelp(
                        exerciseId: state.exerciseId,
                        exerciseName: exerciseName)
                  else
                    Text(
                        context.tr(
                            'Đặt máy theo hướng dẫn. Khi tư thế ổn định, app đếm ngược 3–2–1.',
                            'Position the camera as shown. Once your pose is stable, the app counts down 3–2–1.'),
                        textAlign: TextAlign.center,
                        style: AppTypography.body16
                            .copyWith(color: AppColors.textMuted)),
                  const SizedBox(height: 20),
                  if (!state.startRequested)
                    FilledButton(
                        onPressed: onStart,
                        key: const Key('start-countdown'),
                        child: Text(context.tr(
                            'Vào vị trí & bắt đầu', 'Get ready & start')))
                  else
                    Text(
                        context.tr('Đang chờ tư thế ổn định…',
                            'Waiting for a stable pose…'),
                        style: AppTypography.body16
                            .copyWith(color: AppColors.accent)),
                ] else ...[
                  SizedBox(height: paused ? 12 : 4),
                  Semantics(
                      label: '${state.reps} ${context.s.repsShort}',
                      liveRegion: !voiceEnabled,
                      child: ExcludeSemantics(
                          child: _RepPulse(
                              reps: state.reps,
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.baseline,
                                      textBaseline: TextBaseline.alphabetic,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text('${state.reps}',
                                            textScaler: TextScaler.noScaling,
                                            style: AppTypography.hero.copyWith(
                                                fontSize: paused ? 120 : 200,
                                                color: counterColor,
                                                shadows: _counterShadow)),
                                        if (goal != null)
                                          Text(' / $goal',
                                              textScaler: TextScaler.noScaling,
                                              style: AppTypography.display40
                                                  .copyWith(
                                                      fontSize: 48,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color:
                                                          AppColors.textMuted)),
                                      ]))))),
                  const SizedBox(height: 10),
                  // D1: at exactly the goal the green counter says it all.
                  if (goal != null && state.reps == goal)
                    const SizedBox.shrink()
                  else if (goal != null && state.reps > goal)
                    _StatusChip(
                        color: AppColors.success,
                        icon: LucideIcons.chevronUp,
                        label: context.tr('+${state.reps - goal} vượt mục tiêu',
                            '+${state.reps - goal} over goal'))
                  else
                    Text(
                        goal == null
                            ? context.s.hudReps
                            : context.tr(
                                'Còn ${(goal - state.reps).clamp(0, goal)}',
                                '${(goal - state.reps).clamp(0, goal)} remaining'),
                        style: goal == null
                            ? AppTypography.body16.copyWith(
                                fontWeight: FontWeight.w600,
                                color: AppColors.textMuted)
                            : AppTypography.title22.copyWith(
                                fontWeight: FontWeight.w600,
                                color: AppColors.text)),
                ],
                if (active) ...[
                  const SizedBox(height: 14),
                  _StatusChip(
                      color: state.placementReady
                          ? AppColors.success
                          : AppColors.warning,
                      icon: state.placementReady
                          ? LucideIcons.circleCheck
                          : LucideIcons.triangleAlert,
                      label: state.placementStatus.message(context.s)),
                ],
                if (showRepFeedback && active) ...[
                  const SizedBox(height: 14),
                  RepFeedbackTransition(feedback: state.repFeedback),
                ],
                const SizedBox(height: 20),
                if (paused) ...[
                  SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                          key: const Key('resume-workout'),
                          onPressed: onResume,
                          style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(72),
                              textStyle: AppTypography.display40.copyWith(
                                  fontSize: 30, fontWeight: FontWeight.w700)),
                          icon: const Icon(LucideIcons.play, size: 26),
                          label: Text(context.tr('TIẾP TỤC', 'RESUME')))),
                  const SizedBox(height: 12),
                  SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                          onPressed: onFinish,
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              backgroundColor: AppColors.dangerTint,
                              foregroundColor: AppColors.dangerText,
                              side: BorderSide(
                                  color: AppColors.dangerText
                                      .withValues(alpha: .4))),
                          child: Text(context.tr(
                              'Kết thúc buổi tập', 'Finish workout')))),
                  const SizedBox(height: 16),
                  Text(
                      context.tr(
                          'Đồng hồ và bộ đếm đã dừng. Tự lưu sau 5 phút.',
                          'Timer and counting are paused. Saves after 5 minutes.'),
                      textAlign: TextAlign.center,
                      style: AppTypography.body14
                          .copyWith(color: AppColors.textMuted)),
                ] else if (state.countdown == null) ...[
                  if (positioning || state.isCalibrating)
                    _StatusChip(
                        color: state.placementReady
                            ? AppColors.success
                            : AppColors.warning,
                        icon: state.placementReady
                            ? LucideIcons.circleCheck
                            : LucideIcons.scanLine,
                        label: state.placementStatus.message(context.s)),
                  if (!state.placementReady &&
                      state.placementMessage.isNotEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(state.placementMessage,
                            textAlign: TextAlign.center,
                            style: AppTypography.body14
                                .copyWith(color: AppColors.textMuted))),
                  if (positioning) ...[
                    // The placement card above already says this (ON-01 B).
                    if (!PlacementHelp.supports(state.exerciseId)) ...[
                      const SizedBox(height: 10),
                      Text(hint,
                          textAlign: TextAlign.center,
                          style: AppTypography.body14
                              .copyWith(color: AppColors.textMuted)),
                    ],
                    TextButton.icon(
                        onPressed: onCalibrate,
                        icon:
                            const Icon(LucideIcons.slidersHorizontal, size: 18),
                        label: Text(context.s.hudCalibrateShort)),
                  ],
                  if (goalBanner)
                    Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: _GoalReachedCard(
                            onFinish: onFinish, onKeepGoing: onDismissGoal)),
                ],
              ]))),
      if (!paused)
        Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Flexible so the labels wrap at large text sizes.
                  Flexible(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox.square(
                        dimension: HoldToFinish.size,
                        child: Center(
                            child: IconButton(
                                key: const Key('pause-workout'),
                                tooltip: context.tr('Tạm dừng', 'Pause'),
                                onPressed: onPause,
                                icon: const Icon(LucideIcons.pause),
                                iconSize: 26,
                                color: AppColors.text,
                                style: _glassButtonStyle(64)))),
                    const SizedBox(height: 6),
                    ExcludeSemantics(
                        child: Text(context.tr('Tạm dừng', 'Pause'),
                            textAlign: TextAlign.center, style: _hudLabel)),
                  ])),
                  const SizedBox(width: 40),
                  Flexible(child: HoldToFinish(onFinish: onFinish)),
                ])),
    ]);
  }
}

// Glass chrome over the live camera (v1 HUD frames A0–F1, Final C tokens:
// `hudGlass`, 1 px white 14 % border). No backdrop blur: blurring the camera
// preview every frame costs GPU time on the pose pipeline's device.
const _hudGlassBorder = Color(0x24FFFFFF);
const _hudTrack = Color(0x2EFFFFFF);
const _counterShadow = [
  Shadow(color: Color(0x73000000), offset: Offset(0, 4), blurRadius: 24)
];
final _hudLabel = AppTypography.caption12.copyWith(
    letterSpacing: 0,
    color: AppColors.text,
    shadows: const [
      Shadow(color: Color(0x99000000), offset: Offset(0, 1), blurRadius: 4)
    ]);

ButtonStyle _glassButtonStyle(double size) => IconButton.styleFrom(
    backgroundColor: AppColors.hudGlass,
    minimumSize: Size.square(size),
    fixedSize: Size.square(size),
    side: const BorderSide(color: _hudGlassBorder),
    tapTargetSize: MaterialTapTargetSize.padded);

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton(
      {super.key,
      required this.tooltip,
      required this.onPressed,
      required this.icon,
      this.color = AppColors.text});
  final String tooltip;
  final VoidCallback? onPressed;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      color: color,
      iconSize: 20,
      icon: Icon(icon),
      style: _glassButtonStyle(44));
}

class _HudPill extends StatelessWidget {
  const _HudPill({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
      constraints: const BoxConstraints(minHeight: 32),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
          color: AppColors.hudGlass,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _hudGlassBorder)),
      child: child);
}

/// Tracking / goal status chip: icon + text, never colour alone (A1, A2, E1).
class _StatusChip extends StatelessWidget {
  const _StatusChip(
      {required this.color, required this.icon, required this.label});
  final Color color;
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
      decoration: BoxDecoration(
          color: AppColors.hudGlass,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: color.withValues(alpha: .45))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Flexible(
            child: Text(label,
                textAlign: TextAlign.center,
                style: AppTypography.body16
                    .copyWith(color: color, fontWeight: FontWeight.w600))),
      ]));
}

/// `01:32 · Set 2 · Push-ups` (+ `· Free` without a goal). One text run so
/// the line reads as a single phrase to screen readers.
class _InfoLine extends StatelessWidget {
  const _InfoLine(
      {required this.time,
      required this.set,
      required this.exerciseName,
      this.extra});
  final String time, set, exerciseName;
  final String? extra;
  @override
  Widget build(BuildContext context) {
    final style = AppTypography.body16.copyWith(
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        fontFeatures: const [FontFeature.tabularFigures()]);
    const dot =
        TextSpan(text: ' · ', style: TextStyle(color: AppColors.textDisabled));
    return Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const ExcludeSemantics(
              child: Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(LucideIcons.timer,
                      size: 16, color: AppColors.text))),
          Text.rich(
              TextSpan(children: [
                TextSpan(text: time),
                dot,
                TextSpan(text: set),
                dot,
                TextSpan(text: exerciseName),
              ]),
              textAlign: TextAlign.center,
              style: style),
          if (extra != null)
            Text.rich(
                TextSpan(children: [
                  dot,
                  TextSpan(
                      text: extra,
                      style: const TextStyle(color: AppColors.text2)),
                ]),
                style: style),
        ]);
  }
}

/// Counter pulse on each accepted rep: 1 → 1.08 → 1 in 240 ms (token
/// `motion.repPulse`). Purely visual; driven by the count it is given. Off
/// under reduced motion.
class _RepPulse extends StatefulWidget {
  const _RepPulse({required this.reps, required this.child});
  final int reps;
  final Widget child;
  @override
  State<_RepPulse> createState() => _RepPulseState();
}

class _RepPulseState extends State<_RepPulse>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 240));
  late final _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1, end: 1.08), weight: 40),
    TweenSequenceItem(tween: Tween(begin: 1.08, end: 1), weight: 60),
  ]).animate(_controller);

  @override
  void didUpdateWidget(_RepPulse old) {
    super.didUpdateWidget(old);
    if (widget.reps > old.reps && !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

/// D1: goal reached, counting continues. CameraPage hides it after 3 s; the
/// bar shows that time running out (static under reduced motion).
class _GoalReachedCard extends StatefulWidget {
  const _GoalReachedCard({required this.onFinish, required this.onKeepGoing});
  final VoidCallback onFinish, onKeepGoing;
  @override
  State<_GoalReachedCard> createState() => _GoalReachedCardState();
}

class _GoalReachedCardState extends State<_GoalReachedCard>
    with SingleTickerProviderStateMixin {
  late final _timer =
      AnimationController(vsync: this, duration: const Duration(seconds: 3))
        ..forward();

  @override
  void dispose() {
    _timer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Container(
        key: const Key('goal-reached-card'),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.borderStrong)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              child: Column(children: [
                Row(children: [
                  Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                          color: AppColors.successTint, shape: BoxShape.circle),
                      child: const Icon(LucideIcons.circleCheck,
                          color: AppColors.success, size: 20)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(context.s.goalReachedTitle,
                          style: AppTypography.title20
                              .copyWith(fontWeight: FontWeight.w700))),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                      child: OutlinedButton(
                          onPressed: widget.onFinish,
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              foregroundColor: AppColors.text,
                              side: const BorderSide(
                                  color: AppColors.borderStrong)),
                          child: Text(context.s.finishSeeResult))),
                  const SizedBox(width: 10),
                  Expanded(
                      child: FilledButton(
                          onPressed: widget.onKeepGoing,
                          style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(48)),
                          child: Text(context.s.goalKeepGoing))),
                ]),
              ])),
          ExcludeSemantics(
              child: AnimatedBuilder(
                  animation: _timer,
                  builder: (context, _) => LinearProgressIndicator(
                      value: reduced ? 1 : 1 - _timer.value,
                      minHeight: 3,
                      backgroundColor: Colors.transparent,
                      color: AppColors.success))),
        ]));
  }
}

class _TimedChallengeHud extends StatelessWidget {
  const _TimedChallengeHud({
    required this.state,
    required this.exerciseName,
    required this.voiceEnabled,
    required this.showRepFeedback,
    required this.onExit,
    required this.onPause,
    required this.onResume,
    required this.onFinish,
    this.challengeBestReps,
    this.diagnosticAction,
    this.onToggleVoice,
  });

  final WorkoutUiState state;
  final String exerciseName;
  final bool voiceEnabled;
  final bool showRepFeedback;
  final int? challengeBestReps;
  final Widget? diagnosticAction;
  final VoidCallback? onToggleVoice;
  final VoidCallback onExit, onPause, onResume, onFinish;

  String _remaining() {
    final seconds = state.challengeRemainingSeconds ?? 0;
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final paused = state.phase == WorkoutUiPhase.paused;
    final finalTen = state.isFinalTenSeconds;
    final placementColor =
        state.placementReady ? AppColors.success : AppColors.warning;
    final compactHeader =
        MediaQuery.textScalerOf(context).scale(14) > 20 ||
            MediaQuery.sizeOf(context).width < 350;

    return Column(
      key: const Key('timed-challenge-hud'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
          child: Column(
            children: [
              Row(
                children: [
                  Semantics(
                    label: context.tr('Xử lý trên máy', 'On-device'),
                    child: ExcludeSemantics(
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 38,
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: compactHeader ? 10 : 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(19),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: compactHeader
                            ? const Icon(
                                LucideIcons.shieldCheck,
                                size: 17,
                                color: AppColors.success,
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.shieldCheck,
                                    size: 15,
                                    color: AppColors.success,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    context.tr(
                                      'Xử lý trên máy',
                                      'On-device',
                                    ),
                                    style: AppTypography.body14.copyWith(
                                      color: AppColors.success,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                  if (!compactHeader) ...[
                    const Spacer(),
                    Flexible(
                      child: Text(
                        exerciseName,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppTypography.body14,
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (diagnosticAction != null) diagnosticAction!,
                  IconButton(
                    key: const Key('toggle-timed-voice'),
                    tooltip: context.tr(
                      voiceEnabled ? 'Tắt giọng đọc' : 'Bật giọng đọc',
                      voiceEnabled ? 'Mute voice' : 'Enable voice',
                    ),
                    onPressed: onToggleVoice,
                    icon: Icon(
                      voiceEnabled
                          ? LucideIcons.volume2
                          : LucideIcons.volumeX,
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.asset(
                          'assets/vnext/time_challenge_close_ellipse.png',
                          fit: BoxFit.contain,
                        ),
                        IconButton(
                          key: const Key('close-timed-challenge'),
                          tooltip: context.tr('Đóng', 'Close'),
                          onPressed: onExit,
                          icon: const Icon(LucideIcons.x),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (compactHeader) ...[
                const SizedBox(height: 4),
                Text(
                  exerciseName,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTypography.body14,
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            child: Column(
              children: [
                AnimatedContainer(
                  key: const Key('timed-challenge-hero'),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 210),
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                  decoration: BoxDecoration(
                    color: AppColors.bg,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color:
                          finalTen ? AppColors.accent : AppColors.borderStrong,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (finalTen) ...[
                        Text(
                          context.tr('10 GIÂY CUỐI', 'FINAL 10 SECONDS'),
                          key: const Key('timed-final-ten-label'),
                          style: AppTypography.caption12.copyWith(
                            color: AppColors.accent,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Semantics(
                        liveRegion: !voiceEnabled,
                        label: context.tr(
                          'Còn ${state.challengeRemainingSeconds ?? 0} giây',
                          '${state.challengeRemainingSeconds ?? 0} seconds remaining',
                        ),
                        child: ExcludeSemantics(
                          child: Text(
                            _remaining(),
                            key: const Key('timed-remaining'),
                            textScaler: TextScaler.noScaling,
                            style: AppTypography.display40.copyWith(
                              color:
                                  finalTen ? AppColors.accent : AppColors.text,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Semantics(
                        label: '${state.reps} ${context.s.repsShort}',
                        liveRegion: !voiceEnabled,
                        child: ExcludeSemantics(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${state.reps}',
                              key: const Key('timed-reps'),
                              textScaler: TextScaler.noScaling,
                              style: AppTypography.hero.copyWith(
                                fontSize: 180,
                                color: AppColors.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Text(
                        'REPS',
                        style: AppTypography.caption12.copyWith(
                          color: AppColors.text2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: _TimedStatPill(
                        key: Key('timed-form-stat'),
                        label: 'FORM —',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _TimedStatPill(
                        key: const Key('timed-best-stat'),
                        label: challengeBestReps == null
                            ? 'BEST —'
                            : 'BEST $challengeBestReps',
                      ),
                    ),
                  ],
                ),
                if (paused) ...[
                  const SizedBox(height: 16),
                  _Glass(
                    child: Text(context.tr('Đã tạm dừng', 'Paused')),
                  ),
                ],
                const SizedBox(height: 16),
                _Glass(
                  color: placementColor.withValues(alpha: .15),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        state.placementReady
                            ? LucideIcons.circleCheck
                            : LucideIcons.scanLine,
                        size: 20,
                        color: placementColor,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          state.placementStatus.message(context.s),
                          style: TextStyle(
                            color: placementColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!state.placementReady &&
                    state.placementMessage.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    state.placementMessage,
                    textAlign: TextAlign.center,
                    style: AppTypography.body14.copyWith(
                      color: AppColors.text2,
                    ),
                  ),
                ],
                if (showRepFeedback) ...[
                  const SizedBox(height: 16),
                  RepFeedbackTransition(feedback: state.repFeedback),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 54,
                  child: FilledButton.tonalIcon(
                    key: Key(
                      paused
                          ? 'resume-timed-challenge'
                          : 'pause-timed-challenge',
                    ),
                    onPressed: paused ? onResume : onPause,
                    icon: Icon(
                      paused ? LucideIcons.play : LucideIcons.pause,
                      size: 20,
                    ),
                    label: Text(
                      paused
                          ? context.tr('Tiếp tục', 'Resume')
                          : context.tr('Tạm dừng', 'Pause'),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 17),
              Expanded(
                child: SizedBox(
                  height: 54,
                  child: FilledButton.tonalIcon(
                    key: const Key('finish-timed-challenge'),
                    onPressed: onFinish,
                    icon: const Icon(LucideIcons.square, size: 18),
                    label: Text(context.tr('Kết thúc', 'Finish')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TimedStatPill extends StatelessWidget {
  const _TimedStatPill({
    super.key,
    required this.label,
  });

  final String label;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 54),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(27),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AppTypography.body16,
          ),
        ),
      );
}

class _Glass extends StatelessWidget {
  const _Glass({required this.child, this.color});
  final Widget child;
  final Color? color;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
          color: color ?? AppColors.bg.withValues(alpha: .8),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderStrong)),
      child: child);
}

class HoldToFinish extends StatefulWidget {
  const HoldToFinish({super.key, required this.onFinish});

  /// Token `components.hud.holdToFinish`: 76 px disc.
  static const size = 76.0;
  final VoidCallback onFinish;
  @override
  State<HoldToFinish> createState() => _HoldToFinishState();
}

class _HoldToFinishState extends State<HoldToFinish>
    with SingleTickerProviderStateMixin {
  // `preserve`: with the OS "reduce/remove animations" setting a `normal`
  // controller runs at 5% duration, which would turn the 1 s hold into ~50 ms
  // and finish workouts by accident. The hold keeps its full second (tokens:
  // reducedMotion); only the visual becomes a static fill.
  late final _progress = AnimationController(
      vsync: this,
      duration: AppMotion.holdToEnd,
      animationBehavior: AnimationBehavior.preserve)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onFinish();
    });
  bool _holding = false;
  bool _showHint = false;
  Timer? _hintTimer;

  void _cancel() {
    if (!mounted) return;
    // Released before the second elapsed: explain instead of failing silently.
    final early = _holding && !_progress.isCompleted;
    _progress.reset();
    setState(() {
      _holding = false;
      _showHint = early;
    });
    _hintTimer?.cancel();
    if (early) {
      _hintTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _showHint = false);
      });
    }
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _progress.dispose();
    super.dispose();
  }

  Future<void> _accessibleFinish() async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) =>
            AlertDialog(title: Text(context.s.finishTitle), actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(context.s.finishContinue)),
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(context.s.finishSave))
            ]));
    if (yes == true && mounted) widget.onFinish();
  }

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Semantics(
            button: true,
            label: context.tr('Kết thúc buổi tập', 'Finish workout'),
            onTap: _accessibleFinish,
            child: ExcludeSemantics(
                child: Listener(
                    onPointerDown: (_) {
                      _hintTimer?.cancel();
                      setState(() {
                        _holding = true;
                        _showHint = false;
                      });
                      _progress.forward(from: 0);
                    },
                    onPointerUp: (_) => _cancel(),
                    onPointerCancel: (_) => _cancel(),
                    child: SizedBox.square(
                        dimension: HoldToFinish.size,
                        child: Stack(fit: StackFit.expand, children: [
                          const DecoratedBox(
                              decoration: BoxDecoration(
                                  color: AppColors.hudGlass,
                                  shape: BoxShape.circle,
                                  border: Border.fromBorderSide(
                                      BorderSide(color: _hudGlassBorder))),
                              child: Center(
                                  child: SizedBox.square(
                                      dimension: 20,
                                      child: DecoratedBox(
                                          decoration: BoxDecoration(
                                              color: AppColors.danger,
                                              borderRadius: BorderRadius.all(
                                                  Radius.circular(4))))))),
                          AnimatedBuilder(
                              animation: _progress,
                              builder: (context, _) =>
                                  CircularProgressIndicator(
                                      key: const Key('hold-to-finish-ring'),
                                      value: MediaQuery.disableAnimationsOf(
                                              context)
                                          ? (_holding ? 1 : 0)
                                          : _progress.value,
                                      color: AppColors.danger,
                                      strokeWidth: 4)),
                        ]))))),
        const SizedBox(height: 6),
        Text(
            _holding
                ? context.tr('Đang giữ…', 'Keep holding…')
                : _showHint
                    // Same copy as ARB workoutHoldHint (moves to ARB in L-1).
                    ? context.tr('Giữ 1 giây để kết thúc',
                        'Keep holding for 1 second to finish')
                    : context.tr('Giữ để kết thúc', 'Hold to finish'),
            textAlign: TextAlign.center,
            style: _holding
                ? _hudLabel.copyWith(color: AppColors.dangerText)
                : _hudLabel),
      ]);
}
