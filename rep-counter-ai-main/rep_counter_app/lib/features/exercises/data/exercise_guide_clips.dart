/// Movement demo clips (plan 07 PR A, plan 11 PR A): one repetition per
/// exercise, cut from Pexels videos (Pexels License) by
/// `tool/fetch_guide_clips.py` and bundled in `assets/guide/`. UI only:
/// nothing here touches the camera, pose detection or rep counting.
library;

import '../../../l10n/app_localizations.dart';
import 'exercise_guide_clip_files.g.dart';

class ExerciseGuideClip {
  const ExerciseGuideClip({
    required this.appId,
    required this.file,
    required String Function(AppLocalizations) semanticLabel,
    required List<String> Function(AppLocalizations) cues,
  })  : _semanticLabel = semanticLabel,
        _cues = cues;

  /// `ExerciseProfile.id`, or the picker id of an exercise that has no
  /// counting engine yet (squat, situp, jumping_jack, lunge).
  final String appId;

  /// Pexels source, cut, size and SHA-256 (generated, checked by a test).
  final GuideClipFile file;

  final String Function(AppLocalizations) _semanticLabel;
  final List<String> Function(AppLocalizations) _cues;

  String get slug => file.slug;
  int get pexelsId => file.pexelsId;
  int get bytes => file.videoBytes;
  String get sha256 => file.videoSha256;

  String get videoAsset => 'assets/guide/${file.slug}.mp4';

  /// First frame of the clip, shown while loading and with reduced motion.
  String get posterAsset => 'assets/guide/${file.slug}.jpg';

  /// The Pexels page of the source video (credit, not required).
  String get sourceUrl => 'https://www.pexels.com/video/${file.pexelsId}/';

  String semanticLabel(AppLocalizations l) => _semanticLabel(l);
  List<String> cues(AppLocalizations l) => _cues(l);

  /// The cues are our own; EN and VI wait for the owner's review
  /// (docs/implementation/11_EXERCISE_ENGINES.md, PR A).
  static const cuesReviewed = false;

  static const source = 'https://www.pexels.com';
  static const licenseUrl = 'https://www.pexels.com/license/';
  static const license = 'Pexels License';

  /// The clip for an exercise, or null.
  static ExerciseGuideClip? forExercise(String appId) =>
      all.where((c) => c.appId == appId).firstOrNull;

  static ExerciseGuideClip _clip(
          String appId,
          String Function(AppLocalizations) label,
          List<String> Function(AppLocalizations) cues) =>
      ExerciseGuideClip(
          appId: appId,
          file: guideClipFiles[appId]!,
          semanticLabel: label,
          cues: cues);

  static final all = <ExerciseGuideClip>[
    _clip('push_up', (l) => l.guideClipPushUpLabel,
        (l) => [l.guideCuePushUp1, l.guideCuePushUp2, l.guideCuePushUp3]),
    _clip('curl', (l) => l.guideClipCurlLabel,
        (l) => [l.guideCueCurl1, l.guideCueCurl2, l.guideCueCurl3]),
    _clip('pull_up', (l) => l.guideClipPullUpLabel,
        (l) => [l.guideCuePullUp1, l.guideCuePullUp2, l.guideCuePullUp3]),
    _clip('overhead_extension', (l) => l.guideClipOverheadLabel,
        (l) => [l.guideCueOverhead1, l.guideCueOverhead2, l.guideCueOverhead3]),
    _clip('squat', (l) => l.guideClipSquatLabel,
        (l) => [l.guideCueSquat1, l.guideCueSquat2, l.guideCueSquat3]),
    _clip('situp', (l) => l.guideClipSitUpLabel,
        (l) => [l.guideCueSitUp1, l.guideCueSitUp2, l.guideCueSitUp3]),
    _clip(
        'jumping_jack',
        (l) => l.guideClipJumpingJackLabel,
        (l) => [
              l.guideCueJumpingJack1,
              l.guideCueJumpingJack2,
              l.guideCueJumpingJack3
            ]),
    _clip('lunge', (l) => l.guideClipLungeLabel,
        (l) => [l.guideCueLunge1, l.guideCueLunge2, l.guideCueLunge3]),
  ];
}
