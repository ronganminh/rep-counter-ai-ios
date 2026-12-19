# 05 · Duyệt câu chữ What's New 2.0 (PR #137, QA-28)

Ngày **2026-12-17** · PM duyệt bản nháp trong `store_listing/PLAY_STORE_V2_UPDATE.md` §2 của nhánh `claude/qa-p2-v2` (`e4a49c3`). Đối chiếu với L-D58 (DN-1 = A, camera push-up + curl).

## Kết luận
Bản nháp **đúng phạm vi**: không nhắc bạn bè, inbox, Pro hay push. Cần sửa 6 điểm trước khi nộp.

| # | Câu trong bản nháp | Vấn đề | Sửa |
|---|---|---|---|
| 1 | "Accounts: sign in with email, Google or Apple…" | Đọc như bắt buộc có tài khoản. D-11: khách vẫn tập được. Nên nêu rõ để reviewer không thắc mắc 5.1.1(v) | "Optional account: … You can still train without one." |
| 2 | Thứ tự "email, Google or Apple" | Nên đặt Apple trước, cùng thứ tự với màn đăng nhập (nút Apple trên Google, #124) | "Apple, Google or email" |
| 3 | "AI Coach (optional, opt-in): a daily pick…" | AI Coach v2 cần tài khoản. Không nói thì người dùng khách tìm không thấy | "AI Coach (opt-in, needs an account): …" |
| 4 | "More accurate push-up counting while you rest between sets." | Bản sửa này đã được backport vào v1 **1.0.1 (10)** (#107). Nếu 1.0.1 đã lên store thì đây không phải điểm mới của 2.0. PM chưa xác minh build nào đang live | **Bỏ dòng này**, trừ khi owner xác nhận bản live chưa có sửa lỗi đó |
| 5 | VI "Kế hoạch của tôi" | App hiện "Kế hoạch" (ARB `My plan` → `Kế hoạch`) | "Kế hoạch" |
| 6 | VI "XP và cấp độ" | App dùng "Cấp" (`Cấp 4 → 5`) | "XP và cấp" |

Ghi chú (không chặn):
- Bảng thuật ngữ Final C ghi "AI Coach" là tên sản phẩm, không dịch. Nhưng ARB của app dịch thành "HLV AI". What's New theo chữ người dùng thấy trong app ("HLV AI"). Sự không thống nhất này để L-2 (review tiếng Việt) xử lý.
- PR chỉ sửa tài liệu Play. **App Store Connect** cần cùng nội dung: thêm vào `APP_STORE_CONNECT_SUBMISSION.md` (mục What's New của 2.0) trong cùng PR hoặc PR sau.
- Câu "a daily pick" chấp nhận được, vì Coach's pick là một phần của AI Coach. Nhưng trong 2.0 pick được chọn trên máy (stub AC-01), nên không viết "AI-written".

## Bản đề xuất (thay §2 của `PLAY_STORE_V2_UPDATE.md`)

**Sửa 2026-12-18 (L-D59):** 2.0 chỉ đếm push-up bằng camera, nên bỏ câu curl. Nếu curl được bật trước RC thì dùng lại câu "The camera now counts dumbbell curls as well as push-ups…" / "Camera đếm thêm bài cuốn tạ đơn…".

### English (en-US) — 448 ký tự
```
Version 2.0
- Optional account: sign in with Apple, Google or email to sync your workouts across devices. You can still train without one.
- My plan: a weekly plan with friendly reminders for the sessions you schedule.
- AI Coach (opt-in, needs an account): a daily pick, short workout reviews and a next-week suggestion, with free weekly AI credits.
- Log any exercise by hand, alongside camera-counted push-ups.
- XP and levels for your training.
```

### Tiếng Việt (vi) — 449 ký tự (VI cần người bản ngữ đọc lại, D-41)
```
Phiên bản 2.0
- Tài khoản tuỳ chọn: đăng nhập bằng Apple, Google hoặc email để đồng bộ buổi tập giữa các máy. Không có tài khoản vẫn tập được.
- Kế hoạch: lịch tập theo tuần, kèm lời nhắc thân mật cho các buổi bạn đã lên lịch.
- HLV AI (tuỳ chọn, cần tài khoản): gợi ý mỗi ngày, nhận xét ngắn sau buổi tập và gợi ý tuần sau, có lượt AI miễn phí mỗi tuần.
- Ghi lại mọi bài tập bằng tay, bên cạnh hít đất do camera đếm.
- XP và cấp cho quá trình tập.
```

Giới hạn Play cho release notes là 500 ký tự mỗi ngôn ngữ; cả hai bản đều dưới mức này. Số ký tự đếm bằng `len()` của Python.
