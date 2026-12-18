# BR-01 · Test plan QA — Camera chỉ mở bài đã qua gate

**Mục tiêu:** không có đường nào trên bản store mở camera cho bài chưa qua gate. Push-up không hồi quy.

**Build:**
- Host: `flutter test` + journey.
- Máy thật: build theo defines production (BR-03) hoặc build không define; ghi build number.
- So sánh với build staging 2.0.0 (20), vốn chưa có fix.

## Ma trận

| # | Đường vào | Bài | Cờ | Kỳ vọng |
|---|---|---|---|---|
| 1 | Home › My plan › Full Body A › Start | push-up (rep) | store | Camera, màn quyền theo 5.1.1(iv) nếu chưa cấp |
| 2 | như 1 | curl (rep) | store | Màn ghi tay; **không** có prompt camera |
| 3 | như 1 | overhead extension | store | Màn ghi tay |
| 4 | Full Body B › Start | pull-up | store | Màn ghi tay |
| 5 | Full Body C › Start | push-up 45 s | store | Camera, thử thách thời gian |
| 6 | Train (nút giữa) › Start today's session | từng target ở trên | store | Như 1–5 |
| 7 | Home › Coach's pick › Start (cờ v2) | bài coach chọn | staging | Bài ngoài tập camera → ghi tay |
| 8 | Coach review › Apply → mở buổi | như trên | staging | Như trên |
| 9 | Link `repcoach://plan/session/{id}` (chạm thông báo nhắc) | buổi có pull-up | store | Mở session detail; Start pull-up → ghi tay |
| 10 | Kill app giữa buổi pull-up (build cũ / diag), mở bằng build mới | draft pull-up | store | Recovery chỉ có Save partial / Discard, không Resume camera |
| 11 | Targets editor, đổi curl sang Camera | curl | store | Không chọn được, có lý do |
| 12 | Bất kỳ | pull-up | `ENABLE_PULL_UP=true` | Camera |
| 12b | Bất kỳ | curl | `ENABLE_CURL_CAMERA=true` (L-D59) | Camera; không cờ → ghi tay (dòng 2) |
| 13 | Bất kỳ | mọi bài | `ENABLE_ALL_EXERCISES=true` | Camera (như trước) |

## Kiểm tra thêm
- Bản ghi từ dòng 2, 3, 4 trong History có nhãn "Manual". Progress không tính vào thử thách hay bảng xếp hạng (D-18).
- Nhãn "Ghi tay" có ở session detail, plan overview, Coach week card. Đọc thử bằng VoiceOver/TalkBack nếu có máy.
- Chữ cỡ 2.0 (EN, VI): nhãn không tràn.
- Replay CI xanh, baseline push-up không đổi (đọc log CI của PR).

## Báo bug
Ghi vào `docs/qa/` theo mẫu `QA_REPORT_v2.md` §2, kèm số dòng trong ma trận này.
