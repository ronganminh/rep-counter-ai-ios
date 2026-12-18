# RepCoach AI v2 — Báo cáo QA (phiên QA độc lập)

Ngày: **2026-11-10** (cập nhật **2026-12-17**, §0) · repo `ronganminh/rep-counter-ai-ios` @ `main` (`6c56582`) · app `rep-counter-ai-main/rep_counter_app` · pubspec `2.0.0+8` · Flutter **3.47.5** stable (cài trong cloud, trùng CI).

Tài liệu liên quan: `STORE_COMPLIANCE_v2.md` (chính sách store), `DEVICE_CHECKLIST_v2.md` (máy thật). Ảnh: `docs/qa/screenshots/` (28 ảnh, render từ widget thật trên host với font thật — không phải ảnh chụp từ thiết bị, xem §3).

## 0. Cập nhật 2026-12-17 — main `9b02d53`, build staging 2.0.0 (20)

Phạm vi: AI-1 Groq provider layer, NT-2 nhắc lịch, AI Coach v2 màn 1–4 (`ENABLE_AI_COACH_V2`), Sign in with Apple (L-D47), tài khoản demo (L-D46), PR #113–#125. Môi trường cloud vẫn Linux (không simulator/emulator, không KVM, không key staging); mọi thứ dưới đây là test trên host + rà code. Máy thật → `DEVICE_CHECKLIST_v2_staging.md`.

### 0.1 Kiểm tra tự động

| Hạng mục | Kết quả |
|---|---|
| `flutter analyze --fatal-infos` | **PASS** — No issues found |
| `flutter test` (toàn bộ) | **PASS** — 1239 passed, 17 skipped, 0 failed, 2 phút 47 s |
| `python3 tool/check_app_store_readiness.py` | **PASS** — in "2.0.0 (8)" vì `pubspec.yaml` vẫn `2.0.0+8` (QA-24) |
| `test/qa_journeys` (36 journey của phiên trước) | PASS, nằm trong bộ trên |

### 0.2 Trạng thái các bug phiên trước

| ID | Trạng thái trên main | Bằng chứng |
|---|---|---|
| QA-01 Photos denied snackbar | **Đã sửa** | `story_page.dart:67,128,145` → `PermissionOffNotice(keyPrefix: 'photos-off')`; gate cấm chuỗi cũ `check_app_store_readiness.py:74-82` |
| QA-02 Privacy policy v1 | **Đã sửa** | Bản web hiệu lực 24/11/2026 (đọc live 2026-12-17: tài khoản, Supabase, AI Coach §8, GroqCloud, không còn "100 records"); in-app `app_strings.dart:1055-1060` |
| QA-03 Link web xoá tài khoản | **Đã sửa** | `https://repcoach-ai.duckdns.org/delete-account.html` trả 200; `AppConfig.accountDeletionUrl` `app_config.dart:33`; L-D42 (3) |
| QA-04 App Privacy / Data safety | **Có bản khai** | `store_listing/PRIVACY_DECLARATIONS_V2.md` — chủ dự án điền trên Console trước khi nộp |
| QA-05 Gate 4.8 | **Đã sửa** | `check_app_store_readiness.py:125-127`; `auth_bootstrap.dart:61-64` ẩn Google khi Apple tắt trên iOS |
| QA-06 Android Back trên màn giải thích | **Đã sửa (theo L-D42 (6))** | Cần xác nhận máy thật (checklist N2) |
| QA-07 PlanHomeCard setState Future | **Đã sửa** | `plan_home_card.dart:52-55` |
| QA-08 Android không khoá dọc | **Đã sửa** | `AndroidManifest.xml:32` `screenOrientation="portrait"` |
| QA-09 Onboarding "Squats, sit-ups… are coming" | **Còn** (P2) | `app_en.arb:2121` |
| QA-10 `repcoach://membership` → Profile không nói gì | **Còn** (P2) | `app_link.dart:162` |
| QA-11 "Track manually" trên notice camera-off | **Còn** (quyết định Product) | `camera_permission_view.dart:106` chỉ ở trạng thái unavailable |
| QA-12 What's New cũ | Chưa rà lại (store listing chưa cập nhật cho build 20) | `store_listing/PLAY_STORE_V2_UPDATE.md` |
| QA-13 Gate không quét ARB | **Đã sửa** | `check_app_store_readiness.py:74-82` |

### 0.3 Rà compliance tính năng mới

