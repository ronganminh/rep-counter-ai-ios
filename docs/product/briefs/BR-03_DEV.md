# BR-03 · Cấu hình production + gate (ST-02) — brief Dev

**Ưu tiên** P0 · **Ước lượng** S (1 PR) · **Phụ thuộc** DN-1 (mặc định **A**) · **Rủi ro store** 2.1: build nộp mà trỏ vào staging, hoặc backend tắt khi review, là bị từ chối

## Vấn đề (đã kiểm trên `main` @ `9b02d53`)
- Chỉ có `dart_defines.staging.example.json`. Không có mẫu production.
- `.gitignore` đã chặn `dart_defines*.json` và cho phép `*.example.json`.
- `tool/check_app_store_readiness.py`:
  - `check_flag_defaults()` chỉ kiểm giá trị mặc định trong code.
  - `check_login_services()` đọc file defines chỉ để kiểm 4.8.
  - Không có gì ngăn một build production dùng URL staging `rvysencgtomkzwgdjaqh`, bật billing/push, hay bật social trái với DN-1.

## Phạm vi
1. Thêm `rep-counter-ai-main/rep_counter_app/dart_defines.production.example.json` theo DN-1 = A:
   - `ENABLE_ACCOUNTS`, `ENABLE_CLOUD_SYNC`, `ENABLE_AI_CREDITS`, `ENABLE_XP`, `ENABLE_AI_COACH_V2` = `"true"`.
   - `ENABLE_SOCIAL`, `ENABLE_INBOX`, `ENABLE_BILLING`, `ENABLE_PUSH` = `"false"`.
   - `ENABLE_AI_FEEDBACK`: Dev kiểm giá trị bản store v1 đang dùng và giữ nguyên, ghi rõ trong PR.
   - `APPLE_SIGN_IN_ENABLED` = `"true"`.
   - `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `GOOGLE_*`: giá trị giữ chỗ dạng `<production …>`. Không có giá trị thật nào, không có secret.
2. Gate mới `check_production_defines(path)` trong `check_app_store_readiness.py`. Chạy khi có `--production-defines=<file>`; CI chạy nó trên file `.example`, với chế độ cho phép giá trị giữ chỗ. Gate fail khi:
   - (a) `SUPABASE_URL` chứa ref staging `rvysencgtomkzwgdjaqh` hoặc không phải `https://…supabase.co`;
   - (b) `ENABLE_BILLING` hoặc `ENABLE_PUSH` = true;
   - (c) cờ nào khác ma trận DN-1. Ma trận để ở **một chỗ** trong script, có chú thích trỏ về `docs/product/03_DECISIONS_NEEDED.md` DN-1;
   - (d) chế độ build thật (không phải example) mà còn giá trị giữ chỗ `<…>`;
   - (e) có `GOOGLE_IOS_CLIENT_ID` mà không có `APPLE_SIGN_IN_ENABLED=true` (dùng lại logic 4.8).
3. `tool/build_ios.sh` (và lệnh build Android nếu có trong tài liệu): khi build với file production, chạy gate trước, fail thì dừng.
4. Tài liệu: thêm mục "Build production" (lệnh build iOS/Android với `--dart-define-from-file`, chạy gate) vào `docs/implementation/05_SUPABASE_SETUP.md` hoặc file runbook mới trong `docs/implementation/`. Không viết giá trị thật.
5. Không tạo project Supabase, không deploy, không đổi secret.

## Acceptance criteria
- AC1. CI: gate pass trên `dart_defines.production.example.json`.
- AC2. Test gate (theo kiểu `test/tool/login_services_gate_test.dart`), mỗi ca dùng một file defines tạm:
  - URL staging → fail;
  - `ENABLE_BILLING=true` → fail;
  - `ENABLE_SOCIAL=true` khi ma trận nói false → fail;
  - chế độ thật còn `<…>` → fail;
  - Google iOS mà thiếu Apple → fail;
  - file hợp lệ → pass.
- AC3. Gate cũ (5.1.1(iv), privacy manifest, flag defaults, 4.8) không đổi kết quả.
- AC4. `git grep` không thấy key hay anon key thật nào trong file mới.
- AC5. Chạy `build_ios.sh` với file production sai thì dừng trước `flutter build`.

## Nếu owner chọn khác ở DN-1
- **B**: ma trận đặt `ENABLE_SOCIAL` và `ENABLE_INBOX` = true.
- **C**: mọi `ENABLE_*` của tài khoản = false. Lúc đó gate (a) và (d) chỉ áp dụng khi có `SUPABASE_URL`.

## PR
Tiêu đề gợi ý: `chore(release): production defines template and gate (ST-02)`.
