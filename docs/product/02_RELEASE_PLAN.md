# 02 · Lộ trình phát hành 2.0 → 2.1 → 2.2

Ngày **2026-12-17**. Không ghi ngày phát hành: owner chưa chốt ngày nào, và mỗi bản phụ thuộc kết quả QA trên máy thật. Mỗi bản phát hành khi **đạt hết tiêu chí**, không theo lịch.

Hiện trạng:
- Store: **v1.0.0** (App Store id 6820999304). Nhánh `release/v1` có bản sửa 1.0.1 (10) (#107).
- `main`: v2, `pubspec` `2.0.0+8`. Owner đang test build staging 2.0.0 (20).

## 1. Phạm vi từng bản (theo quyết định đã chốt, L-D58)

| | **2.0** "Plan + Coach" | **2.1** "Library + Friends" | **2.2** "Pro" |
|---|---|---|---|
| Tập luyện | Camera đếm **push-up**. Curl sau cờ `ENABLE_CURL_CAMERA`, chỉ bật nếu đạt gate trước RC (LIB-09, L-D59). Bài khác ghi tay/timer (LIB-01, #134). Sit-up đổi tên Crunch (LIB-08). Kế hoạch nhiều ngày, nhắc lịch, khôi phục buổi. Onboarding 60 giây (ON-01) | Thư viện 8 bài: clip (LIB-02); camera cho bài nào đạt gate ≥ 95 % và 0 rep thừa (LIB-03); L-D40 (#103) | Pull-up, overhead, lunge nếu đạt gate (LIB-06) |
| Tài khoản | Email, Apple, Google, sync, xoá tài khoản, XP | Gia hạn secret Apple (ACC-05) | Export cloud, universal links |
| AI Coach | v1 miễn phí; v2 (review, chat, pick trên máy, tuần tới) với 1 credit mỗi request (DN-3 = B, #137) và D-34 đã duyệt (AIC-02); chỉ Groq. Body check-in ẩn hẳn (BC-00) | Kind server: `daily_pick`, review đầy đủ, chat có thẻ, `week_plan` (AIC-03..06); review tiếng Việt (AIC-09) | Body check-in (BC-01..05); paywall (AIC-08); Anthropic nếu DN-4 |
| Social | **Tắt** (`ENABLE_SOCIAL=false`); inbox tắt | Bật bạn bè + bảng xếp hạng sau SOC-01/02; inbox | Thử thách (SOC-03) |
| Credits/Pro | 10/tuần miễn phí, không bán (D-08 tạm) | Như 2.0 | IAP / Play Billing (BIL-01..03); giá theo kind (AIC-01) |
| Thông báo | Local + câu nhắc thân mật; lớp AI sau cờ v2 | — | Push từ xa (NT-02) |

## 2. Tiêu chí phát hành

### 2.0 — mọi dòng phải đạt

**Tiêu chí đo được.** Định nghĩa và cách đo ở `04_PRODUCT_STRATEGY.md` §6.

| # | Chỉ số | Ngưỡng | Đo ở đâu |
|---|---|---|---|
| M1 | Rep đúng trên bộ replay của mỗi bài đếm bằng camera (push-up; curl nếu bật cờ) | **≥ 95 %** | CI replay + `clip_smoke_set.json`, ground truth do người đếm |
| M2 | Rep thừa (app đếm mà người không đếm) | **0** trên toàn bộ fixture | như M1 |
| M3 | Mở app (cài mới) → rep đầu tiên được đếm | **≤ 60 s** (trung vị 5 lần thử, mỗi máy) trên ≥ 1 iPhone và ≥ 1 Android | máy thật, BR-04 QA |
| M4 | Bug P0 (CHẶN) đang mở | **0** | `docs/qa/` |
| M5 | Crash | **0 crash** trong toàn bộ lượt QA máy thật; build TestFlight/Play internal không có crash trong bảng crash của App Store Connect / Play Console trong ≥ 3 ngày test | console, QA |

**Điều kiện kèm theo:**
1. Mọi mục P0 trong `01_BACKLOG.md` đã done (PR đã merge, CI xanh).
2. `DEVICE_CHECKLIST_v2.md` + `DEVICE_CHECKLIST_v2_staging.md` (#127): mọi mục ★ pass trên đúng build sẽ nộp (cấu hình production).
3. Replay CI: baseline push-up không đổi, hoặc thay đổi có giải thích và M1/M2 vẫn đạt.
4. `check_app_store_readiness.py` pass với defines production (#136).
5. Backend production đã tạo, `migration list` Local == Remote, `ai-request` và `delete-account` deploy với JWT bật, smoke 401 (08 §6).
6. Web `privacy-policy.html`, `support.html`, `delete-account.html` bản v2 trả 200.
7. Tài khoản demo seed trên **production**, đăng nhập thử thành công.
8. Lời văn D-34 đã được duyệt.

**Curl chưa đạt (QA, comment trên #126):** CI smoke run 45482940261 (24/11) đo video thật của owner: 61/65 = **93,8 %**, **2 rep thừa** (ngoài các set). Bộ clip CC0 b01: 9/10, 0 thừa. **Chốt (L-D59):** 2.0 chỉ đếm push-up; curl sau cờ `ENABLE_CURL_CAMERA` (off), bật trong defines production chỉ khi đạt M1/M2 trước RC. Push-up cần ground truth do người đếm cho M1: việc QA-GT (`briefs/QA-GT_QA.md`); baseline 25/30/21 hiện chỉ là regression baseline (R-02).

**Ghi chú về M1 và M2:** fixture hiện có ground truth do agent đếm bằng mắt (`human_reviewed: false`, L-D37). Trước khi dùng M1/M2 làm cổng chính thức, owner hoặc QA xác nhận lại các số đếm này.

### 2.1
1. Bài mới chỉ được đếm bằng camera khi đạt M1 (≥ 95 %) và M2 (0 rep thừa) trên bộ replay của bài đó, và thử trên máy thật. Bài chưa đạt thì chỉ có clip + ghi tay.
2. Bật social khi SOC-01 (lọc tên) và SOC-02 (quy trình report, ghi trong policy) đã xong. Sau đó trả lời lại Age rating.
3. Kind AI mới có schema test, đúng giá D-29, có fallback trên máy.
4. Nếu clip stream từ CDN: policy và App Privacy đã ghi việc này.

### 2.2
1. IAP: sandbox mua/khôi phục/hoàn tiền/Ask to Buy pass trên máy thật; entitlement chỉ sau khi server xác minh (D-10).
2. Body check-in: BC-01 có văn bản pháp lý; policy, App Privacy, Data safety, `PrivacyInfo.xcprivacy` đã cập nhật **trước** khi bật cờ.
3. Push: App Privacy thêm Device ID; quyền theo 5.1.1(iv).

## 3. Thứ tự làm cho 2.0

```
#134 BR-01 ─┐
#135 BR-02 ─┤
#136 BR-03 ─┼─► build RC production ─► Q-01 + BR-04 QA (máy thật, M1–M5) ─► ST-03 hồ sơ ─► owner nộp
#137 QA-P2 ─┤        ▲
BR-04 ON-01 ┤        │
LIB-08, BC-00 ┘      │
AIC-02 (owner duyệt D-34) ─┤
ACC-01 (owner tạo production) ┘
```

## 4. Checklist nộp App Store / Google Play cho 2.0

Người làm: **owner** (thao tác trên console). PM soạn nội dung, QA đối chiếu. Đánh dấu khi xong. Nguồn chi tiết có sẵn: `store_listing/PRIVACY_DECLARATIONS_V2.md`, `docs/qa/DEMO_ACCOUNTS.md`, `docs/qa/STORE_COMPLIANCE_v2.md`, `docs/qa/APPLE_SIGNIN_SETUP.md`.

### 4.1 Build
- [ ] Version 2.0.0, build mới hơn mọi build đã tải lên (cả iOS và Android).
- [ ] Build bằng defines production (BR-03). Gate CI pass.
- [ ] Owner đã đặt required checks trên `main` theo `docs/qa/CI_POLICY.md` (CI-1): Analyze/tests, App Store build, App Store contracts, Android replay ×2. Token CI không sửa được branch protection.
- [ ] `ITSAppUsesNonExemptEncryption` = false vẫn đúng (chỉ có HTTPS / crypto chuẩn của hệ điều hành).

### 4.2 Age Ratings
- [ ] **Apple:** làm lại bảng câu hỏi. Hồ sơ v1 là 4+ (`APP_STORE_CONNECT_SUBMISSION.md` §6) và trả lời "None/No" cho mọi câu; 2.0 khác v1 ở các điểm:
  - có AI chat (nội dung do AI sinh);
  - có nội dung sức khoẻ/tập luyện;
  - nếu bật social: người dùng tương tác với nhau.

  Bảng câu hỏi của Apple đã thay đổi so với lúc nộp v1. **PM chưa đọc bản hiện hành**, nên owner đọc từng câu trên App Store Connect khi điền, không chép câu trả lời của v1.
- [ ] **Play:** làm lại bảng câu hỏi IARC: user interaction (nếu bật social), AI chat. Target audience: **13+**, khớp policy "not directed to children under 13".
- [ ] Kết quả rating không mâu thuẫn với policy 13+ và với D-37 (body check-in 18+, chưa có trong 2.0).

### 4.3 Apple App Privacy (5.1.1, 5.1.2)
- [ ] Khai đúng 6 loại dữ liệu ở bảng A.2 của `PRIVACY_DECLARATIONS_V2.md`: Email, Name, User ID, Fitness, Other User Content, Product Interaction. Tất cả linked, không tracking, mục đích App Functionality.
- [ ] Khớp `PrivacyInfo.xcprivacy` (#112). Xcode › Archive › Generate Privacy Report không lộ loại dữ liệu nào chưa khai.
- [ ] Nếu 2.0 tắt social: Name (tên hiển thị) vẫn khai nếu app vẫn thu tên khi đăng nhập Apple/Google. Đối chiếu code trước khi bỏ.
- [ ] Privacy Policy URL trỏ tới bản v2 đã đăng.

### 4.4 Google Play Data safety + App content
- [ ] Data safety theo bảng B.2 của `PRIVACY_DECLARATIONS_V2.md`; "shared" = No (Groq là bên xử lý thay mặt).
- [ ] Data deletion: URL `https://repcoach-ai.duckdns.org/delete-account.html`.
- [ ] App access: tài khoản demo Google (`reviewer-google@…`) + ghi chú.
- [ ] Health apps declaration: thêm kế hoạch tập, AI Coach; giữ "not a medical device".
- [ ] Target audience 13+, content rating (4.2).

### 4.5 Demo account (Apple 2.1, Play App access)
- [ ] Chạy `tool/seed_demo_accounts.py` với `REPCOACH_ENV=prod` ngay trước khi nộp (mật khẩu mới chỉ in một lần).
- [ ] Dán username/password vào ASC › App Review Information và Play › App access.
- [ ] Review notes: dùng mục "Reviewer notes" trong `DEMO_ACCOUNTS.md`. Theo L-D59, câu "choose Push-up or Dumbbell curl" lại **sai** nếu curl không bật: review notes phải nói camera đếm push-up, bài khác ghi tay (#125 cần cập nhật theo, hoặc sửa trong PR curl-flag).
- [ ] Backend production chạy suốt thời gian review; không đặt `AI_MONTHLY_LIMIT_TOTAL` quá thấp.

### 4.6 Apple 4.8 Login Services
- [ ] iOS: có Google thì nút Sign in with Apple cũng hiện, cùng cỡ, đặt trên Google (#111, #124). Gate CI đã kiểm.
- [ ] Apple provider trên Supabase **production** đã cấu hình (Services ID, key, secret còn hạn: `APPLE_SIGNIN_SETUP.md` §2).
- [ ] Thử trên máy thật: đăng nhập Apple, Hide My Email, huỷ giữa chừng.

### 4.7 Apple 5.1.1 (quyền, tài khoản)
- [ ] (iv) Màn trước prompt camera/thông báo chỉ có "Continue"; từ chối → về màn trước; mở lại khi quyền tắt → câu trung tính Back / Open Settings. Photos: không còn snackbar "Allow… Settings… retry" (QA-01 đã sửa trong #106). Theo `DEVICE_CHECKLIST_v2.md` §1–3.
- [ ] (v) Xoá tài khoản ngay trong app (Profile › Delete account, gõ DELETE/XÓA). Thử thật trên production với một tài khoản thử, không dùng tài khoản demo.
- [ ] (i) Policy trong app và trên web cùng nội dung, cùng ngày hiệu lực.
- [ ] Không yêu cầu đăng nhập để tập luyện cơ bản (D-11).

### 4.8 Metadata
- [ ] What's New 2.0 (EN/VI) viết theo build thật; không nhắc tính năng đang tắt (QA-12). Bản nháp ở #137; góp ý của PM ở `05_STORE_COPY_REVIEW.md`. Dùng cùng nội dung cho App Store Connect.
- [ ] Mô tả store không hứa bài tập chưa đếm được (khớp DN-2).
- [ ] Ảnh chụp theo UI 5 tab (ST-05).
- [ ] Support URL và email liên hệ được (L-D23).
