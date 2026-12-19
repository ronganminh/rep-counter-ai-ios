import '../domain/set_metric.dart';
import '../domain/workout_summary.dart';
import '../domain/workout_mode.dart';
import '../../routine/domain/routine_preset.dart';

class WorkoutRecord {
  const WorkoutRecord({
    required this.id,
    required this.exerciseId,
    required this.exerciseName,
    required this.startedAt,
    required this.durationSeconds,
    required this.reps,
    required this.sets,
    required this.targetReps,
    required this.poseFrames,
    required this.readyFrames,
    required this.lostFrames,
    WorkoutMode? mode,
    this.challengeSeconds,
    this.aiFeedback,
    this.quality,
    this.repDetails,
    this.routine,
    this.partial = false,
    this.manual = false,
    this.restAvgSeconds,
  }) : _mode = mode;

  /// Số liệu chất lượng lấy từ `WorkoutSummary`.
  ///
  /// Tách riêng và cho phép null vì bản ghi cũ lưu trước khi có phần này vẫn
  /// phải đọc lại được — đó là lý do `fromJson` không bắt buộc trường này.
  factory WorkoutRecord.fromSummary({
    required WorkoutSummary summary,
    required String exerciseName,
    required int durationSeconds,
    int? targetReps,
    required int poseFrames,
    required int readyFrames,
    required int lostFrames,
    WorkoutMode? mode,
    int? challengeSeconds,
    String? aiFeedback,
    RoutineSnapshot? routine,
  }) =>
      WorkoutRecord(
        id: summary.id,
        exerciseId: summary.exerciseId,
        exerciseName: exerciseName,
        startedAt: summary.startedAt,
        durationSeconds: durationSeconds,
        reps: summary.totalReps,
        sets: summary.sets.length,
        targetReps: targetReps,
        poseFrames: poseFrames,
        readyFrames: readyFrames,
        lostFrames: lostFrames,
        mode: mode,
        challengeSeconds: challengeSeconds,
        aiFeedback: aiFeedback,
        routine: routine,
        restAvgSeconds: restBetweenSets(summary.sets),
        quality: WorkoutQuality.fromSummary(summary),
        repDetails: [
          for (final set in summary.sets)
            for (final rep in set.reps)
              if (rep.valid)
                StoredRep(
                    seconds: rep.durationSeconds,
                    setIndex: set.index,
                    flagged: rep.flagged,
                    qualityFlags: rep.flags.map((flag) => flag.name).toList())
        ],
      );

  final String id;
  final String exerciseId;
  final String exerciseName;
  final DateTime startedAt;
  final int durationSeconds;
  final int reps;
  final int sets;
  final int? targetReps;
  final int poseFrames;
  final int readyFrames;
  final int lostFrames;
  final WorkoutMode? _mode;
  final int? challengeSeconds;
  final String? aiFeedback;
  final WorkoutQuality? quality;
  final RoutineSnapshot? routine;

  /// Saved from a recovered draft (F-4/W-5): the workout ended before
  /// Finish, so it has counted reps but no form data.
  final bool partial;

  /// Logged by hand (W-4): no camera, so no form data, and never counted
  /// toward timed challenges or personal bests.
  final bool manual;

  /// Optional local-only timing detail; legacy records remain readable.
  final List<StoredRep>? repDetails;

  /// BR-05: average rest between sets in whole seconds, measured from the
  /// rep timestamps of the workout (end of a set's last rep to the start of
  /// the next set's first rep). Null when it cannot be measured: one set,
  /// manual or resumed workouts, legacy records, or a gap over
  /// [maxMeasuredRestSeconds] (the workout was paused or left).
  final int? restAvgSeconds;

  static const maxMeasuredRestSeconds = 600;

  /// Average rest between [summarySets] from their rep timestamps, or null
  /// when it cannot be measured (see [restAvgSeconds]).
  static int? restBetweenSets(List<SetMetric> summarySets) {
    final sets = [
      for (final set in summarySets)
        if (set.reps.isNotEmpty) set
    ]..sort((a, b) => a.index.compareTo(b.index));
    if (sets.length < 2) return null;
    var total = 0.0;
    for (var i = 1; i < sets.length; i++) {
      final gap =
          (sets[i].startedAt - sets[i - 1].endedAt).inMilliseconds / 1000;
      if (!gap.isFinite || gap <= 0 || gap > maxMeasuredRestSeconds) {
        return null;
      }
      total += gap;
    }
    return (total / (sets.length - 1)).round();
  }

