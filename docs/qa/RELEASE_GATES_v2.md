# Release gates bắt buộc — build store 2.0

Ngày lập: **2026-12-19**, phiên QA. Các điều kiện dưới đây do PM chốt (được owner uỷ quyền). Một build 2.0 chỉ được nộp App Store / Google Play khi **mọi dòng đều ✅**. File này bổ sung cho `docs/design/v2-final-c/handoff/RELEASE_CHECKLIST.md` (R-01…R-24) và không thay thế file đó.

| # | Điều kiện bắt buộc | Lý do | Cách kiểm | Người xác nhận | ✅ |
|---|---|---|---|---|---|
| G-1 | **BR-05 B (`workout_review` v3 trên `ai-request`) đã deploy lên staging, rồi lên production**, trước khi build store có BR-05 A (#144) được nộp | Với server cũ, mỗi review bị trừ 1 credit dù câu trả lời không qua validator trên máy, nên người dùng chỉ thấy bản dự phòng. Retry còn trừ thêm (QA review #144) | (1) Staging: chạy D1–D5 của `docs/product/briefs/BR-05_QA.md`, số dư chỉ giảm 1 với review hợp lệ và giữ nguyên với bản dự phòng/offline/lỗi. (2) Production: phiên bản function `ai-request` đã deploy khớp commit đã merge của BR-05 B, và một review thử bằng tài khoản thử ra 3 câu, trừ đúng 1 credit | Dev deploy, QA kiểm, PM ký | ☐ |
| G-2 | Rep push-up đúng ≥ 95 % và **0 rep thừa** trên fixture | Tiêu chí ship 2.0 | Recall trong `human_sets` so với `human_ground_truth` (`docs/qa/GROUND_TRUTH_RULES.md`), đo ở 30 fps hoặc trên máy thật; không dùng replay 5 fps của CI | QA | ☐ |
| G-3 | Mở app → rep đầu ≤ 60 s (trung vị 5 lần mỗi máy) | Tiêu chí ship 2.0 (BR-04) | `docs/product/briefs/BR-04_QA.md` và bước R10 trong checklist máy thật staging | Owner trên máy thật, QA ghi | ☐ |
| G-4 | 0 bug P0 còn mở | Tiêu chí ship 2.0 | `docs/qa/QA_REPORT_v2.md` không còn dòng P0 mở (QA-21 phải đóng hoặc được PM hạ mức có ghi lý do) | QA | ☐ |
| G-5 | Onboarding và What's New không hứa "sắp có" | Tiêu chí ship 2.0, Guideline 2.3 | Đọc EN/VI trên máy thật bản store | QA | ☐ |
| G-6 | Defines production qua gate: `ENABLE_*` đúng ma trận DN-1, `ENABLE_CURL_CAMERA` tắt, mọi `SHOW_*` tắt | L-D58, BR-04 A | `tool/check_app_store_readiness.py --production-defines=<file>` PASS (build script tự chạy) | Dev | ☐ |
| G-7 | Khi bật daily pick (BR-05 C, #147): **policy web mới (#148) đã đăng lên site**, **lịch pg_cron `purge_ai_daily_pick` (7 ngày) đã đặt** trên staging và production, và app đọc công tắc daily pick trước khi gửi | Policy §8/§15 (L-D68) hứa nói rõ request tự động và xoá câu trả lời sau 7 ngày; thiếu một trong ba thì policy sai với hành vi thật (5.1.1(i), Play User Data) | (1) Mở `privacy-policy.html` trên site, thấy mục "Daily pick" và ngày hiệu lực 19/12/2026. (2) `select * from cron.job` có job purge chạy hằng ngày. (3) Trên máy: tắt công tắc daily pick → mở Home → không có request `daily_pick` (log function), gợi ý trên máy vẫn hiện | Owner (site, cron), QA kiểm | ☐ |

Ghi khi ký: ngày, build (version + build number), commit, tên người xác nhận. Một dòng chưa ✅ thì không nộp, trừ khi PM ghi miễn trừ có lý do vào `docs/implementation/03_DECISION_LOG.md`.
