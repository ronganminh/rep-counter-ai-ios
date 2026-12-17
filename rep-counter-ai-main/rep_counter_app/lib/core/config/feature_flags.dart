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

class FeatureFlags {
  const FeatureFlags._();

  /// Chỉ hiện push-up trong danh sách bài tập.
  static const bool enableAllExercises =
      bool.fromEnvironment('ENABLE_ALL_EXERCISES', defaultValue: false);

  /// Gửi tổng hợp buổi tập cho AI. Tắt ở Phase 0-3 vì backend chưa có.
  static const bool enableAiFeedback =
      bool.fromEnvironment('ENABLE_AI_FEEDBACK', defaultValue: false);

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

  /// Bài mới của plan 11 (docs/implementation/11_EXERCISE_ENGINES.md) đã có
  /// profile nhưng chưa phát hành: không hiện ở bất kỳ màn nào của bản store
  /// (thêm mục tiêu kế hoạch, hiệu chỉnh trong Cài đặt) cho tới khi chủ dự án
  /// mở. Danh sách bài tập vẫn hiện thẻ "Sắp ra mắt" như trước.
  static const Set<String> preReleaseExerciseIds = {
    'squat',
    'situp',
    'jumping_jack',
  };

  /// Bài [id] có được hiện ở các màn ngoài danh sách bài tập không.
  static bool showsExercise(String id) =>
      enableAllExercises || !preReleaseExerciseIds.contains(id);

  /// Id các bài hiện trên màn hình chính.
  static Set<String> get visibleExerciseIds => {
        mvpExerciseId,
        if (enablePullUp) 'pull_up',
      };
}