  /// BR-05: counted reps per set (set 1 first), from [repDetails]. Null
  /// when there is no per-rep detail, or when it does not add up to [reps]
  /// (a resumed workout keeps detail only for the reps after resuming).
  List<int>? get setReps {
    final details = repDetails;
    if (details == null || details.isEmpty) return null;
    var last = 0;
    for (final r in details) {
      if (r.setIndex > last) last = r.setIndex;
    }
    final out = List<int>.filled(last, 0);
    for (final r in details) {
      out[r.setIndex - 1]++;
    }
    return out.fold<int>(0, (a, b) => a + b) == reps ? out : null;
  }

  /// Old records did not store a mode. Infer it from their existing goal fields
  /// instead of rewriting history semantics.
  WorkoutMode get mode => _mode ??
      (challengeSeconds != null
          ? WorkoutMode.timed
          : targetReps != null
              ? WorkoutMode.targetReps
              : WorkoutMode.free);

  bool get completedTimedChallenge =>
      mode == WorkoutMode.timed &&
      challengeSeconds != null &&
      durationSeconds >= challengeSeconds!;

  bool get goalReached => targetReps != null && reps >= targetReps!;
  int get placementScore => poseFrames == 0
      ? 0
      : ((readyFrames / poseFrames) * 100).round().clamp(0, 100);

  Map<String, dynamic> toJson() => {
        'id': id,
        'exercise_id': exerciseId,
        'exercise_name': exerciseName,
        'started_at': startedAt.toUtc().toIso8601String(),
        'duration_seconds': durationSeconds,
        'reps': reps,
        'sets': sets,
        'target_reps': targetReps,
        'mode': mode.name,
        if (challengeSeconds != null) 'challenge_seconds': challengeSeconds,
        'pose_frames': poseFrames,
        'ready_frames': readyFrames,
        'lost_frames': lostFrames,
        if (aiFeedback != null) 'ai_feedback': aiFeedback,
        if (quality != null) 'quality': quality!.toJson(),
        if (routine != null) 'routine': routine!.toJson(),
        if (repDetails != null)
          'rep_details': repDetails!.map((r) => r.toJson()).toList(),
        if (repDetails != null) 'rep_details_version': 2,
        if (partial) 'partial': true,
        if (manual) 'source': 'manual',
        if (restAvgSeconds != null) 'rest_avg_sec': restAvgSeconds,
      };

  /// Aggregate workout fields only. API contract metadata such as
  /// schema_version/consent_version is owned by AiFeedbackService.
  Map<String, dynamic> toAiPayload() => {
        'exercise': exerciseId,
        'duration_seconds': durationSeconds,
        'reps': reps,
        'sets': sets,
        'target_reps': targetReps,
        // Workout mode/challenge metadata is local product state. Keep the
        // shared AI contract v2 unchanged until backend support is versioned.
        'goal_reached': goalReached,
        'placement_score': placementScore,
        'pose_frames': poseFrames,
        'pose_lost_frames': lostFrames,
        // Nếu chưa có số liệu chất lượng thì KHÔNG gửi khoá rỗng: backend phân
        // biệt được "chưa đo" với "đo ra 0", và prompt §9.4 yêu cầu nói rõ khi
        // dữ liệu không đủ thay vì đoán.
        if (quality != null) ...quality!.toAiPayload(),
      };

  WorkoutRecord copyWith({String? aiFeedback}) => WorkoutRecord(
        id: id,
        exerciseId: exerciseId,
        exerciseName: exerciseName,
        startedAt: startedAt,
        durationSeconds: durationSeconds,
        reps: reps,
        sets: sets,
        targetReps: targetReps,
        poseFrames: poseFrames,
        readyFrames: readyFrames,
        lostFrames: lostFrames,
        mode: mode,
        challengeSeconds: challengeSeconds,
        aiFeedback: aiFeedback ?? this.aiFeedback,
        quality: quality,
        repDetails: repDetails,
        routine: routine,
        partial: partial,
        manual: manual,
        restAvgSeconds: restAvgSeconds,
      );

