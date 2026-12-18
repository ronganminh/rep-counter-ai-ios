# 04 · Chiến lược sản phẩm RepCoach AI

Ngày **2026-12-17**. Định hướng do PM chốt theo uỷ quyền của owner (L-D58). Tài liệu này là khung để chọn việc. Khi một việc trong backlog không phục vụ core loop hay North Star bên dưới, nó bị hạ ưu tiên.

## 1. Định vị

> **RepCoach AI: PT ảo nhìn bạn tập.**
> Đặt điện thoại xuống, tập. App đếm từng rep bằng camera, nhắc bạn giữ nhịp. Sau buổi, Coach nhận xét ngắn theo đúng số liệu của bạn và gợi ý buổi tiếp theo.

| | RepCoach làm | RepCoach không làm |
|---|---|---|
| Được nhìn thấy | Camera đếm rep, đếm set, đo nhịp ngay trên máy; ảnh không rời điện thoại | Không gửi video; không chấm ngoại hình |
| Được nhận xét | Review ngắn theo số liệu buổi tập và 4 tuần gần nhất; Coach's pick mỗi ngày | Không chẩn đoán, không tư vấn y tế, không ăn kiêng |
| Được nhắc | Lời nhắc thân mật đúng buổi đã lên lịch; streak | Không spam, không nhắc để quảng cáo (4.5.4) |

Khác biệt so với app tập thông thường: những app này bắt người dùng tự ghi số rep. RepCoach đếm thay, và Coach dựa vào chính số liệu đó. Cả hai vế đều cần **đếm đúng**, nên độ chính xác của engine là điều kiện tiên quyết của mọi tính năng khác.

## 2. Persona chính

**Minh, 18–35 tuổi, nam, tập tại nhà hoặc ở gym nhỏ.**
- Có điện thoại tầm trung trở lên, tập 2–4 buổi/tuần, mỗi buổi 20–40 phút.
- Bài chính: hít đất, tạ đơn, xà; chưa có PT, không muốn trả tiền PT.
- Ngôn ngữ: tiếng Việt hoặc tiếng Anh. App mặc định EN (L-D15); người dùng chuyển sang VI trong Settings.
- Nỗi đau:
  - quên đếm hoặc đếm sai;
  - không biết buổi sau nên tăng bao nhiêu;
  - bỏ tập sau 2–3 tuần vì không ai theo dõi.
- Rào cản cần gỡ:
  - không muốn đăng ký trước khi thử;
  - ngại camera ("có quay mình không?");
  - không biết đặt máy ở đâu.

Persona phụ (không thiết kế riêng trong 2.x): người 13–17 tuổi. App là 13+, nên mọi nội dung AI phải an toàn cho tuổi này (08 §4).

## 3. North Star

**Số buổi tập có đếm rep bằng camera, tính trên mỗi người hoạt động, mỗi tuần.**

- "Buổi tập có đếm rep": bản ghi không có `source: "manual"` và có ≥ 1 rep được engine chấp nhận. Buổi ghi tay và timer không tính.
- "Người hoạt động": người có ≥ 1 buổi bất kỳ trong tuần đó.
- Đo ở đâu (ON-02):
  - Chỉ đo được với người có tài khoản và bật sync, từ bảng workouts trên Supabase.
  - Khách (guest) không đo được: app không có SDK analytics, và policy cam kết điều đó.
  - Đo cả khách cần một quyết định riêng, vì App Privacy phải khai thêm.

Chỉ số phụ (để giải thích North Star, không tối ưu riêng):

| Chỉ số | Vì sao |
|---|---|
| Thời gian mở app → rep đầu (M3) | Kích hoạt. Người chưa đếm được rep nào thì không có core loop |
| Tỷ lệ buổi có review được mở | Vế "được nhìn thấy" |
| Tỷ lệ người quay lại tuần 2, tuần 4 | Vế "quay lại" |
| Rep đúng / rep thừa trên fixture (M1, M2) | Niềm tin. Một rep thừa làm hỏng cả review |

## 4. Core loop

```
   ┌──────────────► TẬP ──────────────┐
   │   (đặt máy, camera đếm rep)      │
   │                                  ▼
QUAY LẠI                      ĐƯỢC NHÌN THẤY
(nhắc thân mật đúng buổi,     (kết quả + review ngắn, cá nhân:
 streak, Coach's pick          làm tốt gì, sửa 1–2 điểm,
 trên Home)                    buổi sau làm gì)
   ▲                                  │
   └────── "Apply to plan" ◄──────────┘
```

