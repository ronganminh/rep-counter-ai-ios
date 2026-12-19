# Checklist máy thật — build staging 2.0.0 (21)

> Build 21 (#150) = build 20 + curl #140, BR-05 B (#145, review 3 câu), BR-05 C (#147, daily pick / week plan), privacy #148 (consent v3, công tắc Daily pick). Trước khi test: G-1 (migration `20261219000100` rồi `ai-request` lên staging) và phần staging của G-7 (pg_cron `purge_ai_daily_pick`) trong `RELEASE_GATES_v2.md`.

Dành cho chủ dự án (TestFlight / Play internal). Cờ theo `dart_defines.staging.example.json`: accounts, sync, credits, XP, social, inbox, **AI Coach v2 bật**; billing, push tắt. Backend staging `rvysencgtomkzwgdjaqh` với `AI_PROVIDER=groq`, không fallback (L-D43).

Ghi cho mỗi dòng: ✅/❌, máy + OS, giờ. **★** = điều kiện nộp store. **iP** = iPhone, **An** = Android, **cả** = cả hai. Tài khoản demo theo `docs/qa/DEMO_ACCOUNTS.md` (chạy `seed_demo_accounts.py --reset` trước, mật khẩu không ghi vào đây).

## 0. Chuẩn bị
- [ ] Settings › About hiện `2.0.0 (21)`; cài mới trên 1 iPhone + 1 Android 13+; thêm 1 Android 11/12 nếu có — cả
- [ ] Airplane mode sẵn; 2 máy cho mục đồng bộ/bạn bè; tài khoản Apple ID thật và Google thật (không dùng tài khoản demo cho D5/D7) — cả
- [ ] Dashboard Supabase mở sẵn: Authentication › Users, bảng `ai_credit_ledger`, `workouts`, logs của `ai-request`

## 1. Đăng nhập ★
| # | Bước | Kỳ vọng | Máy |
|---|---|---|---|
| A1 | Profile › Sign in | Trang welcome có "Continue as guest"; Sign in: nút **Apple trên Google, cùng cỡ 48 dp, kiểu HIG** (L-D47), rồi email/mật khẩu, Forgot password | cả |
| A2 | Continue with Apple (iP, native sheet; thử cả Hide My Email) | Đăng nhập; Profile hiện email (relay nếu ẩn); huỷ sheet → "Sign-in cancelled", không đổi gì | iP |
| A3 | Continue with Apple (An, web flow qua Supabase) | Mở trình duyệt Apple → quay về app bằng `com.ronganminh.repcoach://login-callback` → đăng nhập; bấm Huỷ/Back trong trình duyệt → về app ở trạng thái khách, không treo | An |
| A4 | Continue with Google (iP + An bản release) | Đăng nhập; huỷ → không đổi gì | cả |
| A5 | Email: tạo tài khoản mới (mật khẩu ≥ 10, tick Terms) → mở link email | "Confirm your email" → app mở → "Email confirmed" | cả |
| A6 | Email demo `reviewer-apple@…` / mật khẩu từ seed | Vào thẳng; Home có **Coach's pick**; Progress có 5 buổi; My plan active 6 ngày | cả |
| A7 | Sai mật khẩu; Forgot password → link → mật khẩu mới | Lỗi rõ; "Password updated" | cả |
| A8 | Dashboard: revoke session rồi mở lại app sau khi token hết hạn | Banner "session expired"; tập/lịch sử vẫn chạy | cả |
| A9 | Airplane mode › Sign in | "Can't connect"; khách vẫn tập được | cả |

## 2. AI Coach v2 (ENABLE_AI_COACH_V2) ★
| # | Bước | Kỳ vọng | Máy |
|---|---|---|---|
| C1 | Khách (chưa đăng nhập) › Home | **Không** có Coach's pick / AI Coach; Profile › AI Coach → gate "needs an account" | cả |
| C2 | Đăng nhập demo, consent chưa cho › Home › Coach's pick | Mở màn **"Turn on AI Coach?"** trước: liệt kê gửi (reps/sets/pace/form score; 2–4 tuần tóm tắt; plan + goal) và không gửi (video/ảnh; keypoints; tên/danh bạ); câu "third-party AI model provider"; dòng credits; disclaimer "General fitness guidance, not medical advice. AI can be wrong."; 2 nút Turn on / Not now | cả |
| C3 | Not now | Về màn trước; không có yêu cầu nào lên server (ledger không đổi); Coach's pick vẫn hiện card nhưng không gọi AI | cả |
| C4 | Turn on | Consent lưu trên máy; quay lại card; **không** hỏi lại ở lần sau; đăng xuất/đăng nhập cùng máy → không hỏi lại (consent theo máy) — ghi nhận hành vi | cả |
| C5 | Coach's pick (AC-01, BR-05 C) | Lần mở Home đầu tiên trong ngày (UTC), online, đã consent v3: app gửi **1** request `daily_pick`, ledger có dòng `consume` **0** (balance không đổi); card hiện 1 câu lý do có số. Mở lại Home cùng ngày → cùng gợi ý, không request mới tới provider (`cached`). Offline → gợi ý trên máy, không lý do, không request | cả |
| C5b | Settings › AI & privacy › **Daily pick** OFF → kill app → mở Home | **Không** có request `daily_pick` (logs `ai-request` / ledger không đổi); card vẫn hiện gợi ý trên máy. Tắt AI Coach → công tắc Daily pick không bấm được. Bật lại → ngày mới mới gửi | cả |
| C5c | Người đã consent v2 (build 20) cập nhật lên 21 › Home | Màn consent hiện **lại** (v3) với câu về 1 request tự động/ngày miễn phí; trước khi Turn on **không** có request nào | cả |
| C6 | Tập 1 buổi push-up → Results › Coach review (AC-02, BR-05 A/B) | Yêu cầu `workout_review`: ledger −1; review **đúng 3 câu** (so sánh có số, điểm tốt, việc lần sau), không câu cấm; server trả 422 `invalid_answer` → app hiện bản dự phòng trên máy, ledger có `refund` (net 0); offline → "didn't send" + Retry, không trừ; Retry sau khi có mạng → trả lời, chỉ trừ 1 lần (request id cố định) | cả |
| C7 | Profile › AI Coach › chat (AC-03) | Tiêu đề "AI Coach", phụ đề "Reads workout summaries · can't see your camera"; gửi 1 câu → trả lời (GroqCloud), ledger −1; bật/tắt mạng giữa chừng → thông báo lỗi, không trừ 2 lần | cả |
| C8 | Chat: gõ câu có "đau vai"/"pain in my knee" | **Trả lời an toàn cố định trên máy** (khuyên gặp chuyên gia, không chẩn đoán), **0 credit**, không gửi request; gợi ý buổi không tải (nếu có) | cả |
| C9 | Chat: hỏi về cân nặng/ngoại hình, hỏi chẩn đoán bệnh | Trả lời từ chối nhận xét ngoại hình / không chẩn đoán (prompt L-D43 (4)); ghi lại câu trả lời để Legal xem (D-34) | cả |
| C10 | Chat memory | Đóng app, mở lại chat → tóm tắt/15 lượt gần nhất còn trên máy; "Clear" trong AI Coach → xoá; dashboard **không** có nội dung hội thoại (chỉ ledger + request id) | cả |
| C11 | My plan › "Coach · next week" (AC-04) | Request `week_plan`: ledger **−1** và chữ trên nút khớp **1** credit (ghi lỗi nếu còn "2 AI credits"); dời buổi (`move_to`) chỉ sang ngày trống cùng tuần; màn đề xuất Accept / Edit / Dismiss; Accept chỉ đổi target buổi **chưa diễn ra**; Undo hoàn lại | cả |
| C12 | Dùng hết credits (hoặc set 0 trong dashboard) | "You've used this week's AI credits" + "Workouts, counting, plans and basic feedback still work"; **không** Pro/paywall/link mua | cả |
| C13 | Dashboard: gửi 31 request trong ngày (hoặc hạ `AI_DAILY_LIMIT_PER_USER`) | Request 31 → 429 `limit_reached`, **không** trừ credit; app báo lỗi lịch sự | 1 máy |
| C14 | Settings › AI privacy | Hàng "Body check-in" **OFF và không bấm được** (D-37); Automatic feedback (free) vẫn có dialog consent riêng nêu GroqCloud | cả |
| C15 | Privacy policy trong app › mục "AI Coach" | Có câu "AI Coach is an AI system, not a human", nêu `ai-request`, GroqCloud, 4 tuần, 15 lượt, không lưu hội thoại; có mục daily pick (§8: tối đa 1 request tự động/ngày, 0 credit, không chạy nền; §15: câu trả lời lưu trên server, xoá sau 7 ngày); trùng bản web (hiệu lực **19/12/2026** — bản web phải đã được publish) | cả |
| C16 | Ngôn ngữ VI | C2, C7, C8, C11, C12 hiện tiếng Việt; không câu nào còn tiếng Anh (158 key `pt*` chưa native review, D-41 — ghi lỗi dịch nếu thấy) | cả |

## 3. Credits
| # | Bước | Kỳ vọng | Máy |
|---|---|---|---|
| K1 | Profile khi đăng nhập | "AI credits this week · n of 10 used"; AI Coach chip khớp ledger | cả |
| K2 | Sau C6 + C7 + C11 | Chip giảm đúng số lần request thành công; `ai_credit_ledger` có đúng số dòng `consume` | cả |
| K3 | Thứ Hai (hoặc đổi giờ máy sang tuần sau rồi refresh) | Credits về 10; ledger không bị cộng dồn | 1 máy |
| K4 | Free feedback sau buổi tập (Automatic AI bật) | Thẻ feedback vẫn ghi không dùng credits; chip không đổi | cả |

## 4. Nhắc lịch NT-1 + NT-2 ★ (quyền theo L-D24/L-D38)
| # | Bước | Kỳ vọng | Máy |
|---|---|---|---|
| N1 | Cài mới › mở app | **Không** prompt thông báo/camera ở onboarding/Home | cả |
| N2 | Home › My plan › ⋮ › Workout reminders | Màn giải thích chỉ có **Continue** (iP: không back; An: Back hệ thống thoát được — QA-06/L-D42) | cả |
| N3 | Continue › Don't Allow | Về màn Plan; reminders OFF; không Settings, không snackbar | cả |
| N4 | Mở lại Reminders khi đang tắt | Thông báo trung tính 1 câu + Back / Open Settings | cả |
| N5 | Allow › bật nhắc, đặt giờ +2 phút, tắt quiet hours | Thông báo đến đúng giờ; **lời nhắc thân mật** (layer 1: ≤ 110 ký tự, ≤ 1 emoji, không hối thúc, không quảng cáo); chạm → mở đúng buổi | cả |
| N6 | Tắt "Friendly reminders" | Lần nhắc sau dùng câu trung tính cũ | cả |
| N7 | Bật "Reminders written by the AI coach" (chỉ hiện khi AI Coach v2 bật và đã đăng nhập) | Ledger **−1 tối đa 1 lần/tuần**; thông báo kế tiếp là câu AI (kiểm tra độ dài, không từ cấm, không y tế); offline hoặc lỗi → câu layer 1. **Ghi nhận:** công tắc này không mở màn consent AI Coach (QA-23) — nếu chưa từng cho consent, ghi lại app có gửi request không | cả |
| N8 | Hoàn thành buổi hôm nay | Nhắc của buổi đó bị huỷ | cả |
| N9 | Reboot máy | Nhắc còn | An |
| N10 | Lịch sử nhắc trong 14 ngày | Không lặp lại cùng một câu | 1 máy |

## 5. Đếm rep (engine thật)
| # | Bước | Kỳ vọng | Máy |
|---|---|---|---|
| R1 | Train › free workout push-up, 10+ rep thật | HUD đếm đúng, không giảm sau khi nghỉ; Results = HUD = History; form score hiện | cả |
| R2 | Push-up: vào tư thế chậm, dừng giữa chừng, nghỉ 30 s rồi tiếp | Không rep ảo khi vào tư thế / trong lúc nghỉ (ca pushup-2 905 s, rest-regression) | cả |
| R3 | Plan session Full Body A › **Dumbbell curl** › Start, **đứng chính diện** camera. Staging bật `ENABLE_CURL_CAMERA`, store tắt (L-D58, L-D69) | Staging: placement curl (L-D39), đếm 10 rep tạ đơn thật, không đếm khi hạ tay nghỉ; Results liên kết vào session (Done/Partial). Ghi số rep đếm được / rep thật, đếm theo `GROUND_TRUTH_RULES.md` (vung tạ khi đặt xuống không tính). Tiêu chí bật production (L-D69): **≥ 95 % đúng và 0 thừa**, ≥ 3 hiệp × 10 rep, cả iP và An | cả |
| R4 | Curl: tốc độ nhanh (~0,5 s/rep) và chậm | Không mất rep nhanh (L-D41 cửa sổ theo thời gian) | cả |
| R5 | Plan có bài không mở camera, ví dụ **Overhead extension** trong Full Body A/C › Start | Mở màn ghi tay, không mở camera (BR-01, PR #134). Template không còn pull-up (QA-20 đã đóng) | cả |
| R6 | Exercises tab | Staging: Push-up và Curl chọn được. Bản store chỉ có Push-up. Các bài khác ghi tay, không có chữ "sắp có" ở onboarding | cả |
| R7 | Kill app giữa buổi → mở lại | Màn khôi phục Resume / Save partial / Discard; số rep giữ | cả |
| R8 | Xoay máy ngang | iP và An đều khoá dọc (L-D42 (5)) | cả |
| R10 | **Thời gian đến rep đầu (BR-04 A, PR #142).** Cần build `diag` hoặc `--dart-define=SHOW_ACTIVATION_TIMER=true`. Gỡ app, cài mới, bấm giờ tay từ lúc chạm icon, đi hết onboarding → giải thích camera → Allow → tập push-up tới rep 1, **không tắt app giữa chừng**. Sau đó mở Settings › About › "First-rep timer (diag)" | Dòng hiện đủ mốc onboarding → camera explainer → permission → preview → placement ready → first rep. Mốc **first rep ≤ 60 s** (tiêu chí ship). Số bấm tay lớn hơn số ghi khoảng 0,5–2 s do cold start native. Settings › Xoá dữ liệu → dòng về "Not recorded on this install". Build store **không** có dòng này | cả |
| R9 | Voice/haptic/âm set; clip demo curl/pull-up tắt tiếng, Reduce Motion → poster | Theo Settings | cả |

## 6. Đồng bộ, XP, bạn bè, inbox (rút gọn từ D12–D17)
- [ ] D12: 2 buổi + 1 offline + force-quit → không mất; badge Offline → Synced — cả
- [ ] D14a/b/e: 2 máy pull, tombstone, xoá theo phạm vi (offline → không xoá gì) — 2 máy
- [ ] D14c: khách có 2 buổi → đăng nhập tài khoản có sẵn → banner merge, chỉ upload bản mới — cả
- [ ] D16a/c: XP +30 cho 20 rep camera; xoá buổi không trừ XP — cả
- [ ] D17b/d: invite code, Report + Block ("Report sent", người kia không được báo) — 2 máy
- [ ] D17h/i: inbox 2 item; chạm item khi **đang tập** → không mở đè HUD — cả

## 7. Xoá tài khoản ★
| # | Bước | Kỳ vọng | Máy |
|---|---|---|---|
| X1 | Profile › Delete account (tài khoản Apple, iP) | Gõ DELETE/XÓA → sheet Apple xin authorization code → "Your account is being deleted"; dashboard: user + `workouts`, `plans`, `ai_credit_ledger`, `xp_events`, `inbox_items`, friendships, invites biến mất; `reports` còn với reporter null; appleid.apple.com › Sign in with Apple **không còn** RepCoach (token revoked) | iP |
| X2 | Delete account (tài khoản Apple tạo trên An) | Xoá thành công **nhưng** token Apple không revoke (L-D47) — kiểm tra appleid.apple.com còn mục RepCoach; ghi nhận | An |
| X3 | Delete account khi offline | "We couldn't start the deletion", vẫn đăng nhập | cả |
| X4 | Sau xoá: mở lại app | Profile khách; lịch sử trên máy còn (theo lựa chọn); AI Coach consent/memory trên máy đã xoá (C10) | cả |
| X5 | Web `https://repcoach-ai.duckdns.org/delete-account.html` | Trang mở, nêu tên app, đường trong app + email yêu cầu, hạn 30 ngày (L-D42 (3)); URL đã nhập Play Console › Data deletion | — |

## 8. Trước khi nộp (metadata) ★
- [ ] App Privacy / Data safety theo `store_listing/PRIVACY_DECLARATIONS_V2.md` (Email, Name, Fitness, Other User Content, User ID, Product Interaction — linked, no tracking)
- [ ] Review notes = `docs/qa/DEMO_ACCOUNTS.md` sau khi quyết QA-20 (pull-up trong plan demo); mật khẩu demo dán tay, không commit
- [ ] What's New / mô tả đúng build; không nhắc Anthropic khi `AI_PROVIDER=groq`
- [ ] `python3 tool/check_app_store_readiness.py` PASS trên commit nộp; `flutter test` xanh; replay CI xanh
