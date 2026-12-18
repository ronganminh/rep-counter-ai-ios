import '../../../core/config/feature_flags.dart';
import '../domain/workout_plan.dart';

/// How a target is tracked in this build (LIB-01).
///
/// [ExerciseTarget.tracking] as saved, except that an exercise outside
/// [FeatureFlags.cameraExerciseIds] is always tracked by hand: the plan keeps
/// its data (no migration) and the camera never opens for an exercise whose
/// counting engine is not released.
TrackingMode effectiveTracking(ExerciseTarget t) =>
    FeatureFlags.usesCamera(t.exerciseId) ? t.tracking : TrackingMode.manual;
