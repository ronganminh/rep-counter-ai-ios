# BR-04 · Onboarding 60 giây (ON-01) — brief Dev

**Ưu tiên** P0 (tiêu chí M3 của 2.0) · **Ước lượng** M (2 PR: A đo, B cắt bước) · **Phụ thuộc** #134 (tập camera 2.0 = push-up; curl sau cờ `ENABLE_CURL_CAMERA`, L-D59), #135 (câu onboarding mới) · **Rủi ro store** 5.1.1(iv): màn quyền camera **không được đổi**; 5.1.1(v)/D-11: không ép đăng ký

Chiến lược: `docs/product/04_PRODUCT_STRATEGY.md` §5–6.

## Mục tiêu
Cài mới, không đăng ký: từ lúc mở app tới khi HUD đếm rep đầu tiên **≤ 60 s** (trung vị) trên máy thật. Đo bằng đồng hồ của QA, có số liệu do app ghi lại để đối chiếu.

## Luồng hiện tại (rà code trên `main` @ `9b02d53`; Dev xác nhận trong PR A)
1. `OnboardingPage`: 3 trang, có Skip → lưu `onboarding_v1`.
2. `AppShell` Home → nút Train (giữa).
3. Train sheet (`plan_today_sheet.dart`) → bài / tập tự do.
4. `GoalSetupContent`: chọn mục tiêu hoặc tự do → Start.
5. `CameraPage`: màn giải thích (Continue) → prompt hệ điều hành → camera.
6. Đặt người vào khung → bấm bắt đầu (`requestStart`) → ổn định 1,5 s → đếm ngược 3 s → đếm rep (`workout_controller.dart:465-500`).

