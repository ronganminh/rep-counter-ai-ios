// Scenario E (L-D74): the beta uploader with a fake server and a transfer
// that never runs, so a queued session costs no R2 traffic.

import 'dart:async';
import 'dart:io';

import 'package:rep_counter_app/features/beta/beta_clip.dart';
import 'package:rep_counter_app/features/beta/beta_upload.dart';
import 'package:rep_counter_app/features/workout/data/workout_record.dart';

class FakeBetaUploadApi implements BetaUploadApi {
  final calls = <Map<String, Object?>>[];

  @override
  Future<Map<String, Object?>> call(Map<String, Object?> body) async {
    calls.add(body);
    return {'error': 'e2e_fake'};
  }
}

/// Wi-Fi + charging never met: jobs stay "waiting".
class HeldConditions implements BetaUploadConditions {
  @override
  Future<bool> ok({required bool wifiAndCharging}) async => false;
  @override
  Stream<void> get changes => const Stream.empty();
}

class IdleTransfer implements BetaPartTransfer {
  @override
  Future<void> start() async {}
  @override
  Future<Set<String>> active() async => {};
  @override
  Future<bool> enqueue(BetaPartTask task) async => false;
  @override
  Future<void> cancel(String sessionId) async {}
  @override
  Stream<BetaPartEvent> get events => const Stream.empty();
}

const fakeSessionId = 'e2e-session-1';

/// A recorded session (a small file standing in for the video) handed to
/// [uploader] as the result page does after "Send".
Future<BetaQueueResult> queueFakeSession(BetaUploader uploader,
    {required String exerciseId}) async {
  final file = File('${Directory.systemTemp.path}/$fakeSessionId.mp4');
  await file.writeAsBytes(List.filled(1024, 0));
  final clip = BetaClipFile(
      id: fakeSessionId,
      path: file.path,
      exerciseId: exerciseId,
      duration: const Duration(seconds: 30),
      quality: BetaClipQuality.hd);
  final record = WorkoutRecord(
      id: 'e2e-record-1',
      exerciseId: exerciseId,
      exerciseName: exerciseId,
      startedAt: DateTime.now(),
      durationSeconds: 30,
      reps: 2,
      sets: 1,
      targetReps: null,
      poseFrames: 200,
      readyFrames: 190,
      lostFrames: 0);
  return uploader.enqueue(clip, record: record, userReps: 2);
}
