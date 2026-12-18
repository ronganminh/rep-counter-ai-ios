# Ground truth đếm rep bằng mắt — 4 video fixture (QA-GT, P0)

Ngày: **2026-12-18** · phiên QA độc lập · main @ `952d4cd` · yêu cầu của PM (uỷ quyền owner): contact sheet đánh số từng rep (khung ở đáy và đỉnh, timestamp) cho 3 fixture push-up và IMG_0967 curl, để PM xác nhận ground truth bằng mắt.

Ảnh và dữ liệu nằm trong `docs/qa/ground_truth/`:

| Video | Sheet | Tín hiệu | Dữ liệu rep (JSON, có nhãn QA) |
|---|---|---|---|
| pushup-1 (`pushup-test.mp4`, 780 s) | `pushup-1_p1..p4.jpg` | `pushup-1_signal.png` | `pushup-1_reps.json` |
| pushup-2 (`pushup-test-2.mp4`, 1801 s) | `pushup-2_p1..p3.jpg` | `pushup-2_signal.png` | `pushup-2_reps.json` |
| pushup-rest-regression (1830 s) | `pushup-rest-regression_p1..p8.jpg` | `pushup-rest-regression_signal.png` | `pushup-rest-regression_reps.json` |
| IMG_0967 curl (694 s) | `curl-img0967_p1..p3.jpg` | `curl-img0967_signal.png` | `curl-img0967_reps.json` |

Mỗi ô trên sheet: ảnh trái = **ĐÁY** (thấp nhất / co nhất), ảnh phải = **ĐỈNH**; dòng dưới là `#số`, `đáy mm:ss.ss  đỉnh mm:ss.ss`, góc khuỷu ở đáy → đỉnh. Nhãn **QA LOẠI** = QA đã loại (không tính); **PM XÉT ?** = QA giữ nhưng cần PM quyết. Số "QA giữ" trong tiêu đề sheet đã trừ các ô QA LOẠI.

## 1. Kết quả (số QA đếm)