## PR A · Đo (không đổi hành vi)
1. `ActivationTimer` (mới, ví dụ `lib/features/onboarding/activation_timer.dart`) ghi các mốc thời gian **chỉ trên máy**, chỉ ghi ở lần cài đầu tiên:
   - `app_open`: lần đầu `main` chạy;
   - `onboarding_done`;
   - `camera_explainer_shown`;
   - `camera_permission_result`;
   - `camera_preview`;
   - `placement_ready`;
   - `first_rep`.

   Thời gian lấy từ đồng hồ monotonic, tính từ `app_open`. Lưu vào SharedPreferences (key `activation_v1`). Lần sau không ghi nữa.

   Giới hạn khi đọc số (ghi theo QA review #142):
   - Đồng hồ bắt đầu khi `main()` của Dart chạy, nên không tính thời gian khởi động native (khoảng 0,5–2 s). Thời gian thật từ lúc chạm icon dài hơn số ghi một chút; khi kiểm "≤ 60 s" trên máy thật, dùng ngưỡng nội bộ ≤ 58 s.
   - Chỉ đo trong một lần chạy app. Nếu người dùng đóng app sau onboarding rồi mở lại, bản ghi dừng ở mốc cuối và không có `first_rep`; đó là bình thường, không phải lỗi.
   - "Xoá dữ liệu" trong Settings xoá luôn `activation_v1`. Gate production từ chối mọi `SHOW_*` bật.
2. Lấy `first_rep` từ `WorkoutUiState` bằng listener, giống cách draft F-4 (L-D17). **Không** sửa `_onFrame`, `_consumePose`, `_handle`, `rep_counter.dart` (R-01).
3. Hiển thị: một dòng trong Settings › About, chỉ ở bản `diag` hoặc khi `--dart-define=SHOW_ACTIVATION_TIMER=true` (mặc định off; thêm vào `check_flag_defaults`). Bản store không hiện gì.
4. **Không gửi dữ liệu này đi đâu.** App Privacy không đổi; ghi rõ trong PR.

## PR B · Cắt bước thừa
1. **Đường thẳng từ onboarding.**
   - Trang cuối onboarding có nút chính "Start my first push-up" / "Tập hít đất đầu tiên". Nút này mở thẳng `CameraPage(push_up)` ở chế độ tập tự do, bỏ qua Home, Train sheet và GoalSetup.
   - Nút phụ "Explore the app" / "Xem ứng dụng" → Home, như hiện nay.
   - Skip ở các trang trước giữ nguyên.
2. **Buổi đầu tiên không hỏi mục tiêu.** Khi chưa có bản ghi nào, Train sheet → bài đếm bằng camera (push-up; curl nếu bật cờ) mở camera ở chế độ tự do; màn chọn mục tiêu xuất hiện từ buổi thứ hai. Có test.
3. **Không chen gì vào trước rep đầu tiên**, kể cả khi bật cờ:
   - không màn đăng nhập/gate tài khoản;
   - không consent AI;
   - không màn nhắc lịch / quyền thông báo;
   - không hiệu chuẩn bắt buộc.

   Hiệu chuẩn (calibration), nếu có, phải là lựa chọn và không chặn đếm.
4. **Màn đặt máy rõ cho push-up** (và curl, chỉ hiện khi `ENABLE_CURL_CAMERA` bật), trên chính màn camera, trước khi "ready":
   - hình minh hoạ vị trí máy;
   - một câu có khoảng cách và độ cao. Dùng `setupHint` hiện có làm gốc; mỗi bài tối đa 2 dòng, EN/VI;
   - trạng thái đặt người (quá xa / thiếu tay / nghiêng) dùng phản hồi placement hiện có, không đổi ngưỡng.

   Trang 2 onboarding ("đặt máy") hiện hình của push-up.
5. **Không đổi:**
   - màn giải thích quyền camera (một nút Continue, không Back trên iOS, Back được trên Android theo L-D42), prompt hệ điều hành, màn khi quyền tắt (L-D24, L-D38);
   - ngưỡng engine, 1,5 s ổn định, đếm ngược 3 s.

   Nếu muốn rút đếm ngược thì làm PR riêng, có replay.

## Acceptance criteria
- AC1. Cài mới → onboarding → "Start my first push-up": **≤ 3 lần chạm** của người dùng tới khung camera: (1) Skip hoặc tới trang cuối, (2) nút chính, (3) Continue trên màn giải thích. Prompt hệ điều hành không tính.
- AC2. Không có màn nào khác chen vào luồng AC1 với mọi tổ hợp cờ staging (accounts, AI Coach v2, inbox…). Journey test với defines staging.
- AC3. Buổi đầu không có GoalSetup; buổi thứ hai có (test).
- AC4. Màn camera trước "ready" hiện hình + câu hướng dẫn riêng cho push-up (và curl khi bật cờ), EN và VI. Chữ cỡ 2.0 không tràn. Có nhãn cho screen reader.
- AC5. `ActivationTimer` ghi đủ 7 mốc theo thứ tự ở journey (fake camera, fake rep). Không ghi lại ở lần mở thứ hai. Không có request mạng nào (test bằng fake http client).
- AC6. Các journey hiện có pass: J-01, J-02 (camera 5.1.1(iv)), J-03. `check_app_store_readiness.py` pass. Replay CI baseline không đổi.
- AC7. Trên máy thật (QA, BR-04_QA): trung vị `first_rep` ≤ 60 s.

## Test
- Journey mới `test/qa_journeys/first_rep_journey_test.dart`: cài mới → nút chính → Continue → (fake) cho phép → (fake) rep → `first_rep` có mặt; đếm số lần chạm.
- Widget: trang cuối onboarding (EN, VI, cỡ chữ 2.0); placement help cho push-up, và curl với cờ bật.
- Unit: `ActivationTimer` (thứ tự, chỉ một lần, không mạng).

## PR
- A: `feat(onboarding): activation timer, on device only (ON-01 A)`.
- B: `feat(onboarding): first push-up straight from onboarding; clear phone placement (ON-01 B)`.

Thêm dòng L-D mới cho mỗi PR.
