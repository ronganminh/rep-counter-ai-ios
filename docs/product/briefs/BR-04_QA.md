# BR-04 · Test plan QA — Onboarding 60 giây (đo M3)

**Mục tiêu:** đo thời gian mở app → rep đầu trên máy thật, và xác nhận không có bước nào chen vào.

**Build:**
- Build có PR A + B, bản `diag` hoặc có `SHOW_ACTIVATION_TIMER=true` để đọc số app ghi.
- Lặp lại trên build store/production để xác nhận bản store không hiện timer.

**Máy:** ≥ 1 iPhone và ≥ 1 Android 13+. Ghi model và OS.

## Cách đo (mỗi máy 5 lần)
1. Xoá app hoàn toàn, cài lại. Không đăng nhập. Mạng bật.
2. Đặt máy theo hướng dẫn trên màn hình. Người tập đứng sẵn cạnh máy.
3. Bấm đồng hồ khi chạm icon app. Dừng khi HUD hiện **1**. Quay màn hình nếu được.
4. Đi theo đường chính: (Skip hoặc lướt) → "Start my first push-up" → Continue → Allow → vào tư thế → bắt đầu → 1 rep.
5. Ghi:
   - thời gian đo tay;
   - các mốc trong Settings › About (`activation_v1`);
   - số lần chạm;
   - có màn nào ngoài dự kiến không.

**Đạt:** trung vị 5 lần ≤ 60 s trên mỗi máy, và chênh lệch giữa đo tay và `first_rep` ≤ 3 s. Nếu không đạt, ghi bước nào chiếm nhiều thời gian nhất.

Curl: chỉ đo khi build bật `ENABLE_CURL_CAMERA` (L-D59). Khi đó lặp thêm 3 lần (đi từ Train sheet, buổi đầu: không có màn mục tiêu).

## Ca kiểm tra thêm

| # | Ca | Kỳ vọng |
|---|---|---|
| 1 | Build staging (accounts, AI Coach v2, inbox bật) | Không có màn đăng nhập, consent AI, nhắc lịch, quyền thông báo trước rep đầu |
| 2 | Don't Allow ở prompt camera | Về màn trước theo L-D38; không màn "denied"; mở lại → câu trung tính Back / Open Settings (`DEVICE_CHECKLIST_v2.md` §1) |
| 3 | Android: Back hệ thống ở màn giải thích | Thoát được (L-D42) |
| 4 | "Explore the app" ở trang cuối | Về Home, không mở camera |
| 5 | Buổi thứ hai (Train sheet → push-up) | Có màn chọn mục tiêu |
| 6 | Màn đặt máy push-up (curl nếu bật cờ), EN/VI, chữ lớn nhất | Có hình + câu ngắn, không tràn; VoiceOver/TalkBack đọc được |
| 7 | Mở app lần 2 | Không ghi lại mốc; không hiện onboarding |
| 8 | Bản store | Settings › About không có dòng timer |
| 9 | Chế độ máy bay khi cài mới | Vẫn đếm được rep đầu (không có gì cần mạng) |

Ghi kết quả vào `docs/qa/` (bảng thời gian theo máy + ca ✅/❌).
