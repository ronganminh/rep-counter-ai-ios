import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// L-D72: the store AAB (production and staging share it) must not declare a
/// foreground service. WorkManager and background_downloader add one, so the
/// main manifest removes it.
void main() {
  final manifest =
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  String removal(String tag, String name) =>
      RegExp('<$tag\\s+android:name="${RegExp.escape(name)}"\\s+'
                  'tools:node="remove"\\s*/>')
              .hasMatch(manifest)
          ? name
          : 'missing removal of $name';

  test('no foreground service in the store manifest', () {
    expect(removal('uses-permission', 'android.permission.FOREGROUND_SERVICE'),
        'android.permission.FOREGROUND_SERVICE');
    expect(
        removal(
            'service', 'androidx.work.impl.foreground.SystemForegroundService'),
        'androidx.work.impl.foreground.SystemForegroundService');
    expect(
        removal('service', 'com.bbflight.background_downloader.UIDTJobService'),
        'com.bbflight.background_downloader.UIDTJobService');
    expect(manifest, isNot(contains('FOREGROUND_SERVICE_')));
    expect(manifest, isNot(contains('RUN_USER_INITIATED_JOBS')));
  });
}
