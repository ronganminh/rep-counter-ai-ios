# BR-02 · Không hứa tính năng chưa có + link membership (ST-01, NT-01) — brief Dev

**Ưu tiên** P0 · **Ước lượng** S (1 PR) · **Phụ thuộc** DN-2 (chỉ ảnh hưởng nhãn bài) · **Rủi ro store** Apple 2.1 (App Completeness), 2.3.1 (mô tả không đúng); Play Deceptive Behavior

## Vấn đề (đã kiểm trên `main` @ `9b02d53`)
1. **QA-09 vẫn mở.**
   - Vị trí: onboarding trang 1 (`features/legal/onboarding_page.dart:88`), khoá `legacyOnboardingPageStartPushUpsSquats`.
   - EN: "Start with push-ups. Squats, sit-ups and more are coming."
   - VI: "Bắt đầu với hít đất. Squat, gập bụng và nhiều bài khác sắp có."
   - Màn đầu tiên reviewer thấy lại hứa một tính năng chưa có.
2. **QA-10 vẫn mở.** `repcoach://membership` → `LinkFallback(AppTab.profile)` (`app/app_link.dart:162-163`). Người dùng bị chuyển tab mà không có lời giải thích. Billing đang tắt nên không có màn membership.
3. Các khoá "coming soon" khác đang được code dùng (grep ARB ∩ `l10n.*` trong `lib/`, 2026-12-17):
   - `legacyExercisePickerComingSoon` ("COMING SOON")
   - `legacyExercisePickerExerciseComingSoon` ("This exercise is coming soon.")

   Hai khoá này thuộc D-28 (CONFIRMED) và v1 đã được duyệt với chúng, nên **giữ nguyên** trong PR này. Chỉ ghi lại; PM theo dõi ở ST-03. Dev chạy lại grep, kể cả chuỗi `S` viết tay và `context.tr`, rồi liệt kê kết quả trong PR.

## Phạm vi
1. Onboarding trang 1: thay bằng khoá **mới** (không sửa giá trị khoá handoff, theo quy ước ARB L-D12/L-D44). Câu đề xuất, owner có thể sửa trong review:
   - EN: "Start with push-ups, counted by your camera. Log any other exercise by hand."
   - VI: "Bắt đầu với hít đất, camera đếm giúp bạn. Các bài khác bạn tự ghi lại."

   VI đánh dấu cần review (D-41). Theo L-D59, 2.0 chỉ đếm push-up, nên giữ câu trên. Chỉ khi curl được bật trước RC mới đổi EN thành "Push-ups and dumbbell curls are counted by your camera. Log any other exercise by hand." và VI tương ứng.
2. Link `membership` khi `ENABLE_BILLING` tắt: xử lý như link không biết.
   - Giữ nguyên tab hiện tại, không đổi màn hình, không hiện "sắp có".
   - Khi billing bật (2.2): mở màn Pro (ngoài phạm vi PR này).

   Cập nhật `deep_link_journey_test` cho hành vi mới.
3. Không đổi màn Exercises (D-28).

## Acceptance criteria
- AC1. Cài mới, EN và VI: onboarding trang 1 không còn từ "coming", "sắp có", "squat", "gập bụng".
- AC2. Câu mới không tràn ở chữ cỡ 2.0 (EN, VI). `large_text_journey_test` pass.
- AC3. `repcoach://membership` khi billing tắt: tab đang mở giữ nguyên, không snackbar/toast, không crash. Khi khởi động lạnh bằng link đó: mở Home.
- AC4. Các link khác trong `deep_link_journey_test` không đổi hành vi.
- AC5. Kiểm tra l10n parity EN/VI pass. File ARB handoff trong `docs/design/` không đổi byte nào.
- AC6. `check_app_store_readiness.py` pass.

## Test
- Widget: onboarding trang 1, EN và VI, khớp chuỗi mới.
- `test/app/app_link_test` (hoặc file tương đương): `membership` + billing off → kết quả "bỏ qua"; billing on → giữ hướng cũ, chờ màn Pro.
- Journey: cập nhật J-04 (`deep_link_journey_test`).

## Ngoài phạm vi (ghi lại cho PM)
- What's New, mô tả store, review notes: owner/PM làm ở ST-03 (`02_RELEASE_PLAN.md` §4.8).

## PR
Tiêu đề gợi ý: `fix(store): onboarding makes no promises; membership link is ignored while billing is off (QA-09, QA-10)`.
