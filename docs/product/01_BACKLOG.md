# 01 · Backlog theo epic

Ngày **2026-12-17** (cập nhật sau L-D58 cùng ngày) · Nguồn trạng thái: `00_STATUS_AUDIT.md`.

**Quy ước**
- **Ưu tiên**
  - P0: chặn bản 2.0.
  - P1: bản 2.1.
  - P2: bản 2.2.
  - P3: sau 2.2, hoặc khi có điều kiện.
- **Ước lượng:** S ≤ 1 PR nhỏ (≤ ~300 dòng, 1 phiên) · M 1–2 PR · L ≥ 3 PR hoặc cần owner/backend.
- **Rủi ro store:** guideline Apple / chính sách Play có thể bị đụng tới; "—" là không thấy rủi ro.
- **ID:** `<epic>-<số>`. Brief cho Dev/QA nằm trong `briefs/`.
- Ưu tiên theo quyết định đã chốt ở L-D58 (`03_DECISIONS_NEEDED.md`). Mục ⚑ là mục phụ thuộc quyết định; đã xếp lại theo kết quả.

## Thứ tự P0 (bản 2.0) · cập nhật 2026-12-17 sau L-D58

| # | ID | Việc | Trạng thái | Brief / PR |
|---|---|---|---|---|
| 1 | LIB-01 | Camera chỉ đếm bài đã qua gate (2.0: **chỉ push-up**; curl sau cờ, L-D59) | PR mở, chờ review | BR-01 · #134 |
| 2 | ST-01 | Không hứa tính năng chưa có + link membership | PR mở | BR-02 · #135 |
| 3 | ST-02 | Mẫu cấu hình production + gate | PR mở | BR-03 · #136 |
| 4 | QA-P2 | Consent nêu GroqCloud, tuần tới 1 credit, nhắc AI cần consent, build 20, What's New | PR mở; PM đã góp ý câu chữ | #137 |
| 5 | **ON-01** | Onboarding 60 giây: mở app → rep đầu ≤ 60 s | **brief mới** | BR-04 |
| 5b | **LIB-09** | Curl sau cờ `ENABLE_CURL_CAMERA` (off); Dev cải thiện curl tới ≥ 95 %, 0 rep thừa; đạt trước RC thì bật | **chốt** (L-D59); Dev đang mở PR | — |
| 5d | **AIC-11** | Coach review như PT thật: 3 câu có số thật, validator, dự phòng trên máy (BR-05 PR A + B) | **brief mới** | `briefs/BR-05_*` |
| 5c | **QA-GT** | Ground truth push-up do người đếm cho 3 fixture (contact sheet đánh số, PM xác nhận) | **giao QA** | `briefs/QA-GT_QA.md` |
| 6 | LIB-08 | Đổi tên "sit-up" → **Crunch** / "Gập bụng" ở mọi nơi hiển thị | chưa giao | brief đợt sau |
| 7 | BC-00 | Ẩn hẳn dòng Body check-in khi `ENABLE_BODY_PHOTO` tắt | chưa giao | brief đợt sau |
| 8 | Q-01 | Checklist máy thật trên build 2.0.0 (20) | QA đang làm | #127 |
| 9 | ST-03 | Hồ sơ nộp 2.0 (Age rating, App Privacy, Data safety, review notes, ảnh) | chờ các mục trên | `02_RELEASE_PLAN.md` §4 |
| 10 | AIC-02 | Duyệt lời văn D-34 (báo đau) | chờ owner | — |

Đã chuyển khỏi P0:
- AIC-01 (giá theo kind) → **P2**, làm cùng billing (DN-3 = B).
- Social (SOC-01/02) → P1 cho 2.1 (DN-1 = A).

---|---|---|---|
| 1 | LIB-01 | Một nguồn duy nhất cho "bài được đếm bằng camera": plan, Train sheet, AI Coach không mở được bài bị khoá | `briefs/BR-01_*` |
| 2 | ST-01 | Gói sửa "không hứa tính năng chưa có" + link membership (QA-09, QA-10, F-2) | `briefs/BR-02_*` |
| 3 | ST-02 | Cấu hình production + gate chặn build production trỏ vào staging | `briefs/BR-03_*` |
| 4 | AIC-01 ⚑ | Server trừ credits theo D-29 (next-week 2) | brief đợt sau |
| 5 | ST-03 | Hồ sơ nộp 2.0: Age rating, App Privacy, Data safety, What's New, review notes | owner + PM (`02_RELEASE_PLAN.md` §4) |
| 6 | Q-01 | Chạy hết `DEVICE_CHECKLIST_v2.md` trên build staging 2.0.0 (20) | QA |
| 7 | AIC-02 ⚑ | Chốt lời văn D-34 (báo đau) với người có chuyên môn | owner |

