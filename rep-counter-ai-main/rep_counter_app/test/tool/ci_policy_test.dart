import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// CI-1 (docs/qa/CI_POLICY.md): keep the macOS runners for the checks that
/// need them.
void main() {
  String wf(String name) =>
      File('../../.github/workflows/$name').readAsStringSync();
  String triggers(String text) =>
      text.split('\non:\n').last.split('\npermissions:').first;

  test('every workflow has a per-ref concurrency group', () {
    final files = Directory('../../.github/workflows')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.yml'));
    expect(files, isNotEmpty);
    for (final f in files) {
      final text = f.readAsStringSync();
      expect(text, contains('\nconcurrency:\n'), reason: f.path);
      expect(
        text,
        contains(
            "cancel-in-progress: \${{ github.event_name == 'pull_request' }}"),
        reason: '${f.path}: cancel on PRs only, never on main',
      );
    }
  });

  test('iOS replay runs on PRs only for engine paths or the label', () {
    final ios = wf('ios-ci.yml');
    expect(ios, contains('Detect engine changes'));
    expect(ios, contains("needs.changes.outputs.engine == 'true'"));
    expect(ios, contains("'needs-ios-replay'"));
    expect(ios, contains('schedule:'));
    // Fail-safe: a broken path check runs the replay instead of skipping it.
    expect(ios, contains("needs.changes.result != 'success'"));
  });

  test('a label never creates skipped runs of the required checks', () {
    final ios = wf('ios-ci.yml');
    expect(triggers(ios), isNot(contains('labeled')));
    expect(ios, isNot(contains("github.event.action != 'labeled'")));
    final label = wf('ios-replay-label.yml');
    expect(triggers(label), contains('types: [labeled]'));
    expect(label, contains("github.event.label.name == 'needs-ios-replay'"));
    expect(label, contains('actions/workflows/ios-ci.yml/dispatches'));
  });

  test('the full smoke set never runs on a PR', () {
    final t = triggers(wf('smoke-replay.yml'));
    expect(t, isNot(contains('pull_request')));
    expect(t, contains('schedule:'));
    expect(t, contains('workflow_dispatch:'));
  });

  test('Android replay runs on app PRs', () {
    final t = triggers(wf('android-replay.yml'));
    expect(t, contains('pull_request:'));
  });

  test('the policy doc names the required checks and the label', () {
    final doc = File('../../docs/qa/CI_POLICY.md').readAsStringSync();
    for (final check in [
      'Analyze and Flutter tests',
      'App Store release build (Xcode 26+)',
      'App Store source and privacy contracts',
      'Android replay (pushup-1)',
      'needs-ios-replay',
    ]) {
      expect(doc, contains(check));
    }
  });
}
