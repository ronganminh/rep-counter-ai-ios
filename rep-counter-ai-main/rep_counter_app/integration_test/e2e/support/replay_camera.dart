// E2E replay camera (L-D74): the camera and the pose detector are the only
// native pieces replaced. The fake camera streams blank frames at the clip's
// real frame times and the fake ML Kit channel answers each frame with the
// clip's recorded landmarks, so the app's own frame path (`_onFrame` →
// `_consumePose` → `RepCounter`) counts the reps unchanged. No app code and
// no engine code is touched.

import 'dart:async';
import 'dart:io';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/app_harness.dart';
import 'e2e_clip.dart';

class ReplayCameraPlatform extends OneCameraPlatform {
  final _frames = StreamController<CameraImageData>.broadcast();

  /// Frames the app has asked to receive (image stream started).
  bool get streaming => _frames.hasListener;

  @override
  Future<List<CameraDescription>> availableCameras() async {
    requests++;
    // Back camera, sensor 0°: landmarks stay in the clip's own pixels.
    return const [
      CameraDescription(
          name: 'e2e-back',
          lensDirection: CameraLensDirection.back,
          sensorOrientation: 0)
    ];
  }

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(int cameraId,
          {CameraImageStreamOptions? options}) =>
      _frames.stream;

  void emit(int width, int height) {
    if (!_frames.hasListener) return;
    final ios = Platform.isIOS;
    _frames.add(CameraImageData(
      format: CameraImageFormat(
          ios ? ImageFormatGroup.bgra8888 : ImageFormatGroup.nv21,
          raw: ios ? 1111970369 : 17),
      width: width,
      height: height,
      planes: [
        CameraImagePlane(
            bytes: Uint8List(16),
            bytesPerRow: ios ? width * 4 : width,
            bytesPerPixel: ios ? 4 : 1,
            width: width,
            height: height),
      ],
    ));
  }
}

/// Installs the replay camera over [fakes] and answers ML Kit with the
/// current frame of the clip being played.
class ReplayRig {
  ReplayRig(this.messenger);

  final TestDefaultBinaryMessenger messenger;
  final camera = ReplayCameraPlatform();
  List<List<double>?>? _pose;

  /// Frames the detector was asked about (proves the app's path ran).
  int detections = 0;

  void install() {
    CameraPlatform.instance = camera;
    messenger.setMockMethodCallHandler(
        const MethodChannel('google_mlkit_pose_detector'), (call) async {
      if (call.method != 'vision#startPoseDetector') return null;
      detections++;
      final p = _pose;
      if (p == null) return <Object?>[];
      return [
        [
          for (var t = 0; t < p.length; t++)
            if (p[t] case final List<double> l)
              {'type': t, 'x': l[0], 'y': l[1], 'z': 0.0, 'likelihood': l[2]},
        ]
      ];
    });
  }

  /// One frame: the pose for the detector, a camera image, then the time
  /// to the next frame. The workout's clock is real time (a Stopwatch) and
  /// its countdown a Timer: on a device both are real; on the host the
  /// test's fake timers are advanced as well.
  Future<void> _step(WidgetTester tester, List<List<double>?>? pose, int w,
      int h, int dtMs) async {
    _pose = pose;
    final asked = detections;
    camera.emit(w, h);
    final dt = Duration(milliseconds: dtMs);
    if (tester.binding is LiveTestWidgetsFlutterBinding) {
      await tester.pump();
      // A slow simulator must not drop frames or pair a frame with the next
      // pose: wait (bounded) until the app has asked the detector about this
      // frame before moving on. The app's frame path is unchanged.
      await tester.runAsync(() async {
        for (var i = 0; i < 30 && detections == asked; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
    } else {
      await tester.pump(dt);
    }
    await tester.runAsync(() => Future<void>.delayed(dt));
  }

  /// Plays [clip] at its frame times.
  Future<void> play(WidgetTester tester, E2eClip clip) async {
    final w = clip.view.width.round(), h = clip.view.height.round();
    for (var i = 0; i < clip.tMs.length; i++) {
      final dt = i + 1 < clip.tMs.length ? clip.tMs[i + 1] - clip.tMs[i] : 133;
      await _step(tester, clip.frames[i], w, h, dt);
    }
    _pose = null;
  }

  /// Plays [clip] in a loop until [until] (the countdown accepting reps),
  /// at most [maxMs]: a person moving in place before the set starts.
  /// Returns the index of the last frame played.
  Future<int> lead(WidgetTester tester, E2eClip clip, bool Function() until,
      {int maxMs = 20000}) async {
    final w = clip.view.width.round(), h = clip.view.height.round();
    var t = 0, last = 0;
    for (var i = 0; t < maxMs && !until(); i = (i + 1) % clip.tMs.length) {
      final dt = i + 1 < clip.tMs.length ? clip.tMs[i + 1] - clip.tMs[i] : 133;
      await _step(tester, clip.frames[i], w, h, dt);
      t += dt;
      last = i;
    }
    return last;
  }
}