---

## E1 · AI Coach hoàn thiện + backend stub còn thiếu

| ID | User story | Acceptance criteria | Ưu tiên | Ước lượng | Phụ thuộc | Rủi ro store |
|---|---|---|---|---|---|---|
| AIC-01 | Là người dùng, tôi bị trừ đúng số credits mà app đã hiện trước khi tôi bấm (giá theo kind, làm cùng billing; 2.0 dùng 1 credit cho mọi kind, #137). | (1) `ai-request` có bảng giá theo kind/horizon: `plan_suggestion` + `next_week` = 2, các kind khác = 1, lỗi/không hợp lệ = 0 (D-29). (2) Response trả `charged`; app hiện số đó. (3) Hết credits giữa chừng (còn 1, cần 2) → 402/không trừ, app báo rõ. (4) Test Deno cho mỗi kind; test idempotency theo `requestId` (D-09) vẫn pass | P2 | M | migration mới; owner deploy; BIL-02 | Apple 3.1.1 (tiền ảo phải nhất quán), 2.3.1 |
| AIC-02 | Là người dùng báo đau, tôi nhận câu trả lời an toàn đã được người có chuyên môn duyệt. | Lời văn AC-03e EN/VI được owner ký duyệt (D-34 chuyển từ DRAFT → CONFIRMED); danh sách từ khoá đau EN/VI được review; test hiện có cập nhật theo câu chữ mới | P0 | S | owner / chuyên gia | Apple 1.4.1 (an toàn sức khoẻ) |
| AIC-11 | Là người dùng, sau buổi tập tôi nhận nhận xét như PT thật: đúng số của tôi, một điều tốt, một việc cho buổi sau. | Chuẩn `06_COACH_REVIEW_STANDARD.md`; AC đo được trong `briefs/BR-05_DEV.md` (validator 100 %, eval ≥ 36/40 lần đầu, rubric QA ≥ 90 %) | **P0** | M + M | owner deploy | 1.4.1 |
| AIC-03 | Là người dùng, tôi nhận "Coach's pick" miễn phí mỗi ngày có lý do do AI viết. | BR-05 PR C. Kind `daily_pick` cost 0, tối đa 1 lần/người/ngày UTC (lần 2 trả bản đã lưu); app dùng khi online, rơi về lựa chọn trên máy khi lỗi; D-31 (không chạy nền) | P1 | M | AIC-01 | — |
| AIC-04 | Là người dùng, tôi thấy điểm làm tốt, xu hướng và icon cho từng lỗi trong review. | Thay bằng BR-05 PR B (`compare` / `good` / `next` + `next_action` enum). Bản gốc: `workout_review` v2 trả `strengths[]`, `fixes[].icon` (enum), `trend[]`; schema validate; app ưu tiên dữ liệu server, giữ phép tính trên máy làm fallback | P1 | M | — | — |
| AIC-05 | Là người dùng chat, tôi thấy thẻ buổi tập và "dựa trên buổi ngày…" | `coach_chat` trả `workout_card?`, `evidence[]` (ngày), `safety` (bool); app hiện thẻ + dòng bằng chứng; `safety=true` → không có thẻ tăng tải | P1 | M | — | 1.4.1 |
| AIC-06 | Là người dùng, "tuần tới" có thể dời buổi và ngày nghỉ, không chỉ đổi target. | BR-05 PR C. Kind `week_plan` (per-day current/suggested/moves), cost **1** (DN-3 = B); Accept chỉ đổi buổi đã lên lịch (D-35); Undo | P1 | L | AIC-01 | — |
| AIC-07 | Là owner, tôi đổi provider sang Anthropic mà không vi phạm policy đã công bố. | Policy §8/§10/§11/§12 bản Anthropic đăng cùng ngày đổi secret; consent coach có key mới (`ai_coach_consent_v2` phải tăng version, #137); quyết định về người dùng 13–17 (08 §5) được ghi lại | P2 | M | DN-4 = A (2.0 chỉ Groq) | 5.1.1(i), 5.1.2(i) |
| AIC-08 | Là người dùng hết credits, tôi biết khi nào được cộng lại và có lựa chọn khác. | Thẻ hết credits ghi ngày reset (thứ Hai UTC); khi billing bật: nút sang màn Pro (AI-2 paywall), không chặn tập luyện | P1 (text) / P2 (paywall) | S / M | P-1 | 3.1.1, 3.1.2 |
| AIC-09 | Là người Việt, tôi đọc lời coach tự nhiên. | 158 khoá `pt*` + 54 câu nhắc được người bản ngữ review (L-2, D-41); cột trạng thái trong `VI_REVIEW_STATUS.csv` cập nhật | P1 | M | owner thuê người review | — |
| AIC-10 | Là owner, tôi biết chi phí AI. | Báo cáo hằng tuần số request theo kind/provider/outcome từ log (không nội dung); ngưỡng `AI_MONTHLY_LIMIT_TOTAL` được xem lại | P2 | S | — | — |

## E0 · Onboarding và kích hoạt (xem `04_PRODUCT_STRATEGY.md`)

| ID | User story | Acceptance criteria | Ưu tiên | Ước lượng | Phụ thuộc | Rủi ro store |
|---|---|---|---|---|---|---|
| ON-01 | Là người mới, tôi đếm được rep đầu tiên trong 60 giây mà không phải đăng ký. | Xem `briefs/BR-04_DEV.md` | **P0** | M | #134, #135 | 5.1.1(iv) (không đổi màn quyền), 5.1.1(v) (không ép đăng ký) |
| ON-02 | Là owner, tôi đo được North Star mà không gửi dữ liệu ra ngoài. | Số buổi tập có đếm rep/người/tuần tính từ dữ liệu đã sync (người có tài khoản), báo cáo tổng hợp trên Supabase, không SDK analytics; nếu cần đo cả khách thì là quyết định riêng (App Privacy) | P1 | M | ACC-01 | 5.1.1, 5.1.2 |

## E2 · Thư viện bài tập và engine

| ID | User story | Acceptance criteria | Ưu tiên | Ước lượng | Phụ thuộc | Rủi ro store |
|---|---|---|---|---|---|---|
| LIB-01 | Là người dùng, mọi nơi cho tôi bấm "Start" bằng camera chỉ mở bài app đếm được đáng tin. | Xem `briefs/BR-01_DEV.md`; tập camera 2.0 = push-up + curl (L-D58). PR #134 | **P0** | S–M | — | 2.1 (tính năng hỏng khi review), 2.3.1 |
| LIB-02 | Là người dùng, tôi xem clip hướng dẫn cho 8 bài. | Clip Pexels: giấy phép ghi trong notices; bundle hay stream theo doc 11; reduce motion = poster; test size/SHA-256. PR #128 (clip), #129 (smoke) | P1 | M | doc 11 (Dev) | 5.2.x (quyền nội dung) nếu thiếu ghi nguồn |
| LIB-03 | Là người dùng, app đếm rep cho 6 bài mới. | Gate phát hành mỗi bài (L-D58): replay **≥ 95 % rep đúng, 0 rep thừa**, ground truth do người đếm được owner xác nhận, thử trên máy thật. Bài chưa qua thì chỉ ghi tay. Hiện tại: squat #131 = 94,1 % (chưa qua); sit-up/Crunch #132; jumping jack #133 (draft); lunge, pull-up, overhead hoãn sang 2.1 (doc 11, #130) | P1 | L | LIB-01, doc 11 | 2.1 |
| LIB-04 | Là owner, tôi biết độ chính xác thật của engine. | R-02: thêm ground truth do người đếm cho 3 video tham chiếu; báo cáo đúng/thiếu/thừa theo bài | P1 | M | owner quay/đếm | — |
| LIB-05 | Là người dùng, rep đầu tiên không bị mất khi tôi bắt đầu trước khi app sẵn sàng. | PR #103 (L-D40) được owner review; replay baseline không đổi hoặc thay đổi có giải thích | P1 | S | owner | — |
| LIB-06 | Là người dùng, pull-up được mở cho tôi. | Gate A8 pass (fixture có chú thích từng rep, replay CameraPage, máy thật) | P2 | L | LIB-03 | 2.1 |
| LIB-09 | Là người dùng, curl đếm bằng camera đúng như push-up. | **Chốt (L-D59):** 2.0 tập camera = `{push_up}`; curl giữ code, bật bằng `ENABLE_CURL_CAMERA` (mặc định off, có trong `check_flag_defaults`); khi off curl ghi tay ở mọi nơi. Dev mở PR cải thiện curl; bật cờ trong defines production chỉ khi trước RC curl đạt ≥ 95 % và 0 rep thừa trên mọi fixture curl, với ground truth người đếm (`IMG_0967` đếm lại, `human_reviewed: true`). What's New / review notes không nhắc curl trừ khi cờ bật. Số đo hiện tại (CI run 45482940261, 24/11): 61/65 = **93,8 %**, **2 rep thừa** (giữa các set) | **P0** | S (Dev) + owner đếm | #134 | 2.1 (rep sai khi review), 2.3.1 |
| QA-GT | Là PM, tôi có số rep push-up do người đếm để M1/M2 có nghĩa. | Xem `briefs/QA-GT_QA.md`: contact sheet đánh số cho `pushup-1`, `pushup-2`, `pushup-rest-regression`; PM xác nhận bằng mắt; ghi `human_ground_truth` vào `video_ground_truth.json` (PR riêng của QA/Dev) | **P0** | M (QA) + S (PM) | công cụ `tool/clip_rep_sheet.py` (#129) | — |
| LIB-08 | Là người dùng, tên bài khớp động tác trong clip. | "Sit-up" đổi thành **Crunch** (EN) / **Gập bụng** (VI) ở picker, plan, lịch sử, clip, store, AI prompt; `id` lưu trữ giữ nguyên `situp` (không migration). Test l10n parity | **P0** | S | #132 | 2.3.1 (tên đúng nội dung) |
| LIB-10 | Là người dùng đặt điện thoại bên hông, ở xa (như clip IMG_0664), tôi vẫn được đếm hoặc được hướng dẫn đặt máy đúng ngay từ đầu. | Chưa làm (PM 2026-12-22, #158). Lựa chọn: (a) profile push-up hỗ trợ góc nghiêng/xa (góc khuỷu khi nhìn từ bên rất rõ: IMG_0664 đáy 68–93°); hoặc (b) hướng dẫn đặt máy rõ hơn: ảnh minh hoạ khoảng cách ~1 m trước đầu, cảnh báo sớm khi máy ở bên hông. Đo trên IMG_0664 (ground truth đề xuất 101) và một clip chính diện gần owner sẽ quay | P2 | M–L | QA-GT owner xác nhận IMG_0664 | — |
| LIB-07 | Voice coach thời gian thực (Phase 6) | Thiết kế 35 frame; chỉ bắt đầu sau khi engine 8 bài ổn định | P3 | L | LIB-03 | — |

## E3 · Body check-in (AC-05, D-37..D-40)

| ID | User story | Acceptance criteria | Ưu tiên | Ước lượng | Phụ thuộc | Rủi ro store |
|---|---|---|---|---|---|---|
| BC-00 | Là reviewer 2.0, tôi không thấy tính năng chưa có. | Thêm cờ `ENABLE_BODY_PHOTO` (mặc định off). Khi off: Settings › AI privacy **không có** dòng Body check-in (hiện L-D45(2) hiện dòng OFF, không bấm được). Gate `check_flag_defaults` bao cờ mới | **P0** | S | — | 2.1, 2.3.1 |
| BC-01 | Là owner, tôi có câu trả lời pháp lý trước khi build. | Văn bản: điều khoản lưu trữ ảnh của Anthropic API (D-38), quy trình khi phát hiện CSAM (D-40), lời văn kết quả (D-39), cách tự xác nhận 18+ (D-37) | P2 | M | owner + luật sư | 1.1.4, 1.4.1, 5.1.1, 5.1.2 |
| BC-02 | Là người dùng 18+, tôi đồng ý riêng trước khi chụp. | Màn consent riêng (`body_photo_consent_v1`), hai lựa chọn ngang nhau, tự xác nhận 18+; "Not now" luôn có | P2 | S | BC-01 | 5.1.1(iv) (màn trước prompt camera/ảnh) |
| BC-03 | Là người dùng, ảnh của tôi bị kiểm duyệt trước khi phân tích và không bị lưu. | Edge Function `body-check`: moderation → analysis; ảnh chỉ trong bộ nhớ; log chỉ outcome; ảnh bị chặn không trừ credits | P2 | L | BC-01, AIC-01 (cost 3) | 1.1.4, 5.1.2 |
| BC-04 | Là người dùng, tôi nhận kết quả bằng chữ, không có số đo cơ thể. | Tổng quan, ≤ 3 nhóm cơ, khung 4 tuần; filter cấm số đo/BMI/ngoại hình ở server và app; lưu trên máy | P2 | M | BC-03 | 1.4.1 |
| BC-05 | Là owner, hồ sơ store đúng khi bật body check-in. | Policy mục mới; App Privacy thêm Photos or Videos; Data safety Photos (xử lý tạm thời); `PrivacyInfo.xcprivacy`; `NSPhotoLibraryUsageDescription`; gate CI cập nhật | P2 | M | BC-01 | 5.1.1, Play Data safety |

## E4 · Tài khoản, đồng bộ

| ID | User story | Acceptance criteria | Ưu tiên | Ước lượng | Phụ thuộc | Rủi ro store |
|---|---|---|---|---|---|---|
| ACC-01 | Là owner, tôi có backend production tách khỏi staging. | Project production (BE-1 Q8: Tokyo) chỉ sau khi staging được duyệt; 8+2 migration; functions; secrets; Auth providers (Apple/Google/email); redirect URL | P0 | L (owner) | Q-01 | 5.1.1(v) |
| ACC-02 | Là người dùng, tôi xuất dữ liệu cloud của mình. | Export từ tài khoản (P9-11b) gồm workouts, plans, XP; JSON | P2 | M | — | GDPR-style request (policy) |
| ACC-03 | Là người dùng, link https mở đúng màn trong app. | Universal links / App Links: file trên domain D-14, `associatedDomains`, `autoVerify` | P2 | M | owner host file | — |
| ACC-04 | Là người dùng Android có Apple ID, xoá tài khoản sẽ thu hồi token Apple. | Hiện không làm được trên Android (L-D47); ghi rõ trong policy hoặc tìm cách revoke qua server | P3 | M | — | 5.1.1(v) |
| ACC-05 | Là owner, secret Apple không hết hạn âm thầm. | Nhắc gia hạn client secret Apple mỗi 6 tháng (L-D47): lịch + bước trong `APPLE_SIGNIN_SETUP.md` | P1 | S | — | 4.8 (Sign in with Apple hỏng) |

## E5 · Credits, Pro, billing

| ID | User story | Acceptance criteria | Ưu tiên | Ước lượng | Phụ thuộc | Rủi ro store |
|---|---|---|---|---|---|---|
| BIL-01 | Là owner, tôi có giá và product ID. | D-13/D-14: giá, product ID iOS/Android, trial, nội dung gia hạn; tạo sản phẩm trên ASC và Play Console | P2 | S (owner) | DN-5 | 3.1.2 |
| BIL-02 | Là người dùng, tôi mua Pro bằng IAP / Play Billing. | `in_app_purchase` (hoặc SDK tương đương); entitlement chỉ sau `verify-purchase` (D-10); Ask to Buy/pending = Free; restore purchases thấy được khi chưa mua | P2 | L | BIL-01 | 3.1.1, 3.1.2 |
| BIL-03 | Là người dùng, tôi đọc rõ điều khoản gia hạn trước khi mua. | Màn Pro: giá từ SDK, chu kỳ, cách huỷ, link Terms/Privacy; text pháp lý được duyệt | P2 | M | BIL-02 | 3.1.2(a) |
| BIL-04 | Quảng cáo có thưởng (Android) | Chỉ khi có SDK + chính sách; ẩn trên iOS (Phase 8 mặc định) | P3 | L | BIL-02 | Play Ads policy, Families |
| BIL-05 | Lemon Squeezy (web) | Không link từ app trừ khi rà chính sách cho phép | P3 | S | — | 3.1.1, 3.1.3 |

## E6 · Social, gamification

| ID | User story | Acceptance criteria | Ưu tiên | Ước lượng | Phụ thuộc | Rủi ro store |
|---|---|---|---|---|---|---|
| SOC-01 | Là người dùng, tên hiển thị xấu bị chặn. | Lọc tên hiển thị (danh sách từ EN/VI + độ dài) ở server và app; báo lỗi rõ | P1 ⚑ | S | — | 1.2 |
| SOC-02 | Là owner, tôi xử lý report đúng hạn. | Quy trình (ai xem, trong bao lâu, gỡ/khoá thế nào), thời gian giữ report (Q7); ghi vào policy | P1 ⚑ | S (owner) | luật sư | 1.2 |
| SOC-03 | Thử thách (Phase 5) | Thử thách tuần/tháng từ server; chỉ rep đếm bằng camera (D-18) | P2 | L | LIB-03 | — |
| SOC-04 | Đua với bạn (S-2) | Thiết kế Phase 7; chỉ camera | P3 | L | SOC-01..02 | 1.2 |

## E7 · Thông báo

| ID | User story | Acceptance criteria | Ưu tiên | Ước lượng | Phụ thuộc | Rủi ro store |
|---|---|---|---|---|---|---|
| NT-01 | Là người dùng, link membership không đưa tôi đi đâu mà không giải thích. | Nằm trong ST-01 (BR-02) | P0 | S | — | 2.1 |
| NT-02 | Push từ xa (APNs/FCM) | SDK push; xin quyền theo 5.1.1(iv); câu nhắc sinh ở server (08 §8); App Privacy thêm Device ID | P2 | L | ACC-01 | 4.5.4, 5.1.1 |

## E8 · Store, compliance

| ID | User story | Acceptance criteria | Ưu tiên | Ước lượng | Phụ thuộc | Rủi ro store |
|---|---|---|---|---|---|---|
| ST-01 | Là reviewer, tôi không thấy lời hứa "sắp có". | Xem `briefs/BR-02_DEV.md` | **P0** | S | DN-2 | 2.1, 2.3.1 |
| ST-02 | Là owner, build production không thể trỏ vào staging. | Xem `briefs/BR-03_DEV.md` | **P0** | S | DN-1 | 2.1 (backend tắt khi review) |
| ST-03 | Là owner, hồ sơ nộp 2.0 đầy đủ. | Checklist `02_RELEASE_PLAN.md` §4 được tick hết | **P0** | M (owner + PM) | DN-1 | 1.2, 2.1, 2.3, 5.1.1 |
| ST-04 | Gate CI quét chuỗi ARB (QA-13) | `check_app_store_readiness.py` fail khi khoá ARB được code dùng có "denied/allow/từ chối/cho phép" + "Settings/Cài đặt" | P1 | S | — | 5.1.1(iv) |
| ST-05 | Ảnh chụp store theo UI 5 tab | Bộ ảnh EN (VI tuỳ) từ build 2.0 | P0 (nếu đổi UI) | M (owner) | ST-03 | 2.3.3 |

## E9 · Chất lượng

| ID | User story | Acceptance criteria | Ưu tiên | Ước lượng | Phụ thuộc | Rủi ro store |
|---|---|---|---|---|---|---|
| Q-01 | Là owner, tôi biết build 20 chạy đúng trên máy thật. | `DEVICE_CHECKLIST_v2.md` mục ★ pass trên ≥ 1 iPhone + ≥ 1 Android 13+; bug ghi vào `docs/qa/` | **P0** | M | build 20 | toàn bộ |
| Q-02 | VoiceOver / TalkBack trên máy thật | Luồng chính: onboarding → tập → kết quả → plan | P1 | M | — | — |
| Q-03 | Crash/ANR được biết đến | Quyết định có thêm crash reporting hay không (ảnh hưởng App Privacy Diagnostics) | P2 | S | owner | 5.1.1 |
| Q-04 | L-1: hết `context.tr` | Còn 338 lời gọi; chia PR theo thư mục | P3 | M | — | — |
| Q-05 | iOS CI replay chạy được clip dài 10–15 phút | Issue #159: `frame_failed` ở ~366 s (AVAssetImageGenerator trên simulator). #158 thêm thử lại 1 lần với generator mới + ghi domain/code lỗi; nếu còn lỗi: tạo lại generator theo chu kỳ, tách khung bằng ffmpeg trước, hoặc cho replay bỏ qua 1 khung (đụng `camera_page.dart`, cần PM duyệt). Không sửa engine | P2 | S–M | — | — |
