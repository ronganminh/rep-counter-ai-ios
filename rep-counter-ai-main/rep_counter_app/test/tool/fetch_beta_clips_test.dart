import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// L-D72: the owner's clip download script (`tool/fetch_beta_clips.py`)
/// lists rows, downloads only safe paths, refuses a missing key and an
/// output folder inside the repository, and drafts smoke-set entries.
void main() {
  final hasPython = () {
    try {
      return Process.runSync('python3', ['--version']).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }();

  test('fetch_beta_clips.py against a fake server', () {
    final r = Process.runSync('python3', [
      '-I',
      'tool/test_fetch_beta_clips.py',
      File('tool/fetch_beta_clips.py').absolute.path,
    ]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(r.stdout, contains('fetch_beta_clips ok'));
  }, skip: !hasPython);
}
