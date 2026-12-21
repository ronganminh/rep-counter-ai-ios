import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/backend/backend_rpc.dart';
import '../../core/config/build_info.dart';
import '../../core/config/feature_flags.dart';
import '../../core/i18n/l10n.dart';
import '../../theme/app_colors.dart';
import '../workout/data/workout_record.dart';

/// Beta exercises (L-D70): a "Count wrong?" report from a TestFlight /
/// staging build. Only numbers: the exercise, what the app counted, what the
/// person counted and an optional camera angle. No video, image or pose.
class BetaFeedbackEntry {
  const BetaFeedbackEntry({
    required this.exerciseId,
    required this.appReps,
    required this.userReps,
    this.cameraAngle,
    required this.createdAt,
  });

  final String exerciseId;
  final int appReps;
  final int userReps;

  /// One of [BetaFeedback.cameraAngles], or null when not given.
  final String? cameraAngle;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
        'exercise_id': exerciseId,
        'app_reps': appReps,
        'user_reps': userReps,
        'camera_angle': cameraAngle,
        'created_at': createdAt.toUtc().toIso8601String(),
      };

  static BetaFeedbackEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['exercise_id'], app = json['app_reps'];
    final user = json['user_reps'], at = json['created_at'];
    if (id is! String || app is! int || user is! int || at is! String) {
      return null;
    }
    final angle = json['camera_angle'];
    return BetaFeedbackEntry(
      exerciseId: id,
      appReps: app,
      userReps: user,
      cameraAngle: angle is String ? angle : null,
      createdAt: DateTime.tryParse(at) ?? DateTime.now(),
    );
  }
}

abstract final class BetaFeedback {
  static const cameraAngles = ['front', 'side', 'diagonal'];
  static const maxReps = 10000;

  /// The result screen offers "Count wrong?" for a camera-counted workout in
  /// a build with `ENABLE_BETA_EXERCISES` (never in production).
  static bool offerFor(WorkoutRecord r) =>
      FeatureFlags.enableBetaExercises &&
      !r.manual &&
      FeatureFlags.usesCamera(r.exerciseId);
}

/// Reports kept on this device (newest last, at most [limit]).
class BetaFeedbackStore {
  BetaFeedbackStore({this.limit = 200});

  static const key = 'beta_feedback_v1';
  final int limit;

  Future<List<BetaFeedbackEntry>> all() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(key);
      if (raw == null) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [
        for (final e in list)
          if (BetaFeedbackEntry.fromJson(e) case final BetaFeedbackEntry x) x
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<void> add(BetaFeedbackEntry e) async {
    final prefs = await SharedPreferences.getInstance();
    final list = [...await all(), e];
    final kept = list.length > limit ? list.sublist(list.length - limit) : list;
    await prefs.setString(
        key, jsonEncode([for (final x in kept) x.toJson()]));
  }
}

/// Sends a report to `beta_feedback_add` (`supabase/contracts/beta_feedback.json`).
class BetaFeedbackApi {
  BetaFeedbackApi(this._rpc);

  final BackendRpc _rpc;

  Future<void> send(BetaFeedbackEntry e,
          {String? appVersion, String? platform}) =>
      _rpc.rpc('beta_feedback_add', {
        'p_exercise_id': e.exerciseId,
        'p_app_reps': e.appReps,
        'p_user_reps': e.userReps,
        'p_camera_angle': e.cameraAngle,
        'p_app_version': appVersion,
        'p_platform': platform,
      });
}

/// Null unless accounts and beta exercises are both on and Supabase is up.
BetaFeedbackApi? createBetaFeedbackApi({BackendRpc? rpc}) {
  const enabled =
      FeatureFlags.enableAccounts && FeatureFlags.enableBetaExercises;
  final r = rpc ?? supabaseBackendRpc(enabled: enabled);
  return r == null ? null : BetaFeedbackApi(r);
}

String? _platform() {
  try {
    if (Platform.isIOS) return 'ios';
    if (Platform.isAndroid) return 'android';
  } catch (_) {}
  return null;
}

/// Saves [e] on this device, then sends it when signed in. Sending never
/// fails the report: offline or signed out, the local copy stays.
Future<void> submitBetaFeedback(BetaFeedbackEntry e,
    {BetaFeedbackStore? store,
    BetaFeedbackApi? api,
    Future<BuildInfo?> Function() buildInfo = BuildInfo.load}) async {
  await (store ?? BetaFeedbackStore()).add(e);
  final remote = api ?? createBetaFeedbackApi();
  if (remote == null) return;
  try {
    final info = await buildInfo();
    await remote.send(e,
        appVersion: info == null ? null : '${info.version}+${info.buildNumber}',
        platform: _platform());
  } on BackendException {
    // Signed out, offline or rejected: the report stays on this device.
  }
}

/// "Count wrong?" on the result screen (beta builds only).
class BetaCountWrongButton extends StatelessWidget {
  const BetaCountWrongButton(
      {super.key, required this.record, this.submit = submitBetaFeedback});