  factory WorkoutRecord.fromJson(Map<String, dynamic> j) {
    final target = (j['target_reps'] as num?)?.toInt();
    final challenge = (j['challenge_seconds'] as num?)?.toInt();
    return WorkoutRecord(
      id: j['id'] as String,
      exerciseId: j['exercise_id'] as String,
      exerciseName: j['exercise_name'] as String,
      startedAt: DateTime.parse(j['started_at'] as String).toLocal(),
      durationSeconds: (j['duration_seconds'] as num).toInt(),
      reps: (j['reps'] as num).toInt(),
      sets: (j['sets'] as num).toInt(),
      targetReps: target,
      mode: _readMode(j['mode'], target, challenge),
      challengeSeconds: challenge,
      poseFrames: (j['pose_frames'] as num?)?.toInt() ?? 0,
      readyFrames: (j['ready_frames'] as num?)?.toInt() ?? 0,
      lostFrames: (j['lost_frames'] as num?)?.toInt() ?? 0,
      aiFeedback: j['ai_feedback'] as String?,
      repDetails: _readRepDetails(j),
      quality: _readQuality(j['quality']),
      routine: _readRoutine(j['routine']),
      partial: j['partial'] == true,
      manual: j['source'] == 'manual',
      restAvgSeconds: _readRest(j['rest_avg_sec']),
    );
  }

  static WorkoutMode? _readMode(
    Object? value,
    int? targetReps,
    int? challengeSeconds,
  ) {
    if (value is String) {
      for (final mode in WorkoutMode.values) {
        if (mode.name == value) return mode;
      }
    }
    if (challengeSeconds != null) return WorkoutMode.timed;
    if (targetReps != null) return WorkoutMode.targetReps;
    return null;
  }

  static int? _readRest(Object? value) =>
      value is num && value.isFinite && value > 0 ? value.round() : null;

