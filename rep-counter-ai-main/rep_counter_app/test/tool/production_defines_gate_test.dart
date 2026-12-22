import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// ST-02 (BR-03): `tool/check_app_store_readiness.py --production-defines=`
/// fails a production defines file that points at staging, turns on billing
/// or push, leaves the DN-1 matrix, keeps placeholders or offers Google on
/// iOS without Apple. The committed template passes with placeholders, and
/// `tool/build_ios.sh` and `tool/build_android.sh` stop before `flutter build`
/// on a bad file.

Future<ProcessResult> _gate(List<String> args) =>
    Process.run('python3', ['tool/check_app_store_readiness.py', ...args]);

const _staging = 'rvysencgtomkzwgdjaqh';

Map<String, String> _valid() => {
      'ENABLE_ACCOUNTS': 'true',
      'ENABLE_CLOUD_SYNC': 'true',
      'ENABLE_AI_CREDITS': 'true',
      'ENABLE_XP': 'true',
      'ENABLE_AI_COACH_V2': 'true',
      'ENABLE_SOCIAL': 'false',
      'ENABLE_INBOX': 'false',
      'ENABLE_BILLING': 'false',
      'ENABLE_PUSH': 'false',
      'ENABLE_AI_FEEDBACK': 'false',
      'ENABLE_BODY_PHOTO': 'false',
      'SUPABASE_URL': 'https://abcdefghijklmnopqrst.supabase.co',
      'SUPABASE_ANON_KEY': 'sb_publishable_test_only',
      'SUPABASE_REDIRECT_URL': 'com.ronganminh.repcoach://login-callback',
      'GOOGLE_WEB_CLIENT_ID': 'web.apps.googleusercontent.com',
      'GOOGLE_IOS_CLIENT_ID': 'ios.apps.googleusercontent.com',
      'APPLE_SIGN_IN_ENABLED': 'true',
    };