| Điều khoản | Tính năng | App đang làm | Kết luận |
|---|---|---|---|
| App Store 5.1.2(i) "clearly disclose where personal data will be shared with third parties, including with third-party AI, and obtain explicit permission"; Play Prominent Disclosure (mô tả dữ liệu, cách dùng, hành động khẳng định) | AI Coach v2 consent | `coach_consent_page.dart` (AC-03a): màn riêng trước lần dùng đầu, liệt kê gửi/không gửi (`ptSent1-3`, `ptNever1-3`), credits, Not now không chặn tập; nút "Turn on AI Coach"; `CoachConsentPage.ensure` bắt buộc đăng nhập rồi consent (dòng 22-33). Body: "uses a **third-party AI model provider**" (`app_en.arb:19443`) — **không nêu tên GroqCloud**, không link Privacy từ màn consent | Đạt về cấu trúc; QA-21 (P2) nêu tên bên xử lý |
| 5.1.1(i) privacy policy mô tả dữ liệu, bên thứ ba, retention | Privacy §8 | `privCoachBody` nêu `ai-request`, GroqCloud, 4 tuần, 15 lượt, không lưu hội thoại, "AI Coach is an AI system, not a human"; web trùng. Anthropic **chưa** công bố và `AI_PROVIDER=groq` (L-D43) | Đạt; phải thêm Anthropic vào policy **trước** khi đổi provider |
| "AI là AI, không phải người" (5.1.2(i), 1.4.1; Play Deceptive Behavior) | Chat | Tiêu đề "AI Coach" (`ptChatTitle`), phụ đề "Reads workout summaries · can't see your camera", disclaimer "General fitness guidance, not medical advice. AI can be wrong." (`coachGeneralFitnessGuidanceNot`) trên consent/chat; privacy §8 nói rõ | Đạt; gợi ý thêm 1 dòng "You're chatting with an AI" ở empty state (P3) |
| 1.4.1 "remind users to check with a doctor"; Play Health | Trả lời khi đau/chấn thương | `coach_safety.dart` phát hiện trên máy, trả lời cố định 0 credit, **DRAFT D-34 chờ Legal/medical**; prompt server L-D43 (4): không chẩn đoán, gặp bác sĩ, không bình luận ngoại hình, 13+ | Đạt cơ chế; QA-27 (P2) Legal review còn mở |
| 3.1.1 / Play Payments (credits không bán) | Credits | Hạn mức tuần miễn phí; hết credits → "Workouts, counting, plans and basic feedback still work" (`ptChatOutBody`), không Pro/paywall; server 429 `limit_reached` **trước** khi trừ (`handler.ts:265-282`) | Đạt |
| 2.3.1 / Play Misleading claims | Giá credits hiển thị | "Suggest next week · 2 AI credits" (`coach_week_card.dart:189`, `CoachCost.weekPlan`) nhưng server trừ 1 (L-D45 (3)) | QA-22 (P2) |
| 4.8 Login Services + HIG SIWA | Sign in with Apple | iOS native (ID token), Android web OAuth; nút Apple HIG trên Google, cùng cỡ (`auth_widgets.dart:108-115,170`); Google ẩn nếu Apple tắt trên iOS | Đạt (kiểm máy thật A1–A3) |
| 5.1.1(v) + "Offering account deletion": "Apps that support Sign in with Apple should use the Sign in with Apple REST API to revoke user tokens" | Xoá tài khoản | iOS: authorization code mới → `delete-account` revoke; Android: không revoke (L-D47, `APPLE_SIGNIN_SETUP.md:29-33`) | Đạt cho bản iOS; QA-25 (P2) ghi vào Review notes nếu Apple hỏi |
| 2.1 demo account | Tài khoản demo | `reviewer-apple@` / `reviewer-google@`, seed bằng Admin API, mật khẩu in 1 lần, không commit (`tool/seed_demo_accounts.py`); Review notes trong `DEMO_ACCOUNTS.md` | Đạt; QA-20 (P1) nội dung plan demo |
| 4.5.4 (notifications không quảng cáo), 5.1.1(iv) | NT-2 nhắc lịch | 54 key `reminder*` EN/VI, không từ Pro/upgrade/buy (đã quét); luồng quyền L-D24/L-D38 không đổi (`reminder_settings_page.dart`); layer 2 AI chỉ khi bật công tắc riêng và đã đăng nhập (`reminder_ai.dart:34-37`) | Đạt; QA-23 (P2) consent cho layer 2 |
| App Privacy / Data safety | Dữ liệu mới | Cùng loại dữ liệu đã khai (workout numbers, Other User Content cho tin nhắn chat) — `PRIVACY_DECLARATIONS_V2.md` đã có Other User Content | Đạt khi chủ dự án điền đúng bản khai |

