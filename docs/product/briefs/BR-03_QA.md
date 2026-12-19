# BR-03 · Test plan QA — Cấu hình production + gate

**Trên host (cloud):**

| # | Ca | Lệnh / bước | Kỳ vọng |
|---|---|---|---|
| 1 | Gate với file mẫu | `python3 tool/check_app_store_readiness.py --production-defines=dart_defines.production.example.json` (theo cú pháp trong PR) | Pass (chế độ example) |
| 2 | URL staging | Copy file mẫu ra file tạm, đặt `SUPABASE_URL` staging | Fail, thông báo nói rõ lý do |
| 3 | Billing/push bật | `ENABLE_BILLING=true`; rồi `ENABLE_PUSH=true` | Fail từng ca |
| 4 | Lệch DN-1 | `ENABLE_SOCIAL=true` | Fail, có trỏ về DN-1 |
| 5 | Còn giá trị giữ chỗ | Chế độ thật với file mẫu | Fail |
| 6 | 4.8 | Có `GOOGLE_IOS_CLIENT_ID`, `APPLE_SIGN_IN_ENABLED=false` | Fail |
| 7 | Hồi quy gate | Chạy script không tham số | Kết quả như trên `main` |
| 8 | Bí mật | `git grep -nE "eyJ|sb_publishable|service_role"` trên diff | Không có gì |

**Trên máy thật (khi owner có backend production, bước RC của 2.0):**
- Settings › About: version 2.0.0 và build khớp TestFlight/Play.
- Đăng nhập tài khoản demo production. Dữ liệu seed hiện (5 buổi, 1 plan). Kiểm trong Supabase dashboard là project production, không phải staging. Owner xác nhận.
- Mục Friends (Profile) và chuông Inbox trên Home **không** hiện (DN-1 = A).
- Không có màn mua hàng hay giá.

Ghi kết quả vào `docs/qa/`.
