import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/core/i18n/locale_controller.dart';
import 'package:rep_counter_app/exercise.dart';
import 'package:rep_counter_app/l10n/app_localizations.dart';
import 'package:rep_counter_app/features/exercises/data/exercise_guide_clips.dart';
import 'package:rep_counter_app/features/exercises/presentation/exercise_detail_page.dart';
import 'package:rep_counter_app/features/exercises/presentation/exercise_guide_card.dart';
import 'package:rep_counter_app/features/plan/presentation/plan_today_sheet.dart';
import 'package:rep_counter_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../support/l10n.dart';

/// In-memory player: records calls, never decodes anything.
class _FakePlayer extends VideoPlayerPlatform {
  final created = <String>[];
  final calls = <String>[];
  final _events = <int, StreamController<VideoEvent>>{};
  var _next = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _next++;
    created.add(options.dataSource.asset ?? '');
    _events[id] = StreamController<VideoEvent>();
    scheduleMicrotask(() => _events[id]!.add(VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 6),
        size: const Size(1280, 720))));
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async =>
      calls.add('mix:$mixWithOthers');
  @override
  Future<void> setLooping(int playerId, bool looping) async =>
      calls.add('loop:$looping');
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add('volume:$volume');
  @override
  Future<void> play(int playerId) async => calls.add('play');
  @override
  Future<void> pause(int playerId) async => calls.add('pause');
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Future<void> dispose(int playerId) async => calls.add('dispose');
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(key: Key('fake-video-view'), color: Colors.black);
}

