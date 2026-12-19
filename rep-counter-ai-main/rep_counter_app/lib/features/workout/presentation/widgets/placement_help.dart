import 'package:flutter/material.dart';

import '../../../../core/i18n/l10n.dart';
import '../../../../core/config/feature_flags.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_typography.dart';
import '../../../onboarding/presentation/onboarding_art.dart';

/// Phone placement on the camera screen before "ready" (ON-01 B, BR-04 §4):
/// a picture and at most two lines, per camera exercise. Push-up always;
/// dumbbell curl only while `ENABLE_CURL_CAMERA` is on. The live placement
/// feedback (too far, arms missing, tilted) stays the HUD's status chip; this
/// widget never changes a threshold.
class PlacementHelp extends StatelessWidget {
  const PlacementHelp({
    super.key,
    required this.exerciseId,
    required this.exerciseName,
  });

  final String exerciseId, exerciseName;

  /// Exercises this card has a picture and copy for.
  static bool supports(String exerciseId) =>
      exerciseId == 'push_up' ||
      (exerciseId == 'curl' && FeatureFlags.enableCurlCamera);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final curl = exerciseId == 'curl';
    final lines = curl
        ? [l.placementCurlLine1, l.placementCurlLine2]
        : [l.placementPushUpLine1, l.placementPushUpLine2];
    return Column(
      key: Key('placement-help-$exerciseId'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          image: true,
          label: l.placementArtLabel(exerciseName),
          child: ExcludeSemantics(
            child: SizedBox(
              height: 96,
              child:
                  curl ? const _StandingArt() : const OnboardingArt(side: true),
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              line,
              textAlign: TextAlign.center,
              style: AppTypography.body16.copyWith(color: AppColors.textMuted),
            ),
          ),
      ],
    );
  }
}

/// A standing person and an upright phone at waist height (curl).
class _StandingArt extends StatelessWidget {
  const _StandingArt();
  @override
  Widget build(BuildContext context) =>
      const CustomPaint(painter: _StandingPainter(), size: Size.infinite);
}

class _StandingPainter extends CustomPainter {
  const _StandingPainter();
  @override
  void paint(Canvas canvas, Size size) {
    const w = 200.0, h = 120.0;
    final s =
        (size.width / w) < (size.height / h) ? size.width / w : size.height / h;
    canvas.translate((size.width - w * s) / 2, (size.height - h * s) / 2);
    canvas.scale(s);
    Paint stroke(Color c, double width) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(0, 118),
      const Offset(200, 118),
      stroke(AppColors.borderStrong, 1.5),
    );
    // Phone, upright, at waist height.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(18, 58, 8, 22),
        const Radius.circular(2),
      ),
      stroke(AppColors.accent, 2),
    );
    canvas.drawLine(
      const Offset(22, 80),
      const Offset(22, 118),
      stroke(AppColors.text3, 1.5),
    );
    // Person facing the phone, elbows bent (curl).
    final body = stroke(AppColors.accent, 3);
    canvas.drawCircle(
      const Offset(150, 20),
      9,
      Paint()..color = AppColors.surface3,
    );
    canvas.drawLine(const Offset(150, 30), const Offset(150, 72), body);
    canvas.drawLine(const Offset(150, 72), const Offset(140, 118), body);
    canvas.drawLine(const Offset(150, 72), const Offset(160, 118), body);
    canvas.drawPath(
      Path()
        ..moveTo(150, 36)
        ..lineTo(142, 58)
        ..lineTo(130, 44),
      body,
    );
    canvas.drawPath(
      Path()
        ..moveTo(150, 36)
        ..lineTo(158, 58)
        ..lineTo(170, 44),
      body,
    );
  }

  @override
  bool shouldRepaint(_StandingPainter oldDelegate) => false;
}
