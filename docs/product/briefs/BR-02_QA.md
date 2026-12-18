# BR-02 · Test plan QA — Không hứa tính năng chưa có

**Build:** host + máy thật (store/production defines). Cài **mới hoàn toàn** cho các ca onboarding.

| # | Ca | Bước | Kỳ vọng |
|---|---|---|---|
| 1 | Onboarding EN | Cài mới → trang 1 | Câu mới; không "coming", "squat", "sit-up" |
| 2 | Onboarding VI | Settings › Language › VI → xoá dữ liệu app → mở lại (hoặc test host với locale VI) | Không "sắp có", "squat", "gập bụng" |
| 3 | Chữ lớn | iOS Larger Text tối đa / Android Font size lớn nhất; EN và VI | Không tràn, không cắt chữ |
| 4 | Link membership, app đang mở | Đang ở tab Progress → mở `repcoach://membership` (Notes/Safari trên iOS, `adb shell am start -d` trên Android) | Ở lại Progress, không thông báo, không crash |
| 5 | Link membership, khởi động lạnh | Kill app → mở link | Home, không thông báo |
| 6 | Link khác (hồi quy) | `repcoach://plan/session/<id>`, `repcoach://inbox`, `repcoach://friends/requests` | Như J-04 trong `QA_REPORT_v2.md` |
| 7 | Quét chuỗi | Đi qua mọi tab, Settings, plan setup, AI Coach (staging) | Ghi lại mọi chỗ có "coming soon" / "sắp có". Chỉ được còn ô bài tập trong tab Exercises (D-28) |

Ghi kết quả vào `docs/qa/` (bảng ✅/❌, máy, OS, build).
