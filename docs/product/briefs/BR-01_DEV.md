# BR-01 · Camera chỉ mở bài đã qua gate (LIB-01) — brief Dev

**Ưu tiên** P0 · **Ước lượng** S–M (1 PR) · **Phụ thuộc** DN-2 (mặc định **A**: camera chỉ cho push-up) · **Rủi ro store** Apple 2.1 (reviewer mở plan, chạy pull-up, đếm sai)

## Vấn đề (đã kiểm trên `main` @ `9b02d53`)
- Tab Exercises và Home lọc theo `FeatureFlags.visibleExerciseIds` (`feature_flags.dart:45-48`). Bản store chỉ có `push_up`.
- Plan mặc định (`plan/domain/plan_templates.dart:26-42`) có `pull_up`, `curl`, `overhead_extension`, tất cả với tracking camera.
- `startPlanTarget` (`plan/presentation/session_detail_page.dart:30-55`) mở `CameraPage` cho mọi `exerciseId` và không kiểm tra cờ. Hàm này cũng được dùng bởi `plan_overview_page.dart:36` và có thể bởi các thẻ AI Coach (Dev kiểm).
- Pull-up có release gate A8 **BLOCKED** (`feature_flags.dart:31-42`, `test/pull_up_release_gate_test.dart`).

## Phạm vi
1. Thêm **một nguồn duy nhất** `FeatureFlags.cameraExerciseIds` (hoặc mở rộng `visibleExerciseIds`, Dev chọn, nêu lý do trong PR):
   - store: `{push_up}`;
   - thêm `pull_up` khi `enablePullUp`;
   - tất cả bài khi `ENABLE_ALL_EXERCISES`.
2. Khi bài **không** nằm trong tập camera, mọi điểm bắt đầu tập theo plan chạy chế độ ghi tay:
   - target đếm rep → `ManualLogPage`;
   - target tính thời gian → `GuidedTimerPage`.

   Dữ liệu plan **không đổi**: không migration, `tracking` đã lưu giữ nguyên. Đây là quyết định lúc chạy.
3. UI cho biết điều đó trước khi bấm. Session detail, plan overview và Coach week card hiện nhãn "Ghi tay" / "Track by hand" cho các target này (dùng lại chuỗi manual hiện có ở `plan_copy.dart:94` nếu hợp). Không hiện biểu tượng camera.
4. Rà mọi nơi tạo `CameraPage(` ngoài `camera_page.dart`:
   - `main.dart:163`
   - `routine_list_page.dart:97`
   - `plan_today_sheet.dart:61`
   - `goal_setup_page.dart:37`
   - `recovery_page.dart:47`
   - thẻ AI Coach (`coach_today_card.dart`, `coach_apply_sheet.dart`, …)

   Nơi nào có thể nhận bài ngoài tập camera thì đi qua cùng một hàm, ví dụ `startExercise(context, profile, target)`. Riêng `recovery_page`: một draft cũ của bài đã bị khoá không được mở lại camera. Đề xuất: chỉ cho "Save partial" / "Discard".
5. Targets editor (`targets_editor_page.dart:37`): với bài ngoài tập camera, ẩn lựa chọn "Camera" hoặc làm nó không chọn được, kèm lý do ngắn.
6. Không đổi engine, không đổi template plan, không đổi server.

## Acceptance criteria
- AC1. Build không có define nào (store): từ Home › My plan › buổi Full Body B › Start trên `pull_up` → mở màn ghi tay, **không** mở camera, không xin quyền camera.
- AC2. Cùng build: target `push_up` vẫn mở camera như cũ, gồm cả target tính thời gian (`timedChallenge`).
- AC3. Target `push_up` thời gian chạy ở chế độ manual → vẫn là `GuidedTimerPage` (không hồi quy W-4b).
- AC4. Với `--dart-define=ENABLE_PULL_UP=true`: pull-up mở camera.
- AC5. Với `ENABLE_ALL_EXERCISES=true`: mọi bài mở camera như trước PR.
- AC6. Session detail / plan overview hiện nhãn ghi tay cho curl, overhead, pull-up trên build store. Có nhãn cho screen reader. Chạm ≥ 48 dp.
- AC7. Không có đường nào (plan, Train sheet, Coach's pick, Coach apply, recovery, routine, link `repcoach://plan/session/…`) mở `CameraPage` với bài ngoài tập camera. Có test cho từng đường.
- AC8. Bản ghi lưu từ các đường ghi tay có `source: "manual"` (D-18), không tính vào thử thách/bảng xếp hạng.
- AC9. Replay CI: baseline không đổi.

## Test bắt buộc
- Unit: `cameraExerciseIds` theo từng tổ hợp cờ.
- Widget: `startPlanTarget` với push-up / pull-up / curl → loại trang được push (dùng `NavigatorObserver`).
- Widget: session detail hiện nhãn ghi tay (EN, VI); a11y theo bộ test `v2_screens_a11y_test` hiện có.
- Journey (`test/qa_journeys`): Home → My plan → Full Body B → Start pull-up → màn ghi tay; không gọi `permission_handler`.
- Cập nhật `test/pull_up_release_gate_test.dart` nếu cần, để khẳng định pull-up không mở camera trên store qua mọi đường.

## Cập nhật 2026-12-18 (L-D59)
Tập camera store = `{push_up}`; thêm `curl` khi `--dart-define=ENABLE_CURL_CAMERA=true` (mặc định off, đưa vào `check_flag_defaults`). AC1 áp dụng cho curl khi cờ tắt. #134 cần đổi theo.

## Nếu owner chọn khác ở DN-2
- **B** (push-up + curl): thêm `curl` vào tập camera của store. AC1 áp dụng cho pull-up và overhead.
- **C**: brief này vẫn cần làm. Khi một bài qua gate, chỉ việc thêm id vào tập.

## PR
- Tiêu đề gợi ý: `fix(plan): start camera only for released exercises; others track by hand (LIB-01)`.
- Mô tả: liệt kê mọi nơi tạo `CameraPage` đã rà, nơi nào đổi, nơi nào không và vì sao.