### 0.4 Bug / rủi ro mới (P0 = chặn nộp · P1 = sửa trước khi mở rộng test · P2 = sửa khi tiện)

| ID | Mức | Luồng | Hiện tượng | Bằng chứng | Đề xuất |
|---|---|---|---|---|---|
| QA-20 | **P1** | Plan session › Start (bản store) | Buổi Full Body B/C mở **camera đếm pull-up** dù release gate pull-up BLOCKED và tab Exercises ghi COMING SOON; plan demo cho reviewer cũng seed pull-up `tracking: camera` → reviewer có thể thử bộ đếm chưa được xác nhận (2.3.1, 1.4.1) | `session_detail_page.dart:31-50` (`allExercises.firstWhere`, không qua `visibleExerciseIds`); `feature_flags.dart:33-47`; `plan_templates.dart:33,41`; `tool/seed_demo_accounts.py:73,82`; `exercise_picker_screen.dart:24-36` | Product quyết: (a) `startPlanTarget` dùng camera chỉ khi `visibleExerciseIds` chứa bài, còn lại mở ManualLogPage; hoặc (b) template store không có pull-up/overhead camera; tối thiểu: sửa ghi chú reviewer (nhận xét đã gửi ở PR #125) |
| QA-21 | P2 | AI Coach consent | Consent không nêu tên bên xử lý (GroqCloud) và không có link Privacy trên màn consent; policy §8 có nêu | `app_en.arb:19443`; `coach_consent_page.dart` (không import LegalPage) | Đổi "third-party AI model provider" → "GroqCloud (see Privacy policy §8)" hoặc thêm nút Privacy policy; giữ `ai_coach_consent_v2` key để hỏi lại khi đổi provider |
| QA-22 | P2 | My plan › Coach · next week | Copy "2 AI credits" nhưng trừ 1 | `coach_week_card.dart:189`; L-D45 (3) | Hiển thị số thật từ server hoặc "1" cho tới khi backend có giá theo kind |
| QA-23 | P2 | Reminders › "Reminders written by the AI coach" | Bật công tắc gửi plan/targets lên `ai-request` (server đọc 28 ngày lịch sử) mà không đi qua màn consent AI Coach; công tắc có mô tả + là hành động khẳng định nên không vi phạm rõ, nhưng lệch với consent v2 | `reminder_settings_page.dart:247-259`; `reminder_ai.dart:34-37` (chỉ check `prefs.aiCopy` + đăng nhập) | Gọi `CoachConsentPage.ensure` khi bật công tắc; tắt công tắc nếu consent bị thu hồi |
| QA-24 | P2 | Version | `pubspec.yaml` `2.0.0+8` trong khi build staging là (20); readiness in "(8)"; About hiện theo build metadata nên đúng, nhưng tag/CI không khớp | `pubspec.yaml:5` | Bump `2.0.0+20` trong PR release |
| QA-25 | P2 | Xoá tài khoản (Apple trên Android) | Token Apple không revoke (web flow không có authorization code) | L-D47; `APPLE_SIGNIN_SETUP.md:29-33` | Ghi vào Review notes; cân nhắc revoke bằng refresh token lưu server khi có |
| QA-26 | P2 | PR #103 (engine) | Replay đỏ (pushup-2 iOS 31/30, Android rest-regression 22/21), base đã merge, đụng `_consumePose` | check-runs `e1682eb`; nhận xét đã gửi | Không merge; rebase + fixture hồi quy nếu tiếp tục |
| QA-27 | P2 | AI Coach an toàn | Trả lời đau/chấn thương là danh sách từ khoá trên máy, **chưa Legal/medical review (D-34 DRAFT)**; câu không khớp từ khoá đi thẳng tới LLM | `coach_safety.dart:1-9` | Legal duyệt copy; thêm test VI/EN cho từ khoá; theo dõi log `ai_request` kind chat |
| QA-28 | P2 | Store listing | What's New / mô tả chưa có AI Coach, nhắc lịch thân mật, Sign in with Apple; `PLAY_STORE_V2_UPDATE.md` còn bản cũ | `store_listing/PLAY_STORE_V2_UPDATE.md:49-66` | PM viết lại theo build 20 |

Không phát hiện: secret trong repo (seed script đọc key từ env), chuỗi "Allow/Not now" mới trên màn quyền, chuỗi quảng cáo trong nhắc lịch, gọi AI khi chưa đăng nhập (`CoachConsentPage.ensure` và `reminder_ai.dart:36`), paywall.

### 0.5 Luồng đã/không test được lần này

- **Trên host (PASS):** toàn bộ unit/widget test của coach (`test/features/coach/*`, `test/features/credits/ai_coach_v2_test.dart`, `reminder_ai_test.dart`), auth SIWA (`staging_config_test`), contract seed demo (`test/tool/seed_demo_accounts_test.dart`), 36 journey QA cũ.
- **Không test được trong cloud:** mọi luồng ở `DEVICE_CHECKLIST_v2_staging.md` §1–§7 (OAuth Apple/Google thật, `ai-request` thật với Groq, ledger, thông báo thật, engine curl/pull-up, xoá tài khoản thật).
- **Review chéo PR Dev:** #103 (engine, không merge) và #125 (docs, chính xác, 1 điểm cần quyết) — nhận xét đã đăng; chưa có PR thư viện 8 bài tập/engine mới để review.

## 1. Môi trường và giới hạn (đọc trước)

| Hạng mục | Kết quả |
|---|---|
| `flutter analyze --fatal-infos` | **PASS** — No issues found (cả `lib/`, `test/`, `integration_test/`) |
| `flutter test` (toàn bộ, kể cả journey mới) | **PASS** — 1090 passed, 9 skipped (8 skip có sẵn + 1 generator ảnh chỉ chạy khi `QA_SCREENSHOTS=1`), 0 failed, 2 phút 14 s |
| `flutter test test/qa_journeys` (36 journey mới, host) | **PASS** — 36/36, 22 s |
| `python3 tool/check_app_store_readiness.py` | **PASS**: App Store static release gates for 2.0.0 (8) |
| iOS Simulator | **KHÔNG CHẠY ĐƯỢC** — cloud là Linux, không có macOS/Xcode |
| Android emulator | **KHÔNG CHẠY ĐƯỢC** — máy cloud không có `/dev/kvm` (không phần cứng ảo hoá); emulator phần mềm không khả thi |
| Backend staging (Supabase) | **KHÔNG DÙNG** — không có `SUPABASE_ANON_KEY`/client IDs thật; mọi luồng tài khoản/sync/credits/XP/social/inbox chạy trên fake trong bộ nhớ (test có sẵn + journey mới) |
| Engine camera/pose | **KHÔNG CHẠM** — journey dùng `CameraPlatform` giả không có camera; không sửa `rep_counter`/`_onFrame`/`_consumePose`/`_handle`; không sửa code tính năng |

Hệ quả: các luồng cần OS prompt thật, camera thật, TTS/haptic, thông báo thật, app_links từ OS, Google/Apple sign-in native, Supabase staging, xoay màn hình thật, VoiceOver/TalkBack thật → **UNVERIFIED**, chuyển sang `DEVICE_CHECKLIST_v2.md`. Những gì báo cáo dưới đây là (a) chạy test/journey trên host với fake đã mô tả, (b) rà code tĩnh.

## 2. Bảng bug

Mức: **CHẶN** = chặn release/nộp store · **NGHIÊM TRỌNG** = phải sửa trước TestFlight/Play internal rộng · **NHỎ** = sửa khi tiện. Không bug nào được tự sửa (ràng buộc phiên QA); dòng có "Store" tham chiếu `STORE_COMPLIANCE_v2.md`.

| ID | Mức | Luồng | Bước tái hiện | Kỳ vọng vs thực tế | Ảnh | File/dòng nghi ngờ | Đề xuất sửa |
|---|---|---|---|---|---|---|---|
| QA-01 | **CHẶN (iOS)** · Store S-4 | Chia sẻ ảnh › Save image › từ chối quyền Photos | Kết quả › Share › Save image → prompt "Add to Photos" → Don't Allow | Kỳ vọng (L-D38): về màn trước, không nhắc đi Settings. Thực tế: snackbar "Photo access was denied. Allow adding photos in device Settings and retry." (VI: "Chưa có quyền thêm ảnh. Hãy cho phép trong Cài đặt của thiết bị rồi thử lại.") — đúng mẫu App Review đã từ chối 1.0.0 (6)/(7) | — (không render được trạng thái sau prompt trên host) | `lib/features/share/story_page.dart:80-84`; ARB `app_en.arb:1717`, `app_vi.arb:382` (`legacyStoryPagePhotoAccessWasDenied`) | Don't Allow → chỉ "Image not saved." hoặc không gì; lần sau bấm Save khi quyền tắt → `PermissionOffNotice` (prefix `photos-off`) Back / Open Settings. Thêm caller mới vào allowlist của `check_app_store_readiness.py` và cấm chuỗi "Photo access was denied"/"Allow adding photos"/"Hãy cho phép" |
| QA-02 | **CHẶN** (build có accounts) · Store S-1 | Pháp lý › Privacy policy (trong app + web) | Settings › Privacy policy; mở `repcoach-ai.duckdns.org/privacy-policy.html` | Kỳ vọng: mô tả dữ liệu v2 (tài khoản, Supabase, đồng bộ, XP, bạn bè, AI Coach, thông báo, xoá tài khoản). Thực tế: "The app has no user-account system", "keeps up to the latest 100 readable workout records" (sai từ L-D16), không nhắc Supabase | `17-privacy-page-en.png` | `lib/core/i18n/app_strings.dart:697-745, 940-990`; `rep-counter-ai-main/docs/privacy-policy.html` (trang live) | Viết lại EN+VI, cùng nội dung in-app/web; tăng `LegalConfig.effectiveDate*` |
| QA-03 | **NGHIÊM TRỌNG** (Play) · Store S-2 | Xoá tài khoản ngoài app | Mở `support.html` | Kỳ vọng: link/web xoá tài khoản (Play Account Deletion). Thực tế: "The current version does not provide user accounts" | — | `rep-counter-ai-main/docs/support.html` | Trang `delete-account.html` + nhập URL vào Play Console › Data deletion |
| QA-04 | **NGHIÊM TRỌNG** (store form) · Store S-3 | App Privacy / Data safety | Đọc `store_listing/DATA_SAFETY_EN.md`, `APP_STORE_CONNECT_SUBMISSION.md` | Kỳ vọng: khai Email, User ID, tên hiển thị, Fitness linked. Thực tế: chỉ Fitness/not linked; còn ghi "Google Gemini" | — | `store_listing/DATA_SAFETY_EN.md:16-20`, `PLAY_STORE_V2_UPDATE.md:124-131` | Làm lại form trước khi nộp build có accounts |
| QA-05 | NGHIÊM TRỌNG · Store S-5 | Đăng nhập (iOS) | Build iOS với `GOOGLE_*` nhưng `APPLE_SIGN_IN_ENABLED` ≠ true | Kỳ vọng: không thể (4.8). Thực tế: code hiện Google mà không hiện Apple; không gate | `24-sign-in-en.png` (trường hợp đúng: Apple trên Google) | `lib/features/auth/data/auth_bootstrap.dart:58-60` | Gate trong `check_app_store_readiness.py`/`staging_config_test`, hoặc ẩn Google khi Apple tắt trên iOS |
| QA-06 | NHỎ–TRUNG (Android) · Store S-7 | Quyền camera / thông báo — màn giải thích | An: Train › Start → màn giải thích → Back hệ thống | Kỳ vọng (Android guidance "Always provide the option to cancel an educational UI flow"): thoát được. Thực tế: Back bị chặn (`PopScope`); người dùng chỉ có Continue | `07-camera-explanation-en.png`, `22-reminder-explanation-en.png` | `lib/camera_page.dart:1641-1645`; `reminder_settings_page.dart:160` (`canPop: !intro`) | Cho Back thoát trên Android (giữ nguyên iOS); cập nhật gate |
| QA-07 | NHỎ (debug/profile) | Home › Kế hoạch (card) › mở bất kỳ màn nào › quay lại | Home › "No plan yet" card → PlanSetupPage → X (hoặc tạo plan → pop) | Kỳ vọng: không lỗi. Thực tế: Flutter assertion **"setState() callback argument returned a Future"** mỗi lần pop về Home (debug/profile; release bỏ assert nên không thấy). Làm hỏng mọi widget test đi qua card này (journey phải né) | — | `lib/features/plan/presentation/plan_home_card.dart:51` (`setState(() => _view = _safeLoad())` — arrow trả Future) | `setState(() { _view = _safeLoad(); });` |
| QA-08 | NHỎ (cần máy thật) | Xoay màn hình (Android) | Xoay ngang khi đang ở HUD / Train sheet | Kỳ vọng: khoá dọc như iOS (`UISupportedInterfaceOrientations` chỉ Portrait). Thực tế: Android không khoá (không `screenOrientation`, không `setPreferredOrientations`) → app xoay; HUD/placement thiết kế dọc | — | `android/app/src/main/AndroidManifest.xml:24-33`; `lib/main.dart` | `SystemChrome.setPreferredOrientations([portraitUp])` ở `main` hoặc `android:screenOrientation="portrait"`; kiểm tra trên máy (DEVICE §4) |
| QA-09 | NHỎ · Store 2.3.1 | Onboarding trang 1 | Cài mới | "Start with push-ups. Squats, sit-ups and more are coming." — hứa tính năng chưa có | `01-onboarding-1-en.png` | `onboarding_page.dart:88`; ARB `legacyOnboardingPageStartPushUpsSquats` | Bỏ vế "are coming" |
| QA-10 | NHỎ | Deep link `repcoach://membership` | Mở link | Kỳ vọng: thông báo "chưa có" hoặc bỏ qua rõ ràng. Thực tế: nhảy sang tab Profile không nói gì (billing tắt) — không dead-end nhưng khó hiểu | — | `lib/app/app_link.dart:162` | Thêm `LinkNotice` "Membership isn't available yet" hoặc bỏ qua link |
| QA-11 | NHỎ | Thông báo camera-off thiếu đường ghi tay · Store S-7b | Quyền camera tắt → Start | Thực tế: chỉ Back/Open Settings; "Track manually" chỉ có ở trạng thái "camera unavailable" | `09-camera-off-notice-en.png` vs `10-camera-unavailable-track-manually-en.png` | `camera_page.dart:1629-1639` | Quyết định Product: thêm nút thứ ba trung tính "Track manually" (Play khuyến nghị; Apple không cấm) |
| QA-12 | NHỎ (tài liệu) | Store listing v2 | Đọc `PLAY_STORE_V2_UPDATE.md` | What's New mô tả v2 cũ (posture gate, count-only), thiếu plan/reminders/manual/timer/clip | — | `store_listing/PLAY_STORE_V2_UPDATE.md:49-66` | Viết lại theo build nộp |
| QA-13 | NHỎ (gate CI) | `check_app_store_readiness.py` | — | Gate không quét chuỗi ARB dùng qua `context.l10n` → QA-01 lọt | — | `tool/check_app_store_readiness.py` `check_permission_screens` | Quét mọi key ARB mà code dùng có "denied/allow/từ chối/cho phép" cùng "Settings/Cài đặt" |
| QA-21 | **P0 / CHẶN 2.0** (tiêu chí rep ≥ 95 %, không đếm thừa) | Đếm rep push-up (engine CI replay iOS, ML Kit, ~5 fps) | Ground truth bằng mắt 2026-12-18, PM chốt 102/63/200 theo `GROUND_TRUTH_RULES.md` (`GROUND_TRUTH_v2.md`, sheet trong `docs/qa/ground_truth/`) đối chiếu với `ci-video-timeline.txt` của 3 fixture | Kỳ vọng: ≥ 95 % rep thật được đếm, 0 rep ngoài hiệp. Thực tế: pushup-1 18/102 (18 %) + **7 rep đếm khi đang đứng/quỳ/kéo dây** (03:10, 03:35, 06:00–06:10, 06:40, 11:10); pushup-2 ≤ 17/63 (≤ 27 %) + **13 rep đếm khi ngồi/giãn cơ/child's pose** (04:10, 13:05, 18:40, 19:15, 21:00–22:30, 28:20–28:40), hiệp 10 rep rõ ràng ở 10:12–10:31 đếm 0; rest-regression 20/200 (10 %), 0 thừa | `ground_truth/pushup-*_p*.jpg`, `engine_vs_qa.json` | Placement gate / `wrongPose` cho người ngồi, đứng, quay lưng (`support_*`, `gate_state` trong timeline tại các mốc trên); hysteresis head-drop ở 5 fps (`rep_counter` – QA không đụng) | Dev: (1) replay lại ở 30 fps hoặc trên máy thật để tách recall do fps khỏi do engine; (2) chặn đếm khi vai không đủ rộng / không ở tư thế chống đẩy; (3) thêm fixture âm (ngồi, đứng, giãn cơ) vào CI với yêu cầu 0 rep. Đến khi có số máy thật, tiêu chí ship 2.0 **chưa được chứng minh** |
| QA-14 | NHỎ (test infra) | Widget test với SQLite FFI | Trong 1 `testWidgets`: pump app → close → `PlanRepository().activate` trong `runAsync` → pump lại | Deadlock đồng bộ (test timeout không bắn). Không phải bug app; ghi để người viết test sau biết | — | `test/flutter_test_config.dart` (`databaseFactoryFfiNoIsolate`) | Tách thành test riêng (đã làm trong `qa_screenshots_test.dart`) |

Không phát hiện: crash, bản ghi trùng/mất khi recovery, chuỗi placeholder `[SUPPORT_EMAIL]`…, chữ "Allow" trên màn pre-permission, tràn chữ ở scale 2.0 trên các màn đã render (onboarding, tab, Settings, Privacy, camera gate, notice, Profile VI).

## 3. Luồng đã test OK (host, fake native) — kèm ảnh

| # | Luồng | Cách test | Kết quả | Ảnh |
|---|---|---|---|---|
| J-01 | Onboarding → shell | `onboarding_shell_test` (4) | Cài mới mở EN; 3 trang; Skip/Start training lưu `onboarding_v1`; lần 2 không hiện; Back hệ thống ở Home không crash; Language → VI đổi nhãn tab + lưu, mở lại vẫn VI | 01–04 |
| J-02 | Quyền camera 5.1.1(iv) (từ Home › Train › Start) | `camera_permission_journey_test` (6) | Chưa hỏi: chỉ Continue, không Allow, Back không thoát, Continue hỏi đúng 1 lần. Don't Allow (status 4 và 0): về Home, không notice, không Settings, không snackbar, không lưu gì. Quyền tắt/restricted: notice 1 câu + Back/Open Settings; Open Settings gọi `openAppSettings` đúng 1 lần; Back/Back hệ thống về Home. Có quyền nhưng không có camera: "Could not open the camera" + Retry + **Track manually** → ManualLogPage → 3 rep → lưu → History "Manual". VI copy đúng | 06, 07, 08, 09, 10, 11, 14 |
| J-03 | Kill app giữa buổi → khôi phục | `recovery_journey_test` (3) | Draft 30 phút: màn khôi phục có Resume; Save partial → 1 bản ghi `partial`, draft xoá, History "Partial"; mở lại không hỏi lại/không lưu 2 lần. Discard (có dialog xác nhận) → trống. Draft > 12 h: không Resume, còn Save partial/Discard | 12, 13, 14 |
| J-04 | Deep link `repcoach://` trong shell | `deep_link_journey_test` (5) | friends/invites/races/challenges → toast "needs an account"; plan/session/missing → "no longer in your plan"; workouts/w9/feedback → "That workout was deleted"; unknown/membership không crash; inbox → Home; link đến khi Settings đang mở được giữ tới khi về shell; link khởi động xử lý 1 lần | — |
| J-05 | Settings, pháp lý, xoá lịch sử, AI consent | `settings_legal_journey_test` (4) | Privacy/Terms mở, có link web (`AppConfig`), Privacy nêu GroqCloud, Terms nêu "medical"; About có Help & support, email, website, version 2.0.0 (8); không placeholder; xoá lịch sử cần gõ DELETE (không phân biệt hoa thường), xoá sạch; Automatic AI: bật → dialog consent nêu GroqCloud, Not now giữ OFF | 15, 16, 17, 18, 19 |
| J-06 | Tài khoản (fake backend) | `accounts_ui_journey_test` (3) | Guest: Profile › Sign in → welcome có "Continue as guest" → Sign in: Apple trên Google, kích thước ≥, rồi email/forgot; không tab bar. Signed in: Delete account cần gõ DELETE; lỗi mạng → banner "couldn't start", vẫn đăng nhập, 0 lần xoá; thành công → "being deleted" → Close → Profile guest. VI chấp nhận "xóa" | 24, 25, 26 |
| J-07 | Kế hoạch + nhắc lịch | `plan_reminder_journey_test` (3) | Setup từ card: 4 bước, chưa lưu gì trước "Create my plan". Plan active: overview có hôm nay/recovery, tóm tắt tuần; Reminders: giải thích chỉ Continue, Back không thoát, chưa gọi prompt; Continue → từ chối → về overview, Settings không mở, không snackbar, không schedule; mở lại → notice; Open Settings 1 lần; Home card tóm tắt; Train sheet hiện buổi hôm nay + free workout | 20, 21, 22, 23 |
| J-08 | Chữ lớn 2.0 EN/VI | `large_text_journey_test` (3) | Onboarding 3 trang, 4 tab (trừ Train), Settings, Privacy, camera gate, notice: không RenderFlex overflow | 27, 28 |
| — | Test có sẵn (1054) | `flutter test` | Tất cả pass: engine/replay offline, HUD skin, results, draft/resume, manual, timer, plan/overload/reminder, a11y (tap target/labels/contrast, scale 1.0 & 2.0), l10n parity, auth/reset/delete, sync/credits/XP/social/inbox với fake server, contract tests, legal values | — |

Cách chạy lại: `flutter test test/qa_journeys` (host) · `flutter test integration_test -d <device>` (máy thật, prompt vẫn fake) · ảnh: `QA_SCREENSHOTS=1 flutter test test/qa_journeys/qa_screenshots_test.dart --update-goldens`.

## 4. Luồng CHƯA test được trong cloud (→ DEVICE_CHECKLIST)

| Luồng | Vì sao | Đã có gì thay thế |
|---|---|---|
| Tập + HUD + kết quả với camera/pose thật; đếm rep thật; calibrate; voice/haptic/âm | Không camera, không TTS, không macOS/KVM | Replay offline trong CI (`ios-ci`, `android-replay`) + unit test engine; journey chỉ tới gate |
| Prompt OS thật (camera/thông báo/Photos): Allow / Don't Allow / Only this time / restricted / tắt sau trong Settings | Không simulator/emulator | Fake permission_handler + test hiện có; hành vi "Back từ Settings với quyền đã bật → mở camera không hỏi lại" chỉ rà code (`camera_page.dart:528-530`) |
| Thông báo nhắc lịch thật (bắn đúng giờ, chạm mở link, sau reboot) | Plugin fake | `reminder_test` (planner, id ổn định, huỷ) |
| Deep link từ OS (`app_links`), universal links | Không OS | Journey đẩy link vào shell trực tiếp; L-D26: scheme đã khai, universal link chờ owner |
| Đăng nhập Google/Apple native, email link PKCE, reset mật khẩu qua email, Supabase staging, sync 2 máy, credits/XP/social/inbox với server thật, xoá tài khoản thật (Edge Function) | Không key/ID, không mạng tới staging | Fake trong bộ nhớ (`FakeAuthRepository`, `InMemory*Api`), contract tests, `staging_backend_test` (chủ dự án chạy) |
| Mất mạng giữa chừng trên thiết bị | Không thiết bị | `cloud_sync_test`, `credits_wiring_test`, `social_wiring_test`, `inbox_wiring_test` mô phỏng 401/404/5xx/no network |
| Kill app thật giữa buổi (draft ghi khi đang đếm) | Không engine | `workout_draft_test` + J-03 (draft seed sẵn) |
| Dark mode | App ép `ThemeMode.dark` (D-03) — không có light mode để so | Ảnh host đều dark |
| Reduce motion | Không OS; `ExerciseGuideCard` có nhánh reduce-motion | `exercise_guide_test` |
| VoiceOver/TalkBack thật | Không OS | `v2_screens_a11y_test` (nhãn/tap target/contrast) |
| Xoay màn hình, iPad | Không thiết bị; iOS khoá dọc; iPad = iPhone-only (TARGETED_DEVICE_FAMILY 1) | QA-08 ghi nhận Android không khoá |
| Lưu ảnh vào Photos / share sheet | Plugin native | Rà code: QA-01 |
| Clip hướng dẫn (video) phát thật | Không video plugin | `exercise_guide_test` (fake player) |

## 5. Những gì PR này thêm (không sửa code tính năng)

- `docs/qa/STORE_COMPLIANCE_v2.md`, `QA_REPORT_v2.md`, `DEVICE_CHECKLIST_v2.md`, `docs/qa/screenshots/*.png` (28 ảnh, 1.3 MB).
- `rep_counter_app/integration_test/` (8 journey, 36 test, harness `support/app_harness.dart`, README) + runner host `rep_counter_app/test/qa_journeys/*.dart` (1 dòng mỗi file) + `test/qa_journeys/qa_screenshots_test.dart` (chỉ chạy khi `QA_SCREENSHOTS=1`).
- `pubspec.yaml`: thêm dev-dependency `integration_test: sdk: flutter` (bắt buộc để chạy trên máy thật); `pubspec.lock` cập nhật tương ứng (`integration_test`, `flutter_driver`, `sync_http`, `webdriver`, `process`, `fuchsia_remote_debug_protocol` — đều từ SDK, không dependency mạng mới). Đây là thay đổi duy nhất ngoài `docs/qa` + test; nếu không chấp nhận, bỏ 2 file đó và giữ `test/qa_journeys` chạy trên host (cần đổi `ensureQaBinding` về `TestWidgetsFlutterBinding`).
- Không đổi test cũ nào.

## 6. Câu hỏi cho chủ dự án

1. Build TestFlight/Play internal sắp tới bật cờ nào? Nếu bật accounts → QA-02/03/04 là tiên quyết.
2. QA-06 (Android Back trên màn giải thích) và QA-11 (Track manually trên notice): có muốn tách hành vi theo nền tảng không?
3. QA-07: sửa 1 dòng trong `plan_home_card.dart` — cho phép đưa vào PR dev kế tiếp?
4. QA-08: khoá dọc trên Android (giống iOS) hay hỗ trợ ngang?
5. Age rating / UGC moderation (S-8, S-10) — Product + Legal.