void main() {
  final hasPython = () {
    try {
      return Process.runSync('python3', ['--version']).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }();

  test('the production template follows DN-1 = A and holds no real values', () {
    final d = jsonDecode(
            File('dart_defines.production.example.json').readAsStringSync())
        as Map<String, dynamic>;
    final want = _valid();
    for (final k in want.keys.where((k) => k.startsWith('ENABLE_'))) {
      expect(d[k], want[k], reason: k);
    }
    expect(d['APPLE_SIGN_IN_ENABLED'], 'true');
    for (final k in [
      'SUPABASE_URL',
      'SUPABASE_ANON_KEY',
      'GOOGLE_WEB_CLIENT_ID',
      'GOOGLE_IOS_CLIENT_ID',
    ]) {
      expect(d[k] as String, contains('<production'), reason: k);
    }
    expect(jsonEncode(d), isNot(contains(_staging)));
  });

  group('production gate', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('gate-prod'));
    tearDown(() => dir.deleteSync(recursive: true));

    File defines(Map<String, String> values) =>
        File('${dir.path}/dart_defines.production.json')
          ..writeAsStringSync(jsonEncode(values));

    Future<void> expectFail(Map<String, String> values, String why) async {
      final r = await _gate(['--production-defines=${defines(values).path}']);
      expect(r.exitCode, 1, reason: '$why: ${r.stdout}');
      expect(r.stderr as String, contains(why));
    }

    test('a valid file passes; the default run checks the template', () async {
      var r = await _gate(['--production-defines=${defines(_valid()).path}']);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      r = await _gate([]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }, skip: !hasPython);

    test('staging URL fails', () async {
      await expectFail(
          {..._valid(), 'SUPABASE_URL': 'https://$_staging.supabase.co'},
          'staging project');
      await expectFail({..._valid(), 'SUPABASE_URL': 'http://example.com'},
          'https://<ref>.supabase.co');
    }, skip: !hasPython);

    test('billing or push on fails', () async {
      await expectFail(
          {..._valid(), 'ENABLE_BILLING': 'true'}, 'ENABLE_BILLING=true');
      await expectFail(
          {..._valid(), 'ENABLE_PUSH': 'true'}, 'ENABLE_PUSH=true');
    }, skip: !hasPython);

    test('a flag outside the DN-1 matrix fails', () async {
      await expectFail(
          {..._valid(), 'ENABLE_SOCIAL': 'true'}, 'ENABLE_SOCIAL=true');
      await expectFail({..._valid(), 'ENABLE_XP': 'false'}, 'ENABLE_XP=false');
      await expectFail({..._valid(), 'ENABLE_ALL_EXERCISES': 'true'},
          'outside the DN-1 matrix');
      // L-D70: beta exercises are TestFlight / staging only.
      await expectFail({..._valid(), 'ENABLE_BETA_EXERCISES': 'true'},
          'ENABLE_BETA_EXERCISES=true');
      // L-D72: clip upload never ships.
      await expectFail({..._valid(), 'ENABLE_BETA_CLIP_UPLOAD': 'true'},
          'ENABLE_BETA_CLIP_UPLOAD=true');
    }, skip: !hasPython);

    test('test-only defines (CI video, E2E account) fail', () async {
      await expectFail({..._valid(), 'REPCOACH_CI_VIDEO_ASSET': 'x.mp4'},
          'test-only defines: REPCOACH_CI_VIDEO_ASSET');
      await expectFail({..._valid(), 'E2E_EMAIL': 'e2e@example.com'},
          'test-only defines: E2E_EMAIL');
    }, skip: !hasPython);

    test('a production build with a test-only --dart-define stops', () async {
      final f = File('${dir.path}/production.json')
        ..writeAsStringSync(jsonEncode(_valid()));
      for (final extra in [
        ['--dart-define=REPCOACH_CI_VIDEO_ASSET=assets/x.mp4'],
        ['--dart-define', 'E2E_PASSWORD=secret'],
      ]) {
        final r = await Process.run('bash', [
          'tool/build_android.sh', '--release',
          '--dart-define-from-file=${f.path}', ...extra,
        ], environment: {'FLUTTER_BIN': '/nonexistent/flutter'});
        expect(r.exitCode, 1, reason: '$extra');
        expect(r.stderr as String, contains('test-only define'));
        expect(r.stderr as String, isNot(contains('secret')));
      }
    }, skip: !hasPython || !Platform.isLinux && !Platform.isMacOS);

    test('a diagnostic SHOW_* row on fails', () async {
      await expectFail({..._valid(), 'SHOW_ACTIVATION_TIMER': 'true'},
          'diagnostic rows: SHOW_ACTIVATION_TIMER');
    }, skip: !hasPython);

    test('placeholders fail a real build', () async {
      await expectFail({..._valid(), 'SUPABASE_ANON_KEY': '<production key>'},
          'placeholders: SUPABASE_ANON_KEY');
    }, skip: !hasPython);

    test('Google on iOS without Apple fails', () async {
      await expectFail({..._valid(), 'APPLE_SIGN_IN_ENABLED': 'false'}, '4.8');
    }, skip: !hasPython);

    test('build_ios.sh stops before flutter build on a bad file', () async {
      final f = defines({..._valid(), 'ENABLE_PUSH': 'true'});
      final r = await Process.run('bash',
          ['tool/build_ios.sh', '--ipa', '--dart-define-from-file=${f.path}'],
          environment: {'FLUTTER_BIN': '/nonexistent/flutter'});
      expect(r.exitCode, 1);
      expect(r.stderr as String, contains('not building'));
    }, skip: !hasPython || !Platform.isLinux && !Platform.isMacOS);

    test('build_android.sh stops before flutter build on a bad file', () async {
      final f = defines({..._valid(), 'ENABLE_PUSH': 'true'});
      final r = await Process.run('bash', [
        'tool/build_android.sh',
        '--release',
        '--dart-define-from-file=${f.path}'
      ], environment: {
        'FLUTTER_BIN': '/nonexistent/flutter'
      });
      expect(r.exitCode, 1);
      expect(r.stderr as String, contains('not building'));
    }, skip: !hasPython || !Platform.isLinux && !Platform.isMacOS);

    test('any file named *prod* is gated, in both flag forms', () async {
      final f = File('${dir.path}/prod.json')
        ..writeAsStringSync(jsonEncode(
            {..._valid(), 'SUPABASE_URL': 'https://$_staging.supabase.co'}));
      for (final args in [
        ['--dart-define-from-file=${f.path}'],
        ['--dart-define-from-file', f.path],
      ]) {
        final r = await Process.run(
            'bash', ['tool/build_android.sh', '--release', ...args],
            environment: {'FLUTTER_BIN': '/nonexistent/flutter'});
        expect(r.exitCode, 1, reason: '$args');
        expect(r.stderr as String, contains('not building'));
      }
    }, skip: !hasPython || !Platform.isLinux && !Platform.isMacOS);
  });
}