| Video | SHA-256 khớp manifest | Máy phát hiện | QA loại | **QA giữ** | Trong đó PM XÉT ? | **Chắc chắn** | Engine CI replay (iOS, 5 fps) |
|---|---|---|---|---|---|---|---|
| pushup-1 | `8f85b87f…c14af` (CI asset) | 103 | 0 | **103** | 1 (#44) | 102 | 25 = 18 trong hiệp + **7 ngoài hiệp** |
| pushup-2 | `95ba6bf3…1a038` (CI asset) | 83 | 14 | **69** | 15 (#44–49 nông, #54–69 dive-bomber) | 54 | 30 = 17 trong hiệp + **13 ngoài hiệp** |
| pushup-rest-regression | `1e1919ec…dc853` ✔ | 200 | 0 | **200** | 0 | 200 | 20 (timeline) / 21 (result), **0 trong lúc nghỉ** |
| IMG_0967 curl | `51484f0a…71289` ✔ | 72 | 6 | 66 | 1 (#72) | **65** | (smoke set, measure-only) |

Đề xuất ghi vào fixture (chờ PM xác nhận bằng mắt trên sheet):

- `pushup-a` (pushup-1) `human_ground_truth = 103` (nếu PM loại #44 thì 102).
- `pushup-b` (pushup-2) `human_ground_truth = 54` push-up chuẩn; dải 54–69 tuỳ PM có tính 6 rep nông và 9 rep dive-bomber hay không. Ghi `human_ground_truth_range: [54, 69]`.
- `pushup-rest-regression` `human_ground_truth = 200`.
- IMG_0967 `human_ground_truth = 65` (giữ nguyên eye count cũ, nay đã đối chiếu từng mốc); #72 là vung tạ khi đặt xuống, QA đề nghị **không** tính, trùng ghi chú sẵn có "At 682 s both dumbbells swing up part-way while setting them down: not counted".

## 2. Phát hiện P0 đối với tiêu chí ship 2.0 (rep đúng ≥ 95 %, không đếm thừa)

Đối chiếu timeline CI replay iOS (artifact `ci-video-timeline.txt`, mẫu mỗi 5 s, replay ~5 fps) với các hiệp QA đã xác nhận (`engine_vs_qa.json`):

| Video | Recall engine | Rep engine đếm **ngoài** hiệp push-up | Ghi chú |
|---|---|---|---|
| pushup-1 | 18 / 103 = **17 %** | 7: 03:10 và 11:10 đang **quỳ/đứng chỉnh quần**, 03:35 đang hạ người vào tư thế, 06:00–06:10 và 06:40 **đứng kéo dây kháng lực** | 6/7 chắc chắn là đếm thừa |
| pushup-2 | 17 / 69 = **25 %** (so với 54 chuẩn: 31 %) | 13: 04:10 ngồi rồi quỳ; 13:05 ngồi khoanh chân; 18:40, 19:15 ngồi ôm gối; 21:00–22:30 (6 rep) **quay lưng ngồi/khom giãn cơ**; 28:20–28:40 (3 rep) quỳ cúi child's pose | 13/13 chắc chắn là đếm thừa; hiệp 6 (10 rep rõ ràng) engine đếm **0** |
| pushup-rest-regression | 20 / 200 = **10 %** | 0 | Đạt "không đếm thừa khi nghỉ"; recall rất thấp |

Kết luận QA: trên cả ba fixture, engine (bản CI, ML Kit trên simulator, 5 fps) **không đạt** tiêu chí ≥ 95 % và trên hai fixture có **đếm thừa khi người dùng đang ngồi/đứng/giãn cơ**. Hai lưu ý trước khi quy kết cho engine:

1. CI replay chạy ~5 fps (frames=3901 cho 780 s), trong khi máy thật 30 fps. Hysteresis có thể bỏ rep khi thiếu khung; số recall ở đây là của bản replay, chưa phải của máy thật. Cần đối chiếu với kết quả máy thật của owner (DEVICE_CHECKLIST_v2_staging §5).
2. Đếm thừa khi ngồi/đứng không phụ thuộc fps: pose "đúng" mà người không ở tư thế chống đẩy là lỗi placement gate / wrongPose, cần Dev xem (`placement`, `support_*` trong timeline tại các mốc trên).

Mục này được ghi thêm vào `QA_REPORT_v2.md` dưới mã **QA-21 (P0)**.

## 3. Cách làm (để PM/Dev tái lập)

1. Tải 4 video từ GitHub Release `ci-fixtures` (3 push-up; pushup-2 và rest-regression ghép 2 phần) và Google Drive (IMG_0967), kiểm SHA-256 (bảng §1).
2. `tools/extract_pose.py`: MediaPipe Pose Landmarker (full) trên mỗi khung thứ 3, ghi mũi/vai/khuỷu/cổ tay/hông/gối + timestamp `CAP_PROP_POS_MSEC` (rest-regression là VFR nên không được dùng chỉ số khung).
3. `tools/detect_reps.py` (push-up): tín hiệu **đầu hạ** `nose_y`, chỉ khi hai vai đủ rộng (`sh_w > 0.33`, tức đang ở gần camera trong tư thế chống đẩy), hysteresis đáy > 0.62 / đỉnh < 0.45 / biên độ ≥ 0.2; góc khuỷu chỉ hiển thị. `tools/detect_curl.py` (curl): cổ tay nâng so với vai, `find_peaks` prominence 0.3 trong 4 cửa sổ hiệp, gộp trái/phải trong 0.3 s.
4. Kiểm recall bằng ngưỡng thấp hơn (`*_extra`): pushup-1 thêm 6 ứng viên, pushup-2 thêm 12, rest-regression 0 — xem từng ô, tất cả là gật đầu với tay thẳng/quỳ/giãn cơ, không phải rep.
5. `tools/contact_sheet.py` dựng sheet; QA xem từng ô, đánh nhãn bằng `tools/apply_review.py`; `tools/strip.py` cắt dải 8 khung quanh các mốc engine đếm ngoài hiệp để xác minh.
6. Với IMG_0967: đối chiếu 65 mốc eye count sẵn có trong `clip_smoke_set.json` với 66 rep máy tìm được — khớp toàn bộ 65 mốc trong ±1.2 s; rep thừa duy nhất là #72 (682 s).

Giới hạn: QA xem bằng ảnh tĩnh ở đáy/đỉnh, không xem video chuyển động, nên độ sâu từng rep (nông/sâu) chỉ nhận định qua góc khuỷu; các ô PM XÉT ? là chỗ cần PM mở video.

## 4. Chi tiết từng video

### 4.1 pushup-1 (`pushup-test.mp4`): máy 103, QA giữ 103, nghi ngờ 1, loại 0

Người tập chống đẩy **gối** (knee push-up), 7 hiệp, giữa hiệp đứng/quỳ nghỉ và kéo dây kháng lực.

| Hiệp | Thời gian | Rep (QA) | #đầu–#cuối | Nghi ngờ | Engine CI (5 fps) |
|---|---|---|---|---|---|
| 1 | 00:46.02–01:17.71 | 22 | #1–#22 | — | 5 |
| 2 | 01:57.79–02:28.79 | 21 | #23–#43 | — | 3 |
| 3 | 03:58.77–04:36.85 | 16 | #44–#59 | #44 | 2 |
| 4 | 06:59.22–07:33.01 | 15 | #60–#74 | — | 2 |
| 5 | 09:45.88–10:04.86 | 10 | #75–#84 | — | 1 |
| 6 | 11:23.25–11:46.54 | 10 | #85–#94 | — | 4 |
| 7 | 12:32.23–12:56.33 | 9 | #95–#103 | — | 1 |
| **Tổng** | | **103** | | 1 | 18 trong hiệp + 7 ngoài hiệp = 25 |

- PM XÉT ?: #44 (03:58.77→04:00.37) vào hiệp từ tư thế quỳ, khuỷu 169° ở đáy.
- Engine ngoài hiệp: 03:10, 03:35, 06:00, 06:05, 06:10, 06:40, 11:10.

### 4.2 pushup-2 (`pushup-test-2.mp4`): máy 83, QA giữ 69, nghi ngờ 15, loại 14

Người tập chống đẩy **chuẩn** (full) nhưng video có nhiều đoạn khác: ngồi gập người (08:45–08:55), ngồi khoanh chân/ôm gối (13:00–19:20), quay lưng ngồi khom (21:00–22:35), một hiệp **dive-bomber** (19:52–20:21) và quỳ cúi giãn cơ cuối video (28:00–29:01).

| Hiệp | Thời gian | Rep (QA) | #đầu–#cuối | Nghi ngờ | Engine CI (5 fps) |
|---|---|---|---|---|---|
| 1 | 00:19.79–00:36.69 | 6 | #1–#6 | — | 4 |
| 2 | 01:07.58–01:32.13 | 6 | #7–#12 | — | 1 |
| 3 | 01:55.62–02:20.52 | 4 | #13–#16 | — | 2 |
| 4 | 04:24.08–04:49.46 | 6 | #17–#22 | — | 3 |
| 5 | 05:23.52–05:51.51 | 9 | #23–#31 | — | 1 |
| 6 | 10:12.71–10:31.11 | 10 | #34–#43 | — | **0** |
| 7 | 15:16.13–15:39.09 | 10 | #44–#53 | #44–#49 (6, nông: khuỷu 106–131° ở đáy) | 2 |
| 8 | 19:52.27–20:21.36 | 9 | #54–#69 | #54,56,58,60,62,64,66,67,69 (9, dive-bomber) | 2 |
| 9 | 24:32.80–25:17.38 | 9 | #70–#78 | — | 2 |
| **Tổng** | | **69** | | 15 | 17 trong hiệp + 13 ngoài hiệp = 30 |

- QA LOẠI: #32, #33 (08:45, 08:53) ngồi gập người giãn cơ; #55, #57, #59, #61, #63, #65, #68 là pha pike (đầu chúi xuống, tay thẳng) của dive-bomber, cùng một rep với ô liền trước/sau; #79–#83 (28:02–29:01) quỳ cúi child's pose, tay thẳng.
- Hiệp 8 là dive-bomber: mỗi rep đầu hạ hai lần (pike rồi lao người), máy tách thành 16; QA gộp còn 9. PM quyết có tính là push-up không.
- Engine ngoài hiệp (13): 04:10, 13:05, 18:40, 19:15, 21:00, 21:05, 21:25, 22:10 ×2, 22:30, 28:20, 28:30, 28:40.

### 4.3 pushup-rest-regression (`pushup-rest-regression.mp4`): máy 200, QA giữ 200, loại 0

Chống đẩy chuẩn, 10 hiệp ngắn xen nghỉ ngồi dài. Toàn bộ 200 ô đều là chống đẩy thật; các hiệp khớp hoàn toàn với `rest_intervals_ms` đã khai (không rep nào rơi vào khoảng nghỉ). Video VFR (trung bình 56.6 fps), sheet dùng timestamp mili-giây.

| Hiệp | Thời gian | Rep (QA) | #đầu–#cuối | Engine CI (5 fps) |
|---|---|---|---|---|
| 1 | 00:04.84–00:27.17 | 20 | #1–#20 | 1 |
| 2 | 02:51.12–03:12.01 | 20 | #21–#40 | 1 |
| 3 | 06:07.46–06:30.36 | 20 | #41–#60 | 0 |
| 4 | 10:26.68–10:49.99 | 20 | #61–#80 | 3 |
| 5 | 14:07.20–14:26.63 | 20 | #81–#100 | 3 |
| 6 | 17:00.17–17:21.59 | 19 | #101–#119 | 0 |
| 7 | 20:30.18–20:54.70 | 21 | #120–#140 | 2 |
| 8 | 24:00.33–24:22.65 | 20 | #141–#160 | 2 |
| 9 | 26:53.19–27:13.01 | 16 | #161–#176 | 5 |
| 10 | 30:00.44–30:26.98 | 24 | #177–#200 | 3 |
| **Tổng** | | **200** | | 20 trong hiệp + 0 ngoài hiệp |

### 4.4 IMG_0967 curl: máy 72, QA giữ 66, nghi ngờ 1 → đề xuất 65

Curl tạ đơn luân phiên, 4 hiệp; đơn vị rep = một lần co một tay (theo `rep_unit` trong manifest).

| Hiệp | Cửa sổ | QA giữ | Eye count sẵn có | Ghi chú |
|---|---|---|---|---|
| 1 | 00:06–00:58 | 19 | 19 | #1, #2, #5, #6, #7 ảnh đáy chụp lúc cúi nhặt tạ, đỉnh là curl thật |
| 2 | 03:50–04:38 | 14 | 14 | |
| 3 | 07:10–08:02 | 16 | 16 | |
| 4 | 10:30–11:26 | 17 (16 + #72) | 16 | #72 (11:20.4→11:22.5, hai tay cùng vung) là động tác đặt tạ, **PM XÉT ?** |

- QA LOẠI: #34–#37 (cúi đặt tạ, đi lại), #54, #55 (ghế trống / người ra khỏi khung).
- 65 mốc `image_left_ms`/`image_right_ms` sẵn có khớp 65/65 với rep máy tìm được (±1.2 s).

## 5. Câu hỏi cho PM

1. pushup-1 #44: tính hay không (103 hay 102)?
2. pushup-2: tính 6 rep nông (#44–#49) và 9 rep dive-bomber (#54–#69) không? Ground truth 54, 60, 63 hay 69?
3. IMG_0967 #72: giữ 65 (QA đề nghị) hay 66?
4. QA-21: có yêu cầu Dev chạy lại replay ở 30 fps trên máy thật trước khi kết luận recall không, và có coi đếm thừa khi ngồi/đứng là chặn 2.0 không?
