/// Công tắc tính năng cho giai đoạn MVP.
///
/// PHẦN 1 của kế hoạch chỉ làm push-up. Hai bài tạ vẫn còn code nhưng bị ẩn khỏi
/// UI thay vì xoá, vì chúng là dữ liệu tham chiếu cho thiết kế tín hiệu: mỗi bài
/// hỏng theo một kiểu keypoint khác nhau, và đó là lý do lõi đếm phải tách rời
/// khỏi cách rút tín hiệu.
///
/// Bật lại bằng `--dart-define=ENABLE_ALL_EXERCISES=true` khi cần thử.
library;

import 'package:flutter/services.dart' show appFlavor;

import '../../exercise.dart' show allExercises;

class FeatureFlags {
  const FeatureFlags._();

  /// Chỉ hiện push-up trong danh sách bài tập.
  static const bool enableAllExercises =
      bool.fromEnvironment('ENABLE_ALL_EXERCISES', defaultValue: false);

  /// Gửi tổng hợp buổi tập cho AI. Tắt ở Phase 0-3 vì backend chưa có.
  static const bool enableAiFeedback =
      bool.fromEnvironment('ENABLE_AI_FEEDBACK', defaultValue: false);

  /// Body check-in (photo) in AI Coach privacy settings. Off: 2.0 does not
  /// show or promise it (PM, BR-02 follow-up). Turned on with its own
  /// consent in a later release.
  static const bool enableBodyPhoto =
      bool.fromEnvironment('ENABLE_BODY_PHOTO', defaultValue: false);

  /// Account UI (A-1, D-12). Off in production until an auth backend is
  /// chosen and configured (docs/implementation/04_AUTH_BACKEND_OPTIONS.md).
  /// Even when on, training never waits for an account.
  static const bool enableAccounts =
      bool.fromEnvironment('ENABLE_ACCOUNTS', defaultValue: false);

  /// Bài duy nhất được hỗ trợ ở MVP.
  static const String mvpExerciseId = 'push_up';

  /// Kéo xà: A8 production release gate hiện vẫn BLOCKED.
  ///
  /// Hai fixture hiện có chỉ có aggregate manual count; còn thiếu coverage,
  /// event-level annotation, production CameraPage replay và real-device
  /// validation. Vì vậy bản `store` không được mở chỉ vì fixture offline pass.
  ///
  /// Bản `diag` vẫn dùng để thu evidence. Ép bật thủ công bằng
  /// `--dart-define=ENABLE_PULL_UP=true` chỉ dành cho validation.
  static bool get enablePullUp =>
      const bool.fromEnvironment('ENABLE_PULL_UP') || appFlavor == 'diag';

  /// Cuốn tạ đơn đếm bằng camera: tắt mặc định ở 2.0 (DN-2, L-D59) vì video
  /// thật của owner mới đạt 61/65 (93,8%) với 2 rep thừa, dưới tiêu chí
  /// ≥ 95% và 0 rep thừa. Code đếm giữ nguyên; bật bằng
  /// `--dart-define=ENABLE_CURL_CAMERA=true` (staging) để test. Khi tắt, curl
  /// trong kế hoạch chạy chế độ ghi tay như các bài khác.
  static const bool enableCurlCamera =
      bool.fromEnvironment('ENABLE_CURL_CAMERA', defaultValue: false);

  /// Bài beta cho TestFlight / staging (L-D70): squat, crunch, jumping jack
  /// mở camera từ thư viện và kế hoạch, thẻ có nhãn BETA, màn kết quả có nút
  /// "Đếm sai?". Production luôn tắt (gate `check_app_store_readiness.py`).
  static const bool enableBetaExercises =
      bool.fromEnvironment('ENABLE_BETA_EXERCISES', defaultValue: false);

  /// Id các bài beta. Chỉ bài đã có profile đếm mới vào [cameraExerciseIds].
  static const Set<String> betaExerciseIds = {'squat', 'situp', 'jumping_jack'};

  /// Gửi clip beta (L-D72): tester đã đồng ý có thể gửi video set đầu của
  /// buổi tập kèm số đếm để cải thiện đếm rep. Chỉ staging / TestFlight;
  /// production luôn tắt (gate `check_app_store_readiness.py`).
  static const bool enableBetaClipUpload =
      bool.fromEnvironment('ENABLE_BETA_CLIP_UPLOAD', defaultValue: false);

  /// Bài [id] đang chạy ở chế độ beta (cờ bật và là bài beta).
  static bool isBeta(String id) =>
      enableBetaExercises && betaExerciseIds.contains(id);

  /// Bài mới của plan 11 (docs/implementation/11_EXERCISE_ENGINES.md) đã có
  /// profile nhưng chưa phát hành: bản store không hiện ở màn nào ngoài danh
  /// sách bài tập (thẻ "Sắp ra mắt"). Bản beta (L-D70) hiện chúng với nhãn
  /// BETA.
  static const Set<String> preReleaseExerciseIds = {
    'squat',
    'situp',
    'jumping_jack',
  };

  /// Bài [id] có được hiện ở các màn ngoài danh sách bài tập không.
  static bool showsExercise(String id) =>
      enableAllExercises ||
      isBeta(id) ||
      !preReleaseExerciseIds.contains(id);

  /// Bài được chọn trực tiếp và đếm bằng camera trong bản store (DN-2,
  /// LIB-01): hít đất. Cuốn tạ đơn khi [enableCurlCamera]; kéo xà khi
  /// [enablePullUp] (gate A8).
  ///
  /// Đây là nguồn duy nhất cho mọi đường vào camera (danh sách bài, Train,
  /// kế hoạch, Coach, deep link, phục hồi buổi dở). Bài ngoài tập này vẫn có
  /// trong kế hoạch nhưng chạy chế độ ghi tay, xem [usesCamera].
  static Set<String> get cameraExerciseIds => {
        mvpExerciseId,
        if (enableCurlCamera) 'curl',
        if (enablePullUp) 'pull_up',
        if (enableBetaExercises)
          for (final p in allExercises)
            if (betaExerciseIds.contains(p.id)) p.id,
      };

  /// Id các bài hiện trên màn hình chính (cùng tập với [cameraExerciseIds]).
  static Set<String> get visibleExerciseIds => cameraExerciseIds;

  /// Bài [id] có được mở camera đếm rep không. `ENABLE_ALL_EXERCISES` mở
  /// camera cho mọi bài như trước.
  static bool usesCamera(String id) =>
      enableAllExercises || cameraExerciseIds.contains(id);
}
