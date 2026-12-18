import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Runs the tests of `tool/fetch_guide_clips.py` (plan 11 PR A): synthetic
/// videos, a fake download server on localhost, no network. Skipped where
/// `python3` or `ffmpeg` is missing, except on GitHub Actions, where the
/// "Analyze and Flutter tests" job installs ffmpeg and a skip would hide a
/// broken tool.
void main() {
  bool has(String cmd, List<String> args) {
    try {
      return Process.runSync(cmd, args).exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  final ready = has('python3', ['--version']) && has('ffmpeg', ['-version']);
  final onCi = Platform.environment['GITHUB_ACTIONS'] == 'true';

  test('fetch_guide_clips.py tests pass', () {
    final r = Process.runSync(
        'python3', ['-I', '-B', '../../tool/test_fetch_guide_clips.py']);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
  },
      skip: ready || onCi ? false : 'python3 or ffmpeg not installed',
      timeout: const Timeout(Duration(minutes: 3)));
}
