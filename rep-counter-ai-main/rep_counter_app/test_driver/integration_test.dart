// Driver for `flutter drive` (E2E, L-D74): writes each screenshot the
// journey takes to $E2E_SHOTS (default build/e2e-shots/<name>.png).
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final dir = Directory(Platform.environment['E2E_SHOTS'] ?? 'build/e2e-shots')
    ..createSync(recursive: true);
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      File('${dir.path}/$name.png').writeAsBytesSync(bytes);
      return true;
    },
  );
}
