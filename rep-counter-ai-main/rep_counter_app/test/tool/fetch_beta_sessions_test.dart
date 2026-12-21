import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// L-D72: the owner's beta video download script
/// (`tool/fetch_beta_sessions.py`): PostgREST rows, SigV4 GETs from R2, safe
/// keys only, output folder outside the repository, smoke-set drafts.
void main() {
  final hasPython = () {
    try {
      return Process.runSync('python3', ['--version']).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }();

  test('fetch_beta_sessions.py against fake servers', () {
    final r = Process.runSync(
        'python3', ['-I', '-B', 'tool/test_fetch_beta_sessions.py']);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
  }, skip: !hasPython);
}