  final WorkoutRecord record;
  final Future<void> Function(BetaFeedbackEntry e) submit;

  Future<String?> _submit(BetaFeedbackEntry e) async {
    await submit(e);
    return null;
  }

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('beta-count-wrong'),
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (_) => BetaFeedbackSheet(record: record, submit: _submit),
          ),
          icon: const Icon(Icons.flag_outlined, size: 20),
          label: Text(context.l10n.betaCountWrong),
        ),
      );
}

class BetaFeedbackSheet extends StatefulWidget {
  const BetaFeedbackSheet(
      {super.key, required this.record, required this.submit, this.sendLabel});

  final WorkoutRecord record;

  /// Saves or sends the report. Returns the message to show (null: the
  /// default thanks), or throws [BetaFeedbackKeepOpen] to keep the sheet.
  final Future<String?> Function(BetaFeedbackEntry e) submit;

  /// The send button's text (default "Send").
  final String? sendLabel;

  @override
  State<BetaFeedbackSheet> createState() => _BetaFeedbackSheetState();
}

class _BetaFeedbackSheetState extends State<BetaFeedbackSheet> {
  final _count = TextEditingController();
  String? _angle;
  bool _sending = false;

  int? get _value {
    final v = int.tryParse(_count.text.trim());
    return v != null && v >= 0 && v <= BetaFeedback.maxReps ? v : null;
  }

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final v = _value;
    if (v == null || _sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final thanks = context.l10n.betaFeedbackThanks;
    final String? message;
    try {
      message = await widget.submit(BetaFeedbackEntry(
        exerciseId: widget.record.exerciseId,
        appReps: widget.record.reps,
        userReps: v,
        cameraAngle: _angle,
        createdAt: DateTime.now(),
      ));
    } on BetaFeedbackKeepOpen catch (e) {
      if (mounted) setState(() => _sending = false);
      if (e.message != null) {
        messenger?.showSnackBar(SnackBar(content: Text(e.message!)));
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger?.showSnackBar(SnackBar(content: Text(message ?? thanks)));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final labels = {
      'front': l.betaAngleFront,
      'side': l.betaAngleSide,
      'diagonal': l.betaAngleDiagonal,
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.betaFeedbackTitle,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(l.betaFeedbackAppCounted(widget.record.reps),
                style: const TextStyle(color: AppColors.text2)),
            const SizedBox(height: 16),
            TextField(
              key: const Key('beta-your-count'),
              controller: _count,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(5),
              ],
              decoration: InputDecoration(labelText: l.betaFeedbackYourCount),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            Text(l.betaFeedbackAngle,
                style: const TextStyle(color: AppColors.text2)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final a in BetaFeedback.cameraAngles)
                ChoiceChip(
                  key: Key('beta-angle-$a'),
                  label: Text(labels[a]!),
                  selected: _angle == a,
                  onSelected: (on) => setState(() => _angle = on ? a : null),
                ),
            ]),
            const SizedBox(height: 12),
            Text(l.betaFeedbackNote,
                style: const TextStyle(fontSize: 12, color: AppColors.text3)),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('beta-send'),
                onPressed: _value == null || _sending ? null : _send,
                child: _sending
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(widget.sendLabel ?? l.betaFeedbackSend),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thrown by a [BetaFeedbackSheet.submit] that wants the sheet to stay open
/// (e.g. the upload failed and the tester may retry), with a message.
class BetaFeedbackKeepOpen implements Exception {
  const BetaFeedbackKeepOpen([this.message]);
  final String? message;
}