| Bước | Tính năng hiện có | Còn thiếu cho vòng lặp |
|---|---|---|
| Tập | Camera push-up (curl sau cờ, L-D59); plan; ghi tay; timer; khôi phục buổi | Thời gian tới rep đầu chưa đo (ON-01); thư viện 8 bài (2.1) |
| Được nhìn thấy | Results v2; AI v1 miễn phí; Coach review (1 credit) | Review cần tài khoản + consent. Người mới (khách) chỉ thấy Results + AI v1 |
| Quay lại | NT-1 + câu nhắc thân mật (NT-2); streak; Coach's pick (cần ≥ 3 buổi, D-32) | Push từ xa (2.2); Coach's pick chưa có lý do do AI viết (AIC-03, 2.1) |

**Quy tắc thiết kế rút ra:**
1. Không bước nào của vòng lặp được bắt buộc phải có tài khoản. Tài khoản chỉ để giữ dữ liệu và mở Coach v2 (D-11).
2. Review phải **ngắn**: tối đa 1 câu khen + 2 điểm sửa + 1 buổi tiếp theo, và chỉ dùng số liệu thật.
3. Nhắc lịch chỉ cho buổi người dùng đã lên lịch, không đổ lỗi (L-D44).

## 5. Onboarding: 60 giây tới rep đầu tiên, không cần đăng ký

Mục tiêu: người cài mới, không đăng ký, đếm được rep đầu tiên **≤ 60 s** kể từ khi mở app (M3).

Luồng hiện tại trên `main` (rà code, chưa đo trên máy):
1. 3 trang onboarding, có Skip.
2. Home → nút Train.
3. Train sheet → chọn bài / tập tự do.
4. Màn mục tiêu (GoalSetup).
5. Màn giải thích camera (Continue) → prompt hệ điều hành.
6. Camera → đặt người vào khung.
7. Bấm bắt đầu: tư thế ổn định 1,5 s → đếm ngược 3 s → rep.

Riêng các mốc cố định ở bước 7 đã khoảng 4,5 s.

Brief: `briefs/BR-04_DEV.md`. Nguyên tắc:
- Một đường thẳng từ onboarding tới camera push-up, các bước khác để sau.
- Màn đặt máy cho push-up có hình rõ ràng (curl cùng mẫu khi bật cờ).
- **Không** đổi màn quyền camera. Quy tắc 5.1.1(iv) (L-D24, L-D38) là cứng: một nút Continue, sau đó luôn là prompt của hệ điều hành.

## 6. Tiêu chí ship đo được

| Bản | Tiêu chí |
|---|---|
| **2.0** | M1 rep đúng ≥ 95 % trên fixture của mỗi bài đếm camera · M2 0 rep thừa · M3 mở app → rep đầu ≤ 60 s trên máy thật · M4 0 bug P0 · M5 crash-free trong QA và test nội bộ. Chi tiết: `02_RELEASE_PLAN.md` §2 |
| **2.1** | Thư viện 8 bài: mọi bài có clip; bài nào đạt M1/M2 thì được đếm bằng camera. Social bật sau khi lọc tên + quy trình report. North Star đo được (ON-02) |
| **2.2** | Pro (IAP/Play Billing, xác minh trên server); body check-in sau khi có văn bản pháp lý; push từ xa |

**Cách đo từng chỉ số:**
- **M1/M2:**
  - Nguồn dữ liệu: replay CI (`ios-ci`, `android-replay`, `smoke-replay`) trên các fixture của bài đó.
  - Ground truth phải do người đếm và được xác nhận. Hiện nhiều fixture là `human_reviewed: false`.
  - Công thức:
    - rep đúng = min(đếm app, đếm người) / đếm người, cộng dồn trên mọi fixture;
    - rep thừa = tổng max(0, đếm app − đếm người) trên từng đoạn có chú thích (nếu có), không thì theo từng fixture.
- **M3:** đồng hồ từ lúc chạm icon (cài mới) tới khi HUD hiện "1". QA quay màn hình hoặc bấm giờ; lấy trung vị 5 lần thử mỗi máy (BR-04 QA).
- **M5:** không có crash trong QA máy thật, và bảng crash của App Store Connect / Play Console sạch trong ≥ 3 ngày test nội bộ. App không có SDK crash; chỉ dùng số của store (Q-03).

## 7. Không làm trong 2.x

- Light mode (D-03).
- Tab mới (D-01: giữ 5 tab).
- Quảng cáo trên iOS.
- Mạng xã hội công khai (chỉ bạn bè qua link mời, BE-1 Q6).
- Đo lường bằng SDK bên thứ ba.