Future<void> _pump(WidgetTester tester, Widget page,
    {AppLanguage language = AppLanguage.en,
    bool reducedMotion = false,
    Size size = const Size(393, 852),
    double scale = 1}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final locale = LocaleController(language);
  addTearDown(locale.dispose);
  await tester.pumpWidget(LocaleScope(
    controller: locale,
    child: MaterialApp(
      theme: RepCoachTheme.dark(),
      locale: language.locale,
      supportedLocales: testSupportedLocales,
      localizationsDelegates: testLocalizationsDelegates,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
              disableAnimations: reducedMotion,
              textScaler: TextScaler.linear(scale)),
          child: child!),
      home: page,
    ),
  ));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _arb(String lang) =>
    jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  late _FakePlayer player;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    player = _FakePlayer();
    VideoPlayerPlatform.instance = player;
  });

  test('all 8 library exercises have a Pexels clip with 3 cues', () {
    expect([
      for (final c in ExerciseGuideClip.all) c.appId
    ], [
      'push_up',
      'curl',
      'pull_up',
      'overhead_extension',
      'squat',
      'situp',
      'jumping_jack',
      'lunge',
    ]);
    // Every engine profile has one.
    for (final profile in allExercises) {
      expect(ExerciseGuideClip.forExercise(profile.id), isNotNull,
          reason: profile.id);
    }
    expect(ExerciseGuideClip.forExercise('curl')!.pexelsId, 34957899,
        reason: 'owner: dumbbell curl, not the barbell clip');
    for (final clip in ExerciseGuideClip.all) {
      expect(clip.file.seconds, inInclusiveRange(4, 8), reason: clip.slug);
      expect(clip.file.speed, inInclusiveRange(1, 3), reason: clip.slug);
      expect(clip.sourceUrl, 'https://www.pexels.com/video/${clip.pexelsId}/');
    }
    expect(ExerciseGuideClip.cuesReviewed, isFalse);
  });

  test('bundled clips match the recorded size and SHA-256', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final licences =
        File('../../docs/licenses/GUIDE_CLIPS.md').readAsStringSync();
    final manifest = jsonDecode(
            File('../../tool/guide_clips_manifest.json').readAsStringSync())
        as Map<String, dynamic>;
    final entries = {
      for (final e in manifest['clips'] as List) e['app_id'] as String: e
    };
    expect(
        entries.keys.toSet(), {for (final c in ExerciseGuideClip.all) c.appId});
    for (final clip in ExerciseGuideClip.all) {
      final video = File(clip.videoAsset);
      expect(video.existsSync(), isTrue, reason: clip.videoAsset);
      final bytes = video.readAsBytesSync();
      expect(bytes.length, clip.bytes, reason: clip.slug);
      expect(sha256.convert(bytes).toString(), clip.sha256, reason: clip.slug);
      final poster = File(clip.posterAsset).readAsBytesSync();
      expect(poster.length, clip.file.posterBytes, reason: clip.slug);
      expect(sha256.convert(poster).toString(), clip.file.posterSha256);
      expect(pubspec, contains('- ${clip.videoAsset}'));
      expect(pubspec, contains('- ${clip.posterAsset}'));
      // The licence page records the source, the credit and the checksum.
      expect(licences, contains('pexels.com/video/${clip.pexelsId}'));
      expect(licences, contains(clip.sha256));
      final e = entries[clip.appId] as Map<String, dynamic>;
      expect((e['pexels_id'], e['slug']), (clip.pexelsId, clip.slug));
      expect(e['files']['video_sha256'], clip.sha256);
    }
    expect(licences, contains('Pexels License'));
    // Nothing else is bundled from assets/guide/.
    final listed = RegExp(r'- assets/guide/(\S+)')
        .allMatches(pubspec)
        .map((m) => m.group(1))
        .toSet();
    expect(listed, {
      for (final c in ExerciseGuideClip.all) ...[
        '${c.slug}.mp4',
        '${c.slug}.jpg'
      ]
    });
  });

  test('EN and VI ARB have every cue and label', () {
    final en = _arb('en');
    final vi = _arb('vi');
    final l = lookupAppLocalizations(const Locale('en'));
    final v = lookupAppLocalizations(const Locale('vi'));
    for (final clip in ExerciseGuideClip.all) {
      final enCues = clip.cues(l);
      final viCues = clip.cues(v);
      expect(enCues, hasLength(3));
      expect(viCues, hasLength(3));
      for (var i = 0; i < 3; i++) {
        expect(viCues[i], isNot(enCues[i]), reason: '${clip.appId} $i');
      }
      expect(clip.semanticLabel(l), startsWith('Looping demo video'));
      expect(clip.semanticLabel(v), startsWith('Video mẫu lặp lại'));
    }
    for (final key in en.keys.where((k) => k.startsWith('guideCue'))) {
      expect(vi[key], isA<String>(), reason: key);
      expect((en['@$key'] as Map)['description'], contains('needs review'));
    }
    expect(en.containsKey('guideClipBarbellNote'), isFalse);
    expect(vi['overheadName'], 'Duỗi tay sau qua đầu');
    expect(vi['legacyExercisePickerSquat'], 'Ngồi xổm');
    expect(vi['legacyExercisePickerJumpingJack'], 'Bật nhảy dang tay');
  });

  for (final language in AppLanguage.values) {
    testWidgets('pull-up detail shows the clip and 3 cues ($language)',
        (tester) async {
      await _pump(tester, const ExerciseDetailPage(profile: pullUp),
          language: language);
      expect(find.byKey(const Key('guide-clip-pull_up')), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(Key('guide-cue-$i')), findsOneWidget);
      }
      expect(
          find.text(language == AppLanguage.vi
              ? 'Kéo ngực về phía xà'
              : 'Pull the chest toward the bar'),
          findsOneWidget);
      // Exact movement: no "shown with a barbell" note.
      expect(find.byKey(const Key('guide-similar-note')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'curl detail shows the dumbbell clip, no barbell note ($language)',
        (tester) async {
      await _pump(tester, const ExerciseDetailPage(profile: dumbbellCurl),
          language: language);
      expect(find.byKey(const Key('guide-clip-curl')), findsOneWidget);
      expect(find.byKey(const Key('guide-cue-2')), findsOneWidget);
      expect(find.byKey(const Key('guide-similar-note')), findsNothing);
      expect(
          find.textContaining(
              language == AppLanguage.vi ? 'tạ đòn' : 'barbell'),
          findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final language in AppLanguage.values) {
    testWidgets('curl detail fits 375x667 at 2.0x text ($language)',
        (tester) async {
      await _pump(tester, const ExerciseDetailPage(profile: dumbbellCurl),
          language: language, size: const Size(375, 667), scale: 2);
      await tester.scrollUntilVisible(find.byKey(const Key('guide-cue-2')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('push-up and overhead extension now show their clip',
      (tester) async {
    for (final profile in [pushUp, overheadExtension]) {
      await _pump(tester, ExerciseDetailPage(profile: profile));
      expect(find.byKey(Key('guide-card-${profile.id}')), findsOneWidget);
      expect(find.byKey(const Key('guide-cue-2')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    expect(player.created,
        ['assets/guide/push-up.mp4', 'assets/guide/overhead-extension.mp4']);
  });

  testWidgets('the guide card works for exercises without an engine yet',
      (tester) async {
    for (final id in ['squat', 'situp', 'jumping_jack', 'lunge']) {
      await _pump(tester, ExerciseGuideCard(exerciseId: id));
      expect(find.byKey(Key('guide-card-$id')), findsOneWidget);
      expect(find.byKey(const Key('guide-cue-2')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the clip autoplays muted, looping and mixed with other audio',
      (tester) async {
    await _pump(tester, const ExerciseDetailPage(profile: pullUp));
    expect(player.created, ['assets/guide/pull-up.mp4']);
    expect(player.calls,
        containsAll(['mix:true', 'loop:true', 'volume:0.0', 'play']));
    expect(find.byKey(const Key('fake-video-view')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('pull-up, seen from the front')),
        findsOneWidget);

    await tester.tap(find.byKey(const Key('guide-play-toggle')));
    await tester.pump();
    expect(player.calls.last, 'pause');
  });

  testWidgets('reduced motion shows the poster and a play button',
      (tester) async {
    await _pump(tester, const ExerciseDetailPage(profile: dumbbellCurl),
        reducedMotion: true);
    expect(player.created, isEmpty);
    expect(find.byKey(const Key('guide-poster')), findsOneWidget);
    expect(find.byKey(const Key('fake-video-view')), findsNothing);
    expect(find.byTooltip('Play demo video'), findsOneWidget);

    await tester.tap(find.byKey(const Key('guide-play-toggle')));
    await tester.pumpAndSettle();
    expect(player.created, ['assets/guide/dumbbell-curl.mp4']);
    expect(player.calls, contains('play'));
    expect(find.byTooltip('Pause demo video'), findsOneWidget);
  });

  testWidgets('the clip pauses while another page covers it', (tester) async {
    await _pump(tester, const ExerciseDetailPage(profile: pullUp));
    expect(player.calls.last, 'play');
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('covering page'))));
    await tester.pumpAndSettle();
    expect(player.calls.last, 'pause');
    navigator.pop();
    await tester.pumpAndSettle();
    expect(player.calls.last, 'play');
  });

  testWidgets('a player error keeps the poster and the cues', (tester) async {
    VideoPlayerPlatform.instance = _BrokenPlayer();
    await _pump(tester, const ExerciseGuideCard(exerciseId: 'pull_up'));
    expect(find.byKey(const Key('guide-poster')), findsOneWidget);
    expect(find.byKey(const Key('guide-play-toggle')), findsNothing);
    expect(find.byKey(const Key('guide-cue-2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Train button sheet (with the plan) shows no guide',
      (tester) async {
    await _pump(
        tester,
        Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showPlanTodaySheet(context, pushUp),
                    child: const Text('open')))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guide-card-push_up')), findsNothing);
    expect(player.created, isEmpty);
  });

  testWidgets('the Train sheet shows the guide before Start', (tester) async {
    await _pump(
        tester,
        Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () =>
                        showPlanTodaySheet(context, pullUp, showPlan: false),
                    child: const Text('open')))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guide-card-pull_up')), findsOneWidget);
    expect(find.byKey(const Key('guide-cue-0')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _BrokenPlayer extends _FakePlayer {
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async =>
      throw UnimplementedError('no player');
}
