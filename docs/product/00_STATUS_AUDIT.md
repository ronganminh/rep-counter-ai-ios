# 00 · Kiểm kê trạng thái (Status audit)

Người viết: phiên PM/BA · Ngày: **2026-12-17** · Đối chiếu với `main` @ `9b02d53` (merge #124, 2026-11-27).
Nguồn kế hoạch: `docs/implementation/01_TASK_DEPENDENCIES.md` (33 task), `docs/design/v2-final-c/handoff/` (PRODUCT_DECISIONS D-01..D-41, SCREEN_INVENTORY, APP_NAVIGATION_MAP, RELEASE_CHECKLIST), `aicoach/AI_COACH_PT_HANDOFF.md`, decision log L-D01..L-D47, `docs/qa/*`.

**Quy ước trạng thái**
- **done** — có code trên `main`, có test, đúng phạm vi kế hoạch (có thể vẫn sau cờ).
- **partial** — có một phần; phần thiếu ghi rõ.
- **stub** — có interface/fake/đường đi trong app nhưng không có hành vi thật (ví dụ: tính trên máy thay cho endpoint chưa có).
- **missing** — chưa có code.
- Cột *Cờ*: cờ `--dart-define` điều khiển. Mọi `ENABLE_*` mặc định **off**; bản staging bật theo `dart_defines.staging.example.json` (accounts, sync, credits, XP, social, inbox, AI Coach v2 bật; billing, push tắt).

**Giới hạn của bản kiểm kê này**
- Rà code tĩnh và lịch sử PR. Không chạy app, không có máy thật.
- Build staging **2.0.0 (20)** do owner nêu; trong repo `pubspec.yaml` vẫn là `2.0.0+8`. Repo không có bằng chứng về build 20 (số build có thể được đặt lúc build).
- Doc 11 (nâng cấp thư viện 8 bài) **chưa có trên remote** (không nhánh nào chứa `docs/implementation/11_*`). Mọi nhận định về thư viện 8 bài dựa trên brief của owner, chưa có tài liệu để đối chiếu.

## 1. Tóm tắt

| Nhóm (mục) | done | partial | stub | missing |
|---|---|---|---|---|
| Nền tảng, điều hướng, thiết kế (§2) | 8 | 3 | 0 | 1 |
| Tập luyện, engine, thư viện (§3) | 6 | 3 | 0 | 2 |
| Kế hoạch, nhắc lịch (§4) | 5 | 0 | 0 | 0 |
| Tài khoản, đồng bộ (§5) | 4 | 1 | 0 | 1 |
| AI Coach (§6) | 5 | 2 | 3 | 2 |
| Gamification, social (§7) | 2 | 0 | 0 | 3 |
| Thông báo (§8) | 2 | 1 | 1 | 0 |
| Credits, Pro, billing (§9) | 1 | 0 | 2 | 3 |
| Store, compliance (§10) | 8 | 3 | 0 | 3 |

Số đếm theo số dòng trong các bảng bên dưới, không theo số màn hình.

Các phát hiện mới trong lần kiểm kê này (chưa có trong QA report):
1. **F-1: Kế hoạch mặc định mở được bài đang bị khoá.** Tab Exercises chỉ hiện push-up trên bản store (`FeatureFlags.visibleExerciseIds`). Nhưng plan mặc định (`plan_templates.dart`) có `pull_up`, `curl`, `overhead_extension`, và `startPlanTarget` (`session_detail_page.dart:30-55`) mở `CameraPage` cho bất kỳ bài nào, không kiểm tra cờ. Riêng pull-up có ghi rõ "A8 production release gate hiện vẫn BLOCKED" (`feature_flags.dart:31-42`). Mức: **P0** (xem BR-01).
2. **F-2: Onboarding và Exercises hứa tính năng chưa có.** "Squats, sit-ups and more are coming" (QA-09 vẫn mở, `onboarding_page.dart:88`). Tab Exercises có 4 ô squat, sit-up, jumping jack, lunge "coming soon" (`exercise_picker_screen.dart:33-36`). Rủi ro Apple 2.1 / 2.3.1. **P0** (BR-02).
3. **F-3: Hiển thị credits khác số bị trừ.** Next-week hiện 2 credits nhưng server chỉ trừ 1 (`10_AI_COACH_PT_UI.md` §Credits). Phải khớp trước khi bật AI Coach v2 trên production. **P0** nếu 2.0 bật AI Coach v2.
4. **F-4: Chưa có cấu hình production.** Chỉ có `dart_defines.staging.example.json`. Theo BE-1 Q8, project Supabase production chỉ được tạo sau khi staging được duyệt. Chưa có gate nào chặn việc build production trỏ vào URL staging. **P0** (BR-03).

## 2. Nền tảng, điều hướng, thiết kế

| ID | Tính năng | Trạng thái | Cờ | Bằng chứng |
|---|---|---|---|---|
| F-1 | gen-l10n, ARB EN/VI | done | — | 01 §1; `lib/l10n/` |
| F-2 | Build config, `AppConfig` | done | — | 01 §1; L-D23 |
| F-3 | SQLite cho lịch sử, hết giới hạn 100 bản ghi | done | — | L-D16 |
| F-4 / W-5 | Draft và khôi phục buổi tập (12 h) | done | — | L-D17; QA J-03 |
| DS-1 / DS-2 | Token Final C, widget dùng chung | done | — | 01 §1 |
| N-1 | 5 tab | done | — | L-D01 |
| N-2a / X-1 | Link `repcoach://` trong app, đăng ký scheme | done | — | #66, #85; L-D26 |
| N-2 | Universal links (https) | **missing** | — | Cần `apple-app-site-association` / `assetlinks.json` trên domain D-14 |
| D-15 | `go_router` | partial (cố ý hoãn) | — | L-D01 |
| L-1 | Chuyển chuỗi inline sang ARB | partial | — | Còn **338** lời gọi `context.tr(` trong `lib/` (grep 2026-12-17) |
| L-2 | Review tiếng Việt bởi người bản ngữ | partial (owner hoãn, L-D14) | — | D-41: 158 khoá `pt*` cũng cần review |
| Q-1 / Q-1b | Accessibility ở mức code | done (code) · VoiceOver/TalkBack chưa kiểm | — | #75; R-08 |

## 3. Tập luyện, engine, thư viện bài tập

| ID | Tính năng | Trạng thái | Cờ | Bằng chứng |
|---|---|---|---|---|
| Engine push-up | Đếm bằng camera | done (đang lên store v1) | — | replay CI `ios-ci.yml`, `android-replay.yml` |
| Engine curl, overhead | Profile có sẵn | partial: ẩn khỏi Exercises; vẫn mở được qua plan (F-1) | `ENABLE_ALL_EXERCISES` | `exercise.dart:405-450`; L-D39, L-D41 |
| Engine pull-up | Profile có sẵn | partial: release gate A8 BLOCKED; vẫn mở được qua plan (F-1) | `ENABLE_PULL_UP` / flavor `diag` | `feature_flags.dart:31-42`; `test/pull_up_release_gate_test.dart` |
| L-D40 | Giữ 2.5 s tín hiệu lúc đặt vị trí | partial: PR #103 **còn mở** | — | #103 |
| Thư viện 8 bài | Clip Pexels + engine 6 bài mới | **missing trên main** · Dev đang làm (doc 11 chưa push) | — | Không có nhánh remote |
| Plan 07 PR A/B | Clip CC0 cho pull-up, curl; bộ smoke replay | done | — | #97, #98, #99; L-D35..L-D37 |
| D-28 | Squat, sit-up… "coming soon" | done (đúng D-28) · rủi ro store (F-2) | — | `exercise_picker_screen.dart:33-36` |
| W-1 / W-2 / W-3 | HUD v2, giữ để kết thúc, Results v2 | done | — | 01 §1 |
| W-4 / W-4b | Ghi tay, timer có hướng dẫn | done | — | L-D18, L-D27 |
| X-2 | Giọng đọc timer, giữ màn hình sáng | done | — | #86 |
| Phase 6 | Voice coach thời gian thực (P2) | **missing** (chỉ có giọng đếm/nhịp hiện có) | — | SCREEN_INVENTORY: 35 frame P2/P3 |

## 4. Kế hoạch tập, nhắc lịch

| ID | Tính năng | Trạng thái | Cờ | Bằng chứng |
|---|---|---|---|---|
| PL-1a/b/c | Kế hoạch nhiều ngày, progressive overload (opt-in) | done | — | L-D19, L-D20, L-D22 |
| PL-2 / PL-2b | Dời buổi lỡ; Train sheet hiện buổi hôm nay | done | — | L-D25 |
| NT-1 | Nhắc lịch local, quyền theo 5.1.1(iv) | done | — | L-D21, L-D24, L-D38 |
| NT-2 lớp 1 | 54 câu nhắc thân mật EN/VI, offline | done | — | #117; L-D44; `09_REMINDER_COPY.md` |
| NT-2 lớp 2 | Câu nhắc do AI viết (`reminder_batch`) | done (sau cờ) · cần owner deploy migration `20261125000200` | `ENABLE_AI_COACH_V2` | #118 |

## 5. Tài khoản, đồng bộ

| ID | Tính năng | Trạng thái | Cờ | Bằng chứng |
|---|---|---|---|---|
| A-1 | Supabase Auth: email, Google, Apple; xoá tài khoản | done (sau cờ) | `ENABLE_ACCOUNTS` | L-D03; `delete-account` đã deploy staging (L-D32) |
| L-D47 | Sign in with Apple trên Android (web flow), nút HIG | done | `APPLE_SIGN_IN_ENABLED` | #124 |
| A-2 / W-1 sync | Đồng bộ, gộp dữ liệu khách → tài khoản | done (sau cờ) | `ENABLE_CLOUD_SYNC` | #79, #88; L-D33 |
| H-2 | Xoá theo phạm vi máy / tài khoản / cả hai | done | — | #88 (D-20) |
| Export | Xuất CSV/JSON trên máy | done (local) · export từ cloud **missing** | — | `features/history/export/`; RELEASE_CHECKLIST R-13 |
| Production backend | Project Supabase production | **missing** (BE-1 Q8: chỉ tạo sau khi staging được duyệt) | — | L-D30, L-D32 |

## 6. AI Coach

| ID | Tính năng | Trạng thái | Cờ | Bằng chứng |
|---|---|---|---|---|
| v1 | Nhận xét miễn phí sau buổi tập (GroqCloud) | done (store v1) | `ENABLE_AI_FEEDBACK` | consent `2026-10-01-groq` |
| AI-1 credits | Sổ credits, `ai-request`, chip credits | done (sau cờ) | `ENABLE_AI_CREDITS` | #80, #89 |
| AI-1 v2 provider | Groq (chạy) / Anthropic (đã viết, chưa bật), fallback, giới hạn ngày/tháng | done · staging chỉ dùng Groq | secrets | #114; L-D43 |
| AC-01 | Coach's pick trên Home | **stub**: chọn trên máy, không gọi AI; server thiếu kind `daily_pick` (0 credit) | `ENABLE_AI_COACH_V2` | #120; 10 §stub 1 |
| AC-02 | Coach review sau buổi tập | partial: thiếu `strengths[]`, `fixes[].icon`, `trend[]` từ server (xu hướng tính trên máy) | như trên | 10 §stub 2 |
| AC-03 | Consent v2 + chat có bộ nhớ trên máy | partial: thiếu `workout_card`, `evidence[]`, `safety` | như trên | #121; 10 §stub 3 |
| AC-03e | Câu trả lời an toàn khi người dùng báo đau | **stub**: lọc từ khoá trên máy; lời văn D-34 còn DRAFT, chờ review y khoa/pháp lý | như trên | 10 §stub 4 |
| AC-04 | Tuần tới trong My plan | **stub**: chỉ đổi target; không dời buổi; hiện 2 credits nhưng trừ 1 (F-3) | như trên | 10 §stub 5 |
| D-35 | Apply qua Accept / Edit / Dismiss, có Undo | done | — | L-D45 |
| Privacy | Mục 8 policy (Groq); bản Anthropic đã soạn, chưa đăng | done (Groq) | — | #116 |
| AC-05 / AI-2 | Body check-in (ảnh), D-37..D-40 | **missing** (Settings › AI privacy hiện OFF, không bấm được) | `ENABLE_BODY_PHOTO` (chưa có) | 08 §7; L-D45(2) |
| AI-2 paywall | Paywall theo ngữ cảnh khi hết credits | **missing** (chỉ có trạng thái "hết credits") | — | `coach_page.dart:293-307` |

## 7. Gamification, social

| ID | Tính năng | Trạng thái | Cờ | Bằng chứng |
|---|---|---|---|---|
| G-1 | XP từ server, level card, 6 thành tích | done (sau cờ) | `ENABLE_XP` | #81, #90; L-D34 |
| S-1 | Bạn bè qua link mời, chặn, báo cáo, bảng xếp hạng tuần | done (sau cờ) | `ENABLE_SOCIAL` | #82, #91; L-D31 |
| S-1 kiểm duyệt | Lọc tên hiển thị, quy trình xử lý report | **missing** (Q7 Legal còn mở) | — | STORE_COMPLIANCE S-8 |
| Phase 5 | Thử thách (October 500…) | **missing** | — | SCREEN_INVENTORY: 29 frame |
| S-2 | Đua, bảng xếp hạng ngoài bạn bè | **missing** (link trả "needs account") | — | `app_link.dart:168-172` |

## 8. Thông báo

| ID | Tính năng | Trạng thái | Cờ | Bằng chứng |
|---|---|---|---|---|
| NT-1 | Nhắc lịch local | done | — | §4 |
| Inbox | Hộp thư trong app từ Supabase | done (sau cờ) | `ENABLE_INBOX` | #84, #92 |
| Push từ xa | APNs/FCM | **stub**: có `send-push` và bảng token; app không có SDK push | `ENABLE_PUSH` | `pubspec.yaml` không có `firebase_messaging` |
| QA-10 | `repcoach://membership` nhảy sang Profile không báo gì | partial (chưa sửa) | — | `app_link.dart:162-163` |

## 9. Credits, Pro, billing

| ID | Tính năng | Trạng thái | Cờ | Bằng chứng |
|---|---|---|---|---|
| D-08 | 10 Free / 60 Pro mỗi tuần (giá trị tạm cho staging) | done (server) | — | L-D30 Q5 |
| P-1 | Entitlement, `verify-purchase`, `store-webhook` | **stub**: backend có; app không có StoreKit/Play Billing | `ENABLE_BILLING` | #72, #83; `pubspec.yaml` không có `in_app_purchase` |
| P-1 UI | Màn Pro, giá, khôi phục mua hàng | **missing** | — | RELEASE_CHECKLIST R-07..R-09 |
| P-2 | Membership, quảng cáo có thưởng | **missing** | — | D-13 |
| D-13 | Giá, product ID, thời gian dùng thử | **missing** (chờ owner) | — | L-D05 |
| Per-kind cost | Server trừ theo D-29 (next-week 2, body check-in 3, daily pick 0) | **stub** (server luôn trừ 1) | — | F-3 |

## 10. Store, compliance (iOS + Play)

| ID | Hạng mục | Trạng thái | Bằng chứng |
|---|---|---|---|
| 5.1.1(iv) | Màn quyền camera, thông báo, Photos | done | L-D24, L-D38; #100, #101, #105, #106 (QA-01 đã sửa: Photos dùng `PermissionOffNotice`) |
| 5.1.1(i) | Privacy policy v2 (web + app) | done trong repo · **owner phải đăng web** | #110; L-D42 |
| 5.1.1(v) / Play | Xoá tài khoản trong app + trang web `delete-account.html` | done trong repo · owner đăng web, nhập URL vào Play | #110 |
| App Privacy / manifest | `PrivacyInfo.xcprivacy` 6 loại dữ liệu | done | #112 |
| Data safety | Bảng khai trong `PRIVACY_DECLARATIONS_V2.md` | partial: chưa điền trên Play Console | `store_listing/PRIVACY_DECLARATIONS_V2.md` §B |
| 4.8 | Có Google trên iOS thì phải có Sign in with Apple | done + gate CI | #111, #124 |
| 2.1 demo | Tài khoản demo reviewer | done (script) · owner chạy trước mỗi lần nộp | #123; #125 (sửa ghi chú, **còn mở**) |
| QA-06 / QA-08 | Android: Back trên màn giải thích, khoá dọc | done | #111 |
| Age rating | Hồ sơ v1 là **4+**; 2.0 có AI chat + bạn bè | **missing** (chưa làm lại) | `APP_STORE_CONNECT_SUBMISSION.md` §6; STORE_COMPLIANCE S-10 |
| Store listing 2.0 | What's New, review notes, ảnh chụp | partial: `PLAY_STORE_V2_UPDATE.md` mô tả v2 cũ (QA-12); ảnh còn UI 3 tab | RELEASE_CHECKLIST R-20 |
| 2.1 / 2.3.1 | Không hứa tính năng chưa có | partial (F-2, QA-09) | §1 |
| 1.2 UGC | Lọc tên, quy trình report | missing (chỉ cần nếu bật social) | S-8 |
| Gate CI | `check_app_store_readiness.py` | done · chưa quét khoá ARB (QA-13) | L-D29 |
| Cấu hình production | defines production + gate chặn URL staging | missing (F-4) | §1 |

## 11. PR đang mở

| PR | Nội dung | Ghi chú PM |
|---|---|---|
| #125 | Ghi chú reviewer khớp danh sách bài trên store | Docs. Phụ thuộc quyết định DN-2 (bài nào chạy camera trong 2.0) |
| #103 | L-D40 giữ 2.5 s tín hiệu lúc đặt vị trí | Đổi code đếm; stack trên #102/#99 (đã merge). Cần owner xem lại |

## 12. Cập nhật 2026-12-17 (lần 2, sau L-D58)

`main` vẫn ở `9b02d53`: chưa merge PR nào mới. Các việc dưới đây đều là **PR mở**, nên trạng thái ở §2–§10 chưa đổi cho tới khi merge.

| Phát hiện / việc | PR | Ghi chú PM |
|---|---|---|
| F-1 plan mở camera cho bài bị khoá | #134 (BR-01, L-D54) | Tập camera = push-up + curl; plan seed bỏ pull-up. Sau PR này #125 không còn cần |
| F-2 / QA-09 / QA-10 | #135 (BR-02, L-D55) | — |
| F-3 next-week 2 vs 1 | #137 (QA-22, L-D57) | `CoachCost.weekPlan` = 1 |
| F-4 cấu hình production | #136 (BR-03, L-D56) | — |
| QA-21/23/24/28 | #137 | Build `2.0.0+20`. What's New: PM góp ý ở `05_STORE_COPY_REVIEW.md` |
| QA report + checklist build 20 | #127 | QA-20 trùng F-1 |
| Thư viện 8 bài | #128 (clip Pexels), #129 (smoke), #130 (doc 11), #131 squat, #132 sit-up, #133 jumping jack (draft) | Squat 16/17 = **94,1 %**, 0 rep thừa → chưa đạt gate ≥ 95 %. Sit-up đổi tên Crunch (LIB-08). Lunge, pull-up, overhead → 2.1 |
| L-D40 | #103 | QA báo replay đỏ (#127). Không vào 2.0 |
| Docs PM | #126 | Đợt 1 + đợt 2 (file này, L-D58, 04, 05, BR-04) |

Việc P0 chưa có PR: ON-01 (BR-04), LIB-08 (Crunch), BC-00 (ẩn dòng Body check-in).

**Bổ sung 16:30 UTC:** QA (comment trên #126) chỉ ra curl chưa đạt gate: CI run 45482940261 cho 61/65 = 93,8 %, 2 rep thừa. PM đã kiểm log CI, số khớp. Việc mới LIB-09 (P0). Sit-up → Crunch đã có trong #132 (`e7741ae`).

**Cập nhật 2026-12-18:** LIB-09 chốt (L-D59): 2.0 camera chỉ push-up; curl sau cờ `ENABLE_CURL_CAMERA` (off), Dev đang mở PR cải thiện curl. Việc mới QA-GT (ground truth push-up). Hết tự kiểm tra #126; PR này merge cùng đợt các PR 2.0.