  static RoutineSnapshot? _readRoutine(Object? value) {
    try {
      return value == null
          ? null
          : RoutineSnapshot.fromJson(value as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static WorkoutQuality? _readQuality(Object? value) {
    try {
      return value == null
          ? null
          : WorkoutQuality.fromJson(value as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static List<StoredRep>? _readRepDetails(Map<String, dynamic> json) {
    try {
      final version = json['rep_details_version'] ?? 1;
      if (version is! int || version > 2 || version < 1) return null;
      final raw = json['rep_details'];
      if (raw == null) return null;
      final reps = (raw as List)
          .map((r) => StoredRep.fromJson(r as Map<String, dynamic>))
          .toList();
      // Reject the optional detail as a whole: skipping a bad rep would shift
      // all subsequent rep numbers. Aggregate data remains readable.
      var previousSet = 0;
      for (final rep in reps) {
        if (rep.setIndex < previousSet) return null;
        previousSet = rep.setIndex;
      }
      return reps;
    } catch (_) {
      return null;
    }
  }
}

/// Phần chất lượng của buổi tập, rút gọn từ `WorkoutSummary` để lưu và gửi AI.
class WorkoutQuality {
  const WorkoutQuality({
    required this.flaggedReps,
    required this.avgRepSeconds,
    required this.avgAmplitude,
    required this.amplitudeDropPercent,
    required this.leftRightDiffPercent,
    required this.qualityScore,
    required this.rangeOfMotion,
    required this.cadenceConsistency,
    required this.leftRightBalance,
    required this.poseAlignment,
    required this.hasEnoughData,
  });

  final int flaggedReps;
  final double avgRepSeconds;
  final double avgAmplitude;
  final double amplitudeDropPercent;
  final double leftRightDiffPercent;
  final int qualityScore;
  final int rangeOfMotion;
  final int cadenceConsistency;
  final int leftRightBalance;
  final int poseAlignment;

  /// false khi quá ít rep để kết luận. UI và AI phải nói rõ thay vì hiện số.
  final bool hasEnoughData;

  factory WorkoutQuality.fromSummary(WorkoutSummary s) => WorkoutQuality(
        flaggedReps: s.flaggedReps,
        avgRepSeconds: _r(s.averageRepSeconds),
        avgAmplitude: _r(s.averageAmplitude),
        amplitudeDropPercent: _r(s.amplitudeDropPercent),
        leftRightDiffPercent: _r(s.leftRightDifferencePercent),
        qualityScore: s.score.overall,
        rangeOfMotion: s.score.rangeOfMotion,
        cadenceConsistency: s.score.cadenceConsistency,
        leftRightBalance: s.score.leftRightBalance,
        poseAlignment: s.score.poseAlignment,
        hasEnoughData: s.score.hasEnoughData,
      );

  static double _r(double v) => v.isFinite ? (v * 10).roundToDouble() / 10 : 0;

  Map<String, dynamic> toJson() => {
        'flagged_reps': flaggedReps,
        'avg_rep_sec': avgRepSeconds,
        'avg_amplitude': avgAmplitude,
        'amplitude_drop_percent': amplitudeDropPercent,
        'left_right_diff_percent': leftRightDiffPercent,
        'quality_score': qualityScore,
        'range_of_motion': rangeOfMotion,
        'cadence_consistency': cadenceConsistency,
        'left_right_balance': leftRightBalance,
        'pose_alignment': poseAlignment,
        'has_enough_data': hasEnoughData,
      };

  /// Chỉ những trường AI thật sự cần để viết nhận xét (§9.2).
  Map<String, dynamic> toAiPayload() => {
        'flagged_reps': flaggedReps,
        'avg_rep_sec': avgRepSeconds,
        'avg_amplitude': avgAmplitude,
        'amplitude_drop_percent': amplitudeDropPercent,
        'left_right_diff_percent': leftRightDiffPercent,
        'quality_score': qualityScore,
        'has_enough_data': hasEnoughData,
      };

  factory WorkoutQuality.fromJson(Map<String, dynamic> j) {
    final completeScore = const [
      'quality_score',
      'range_of_motion',
      'cadence_consistency',
      'left_right_balance',
      'pose_alignment',
    ].every((key) => j[key] is num);
    return WorkoutQuality(
      flaggedReps: (j['flagged_reps'] as num?)?.toInt() ?? 0,
      avgRepSeconds: (j['avg_rep_sec'] as num?)?.toDouble() ?? 0,
      avgAmplitude: (j['avg_amplitude'] as num?)?.toDouble() ?? 0,
      amplitudeDropPercent:
          (j['amplitude_drop_percent'] as num?)?.toDouble() ?? 0,
      leftRightDiffPercent:
          (j['left_right_diff_percent'] as num?)?.toDouble() ?? 0,
      qualityScore: (j['quality_score'] as num?)?.toInt() ?? 0,
      rangeOfMotion: (j['range_of_motion'] as num?)?.toInt() ?? 0,
      cadenceConsistency: (j['cadence_consistency'] as num?)?.toInt() ?? 0,
      leftRightBalance: (j['left_right_balance'] as num?)?.toInt() ?? 0,
      poseAlignment: (j['pose_alignment'] as num?)?.toInt() ?? 0,
      // A legacy/partial payload may contain a few score fields but not the
      // complete deterministic breakdown. Missing is unknown, never zero.
      hasEnoughData:
          (j['has_enough_data'] as bool? ?? false) && completeScore,
    );
  }
}

/// No image or landmark data; only measured duration and set membership.
class StoredRep {
  const StoredRep(
      {required this.seconds,
      required this.setIndex,
      required this.flagged,
      this.qualityFlags});
  final double seconds;
  final int setIndex;
  final bool flagged;

  /// Null = legacy unknown; empty = engine checked and found no flags.
  /// Preserve unknown flag names for forward compatibility.
  final List<String>? qualityFlags;
  bool get tooFast => qualityFlags?.contains('tooFast') == true;
  Map<String, dynamic> toJson() => {
        'seconds': seconds,
        'set': setIndex,
        'flagged': flagged,
        if (qualityFlags != null) 'flags': qualityFlags,
      };
  factory StoredRep.fromJson(Map<String, dynamic> j) {
    final seconds = (j['seconds'] as num).toDouble();
    final set = j['set'] as num;
    if (!seconds.isFinite ||
        seconds <= 0 ||
        !set.isFinite ||
        set < 1 ||
        set != set.toInt()) {
      throw const FormatException('Invalid rep timing or set');
    }
    final rawFlags = j['flags'];
    final flags = rawFlags is List && rawFlags.every((f) => f is String)
        ? rawFlags.cast<String>().toList()
        : null;
    return StoredRep(
        seconds: seconds,
        setIndex: set.toInt(),
        flagged:
            (j['flagged'] as bool? ?? false) || (flags?.isNotEmpty ?? false),
        qualityFlags: flags);
  }
}
