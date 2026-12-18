# Ground truth đếm rep bằng mắt — 4 video fixture (QA-GT, P0)

Ngày: **2026-12-18** · phiên QA độc lập · main @ `952d4cd` · yêu cầu của PM (uỷ quyền owner): contact sheet đánh số từng rep (khung ở đáy và đỉnh, timestamp) cho 3 fixture push-up và IMG_0967 curl, để PM xác nhận ground truth bằng mắt.

**Trạng thái: PM đã chốt 2026-12-18** theo quy tắc trong [`GROUND_TRUTH_RULES.md`](GROUND_TRUTH_RULES.md): pushup-1 = **102**, pushup-2 = **63**, pushup-rest-regression = **200**, IMG_0967 = **65**. Nhãn PM XÉT ? trên sheet là trạng thái trước khi chốt; quyết định từng ô nằm ở §5 và trong trường `pm_decision` của các file `*_reps.json`.

Ảnh và dữ liệu nằm trong `docs/qa/ground_truth/`:

| Video | Sheet | Tín hiệu | Dữ liệu rep (JSON, có nhãn QA) |
|---|---|---|---|
| pushup-1 (`pushup-test.mp4`, 780 s) | `pushup-1_p1..p4.jpg` | `pushup-1_signal.png` | `pushup-1_reps.json` |
| pushup-2 (`pushup-test-2.mp4`, 1801 s) | `pushup-2_p1..p3.jpg` | `pushup-2_signal.png` | `pushup-2_reps.json` |
| pushup-rest-regression (1830 s) | `pushup-rest-regression_p1..p8.jpg` | `pushup-rest-regression_signal.png` | `pushup-rest-regression_reps.json` |
| IMG_0967 curl (694 s) | `curl-img0967_p1..p3.jpg` | `curl-img0967_signal.png` | `curl-img0967_reps.json` |

Mỗi ô trên sheet: ảnh trái = **ĐÁY** (thấp nhất / co nhất), ảnh phải = **ĐỈNH**; dòng dưới là `#số`, `đáy mm:ss.ss  đỉnh mm:ss.ss`, góc khuỷu ở đáy → đỉnh. Nhãn **QA LOẠI** = QA đã loại (không tính); **PM XÉT ?** = QA giữ nhưng cần PM quyết. Số "QA giữ" trong tiêu đề sheet đã trừ các ô QA LOẠI.

## 1. Kết quả (số QA đếm, số PM chốt ở cột cuối)

| Video | SHA-256 khớp manifest | Máy phát hiện | QA loại | **QA giữ** | Trong đó PM XÉT ? | **Chắc chắn** | Engine CI replay (iOS, 5 fps) | **PM chốt** |
|---|---|---|---|---|---|---|---|---|
| pushup-1 | `8f85b87f…c14af` (CI asset) | 103 | 0 | **103** | 1 (#44) | 102 | 25 = 18 trong hiệp + **7 ngoài hiệp** | **102** |
| pushup-2 | `95ba6bf3…1a038` (CI asset) | 83 | 14 | **69** | 15 (#44–49 nông, #54–69 dive-bomber) | 54 | 30 = 17 trong hiệp + **13 ngoài hiệp** | **63** |
| pushup-rest-regression | `1e1919ec…dc853` ✔ | 200 | 0 | **200** | 0 | 200 | 20 (timeline) / 21 (result), **0 trong lúc nghỉ** | **200** |
| IMG_0967 curl | `51484f0a…71289` ✔ | 72 | 6 | 66 | 1 (#72) | **65** | (smoke set, measure-only) | **65** |

Đã ghi vào fixture (`human_reviewed: true`, `reviewed_by: "PM"`, `ground_truth_rules`):

- `pushup-a` (pushup-1) `human_ground_truth = 102`: #44 bị loại (§5).
- `pushup-b` (pushup-2) `human_ground_truth = 63`: tính 9 rep dive-bomber, loại 6 rep nông #44–#49. Bỏ trường `human_ground_truth_range`.
- `pushup-rest-regression` `human_ground_truth = 200`.
- IMG_0967 `human_ground_truth = 65`: #72 là vung tạ khi đặt xuống, không tính, trùng ghi chú sẵn có "At 682 s both dumbbells swing up part-way while setting them down: not counted".

Tổng `human_sets` của mỗi fixture bằng đúng `human_ground_truth` (test `a9_stabilization_test.dart` kiểm).

## 2. Phát hiện P0 đối với tiêu chí ship 2.0 (rep đúng ≥ 95 %, không đếm thừa)

Đối chiếu timeline CI replay iOS (artifact `ci-video-timeline.txt`, mẫu mỗi 5 s, replay ~5 fps) với các hiệp QA đã xác nhận (`engine_vs_qa.json`):

| Video | Recall engine | Rep engine đếm **ngoài** hiệp push-up | Ghi chú |
|---|---|---|---|
| pushup-1 | 18 / 102 = **18 %** | 7: 03:10 và 11:10 đang **quỳ/đứng chỉnh quần**, 03:35 đang hạ người vào tư thế, 06:00–06:10 và 06:40 **đứng kéo dây kháng lực** | 6/7 chắc chắn là đếm thừa |
| pushup-2 | ≤ 17 / 63 = **≤ 27 %** (2 rep engine ở hiệp 7 có thể rơi vào phần nông đã loại) | 13: 04:10 ngồi rồi quỳ; 13:05 ngồi khoanh chân; 18:40, 19:15 ngồi ôm gối; 21:00–22:30 (6 rep) **quay lưng ngồi/khom giãn cơ**; 28:20–28:40 (3 rep) quỳ cúi child's pose | 13/13 chắc chắn là đếm thừa; hiệp 6 (10 rep rõ ràng) engine đếm **0** |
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

### 4.1 pushup-1 (`pushup-test.mp4`): máy 103, QA giữ 103, nghi ngờ 1, loại 0 → PM chốt 102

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

- PM XÉT ?: #44 (03:58.77→04:00.37) vào hiệp từ tư thế quỳ, khuỷu 169° ở đáy. **Loại** (xem §5): hiệp 3 còn 15 rep, bắt đầu 04:04.
- Engine ngoài hiệp: 03:10, 03:35, 06:00, 06:05, 06:10, 06:40, 11:10.

### 4.2 pushup-2 (`pushup-test-2.mp4`): máy 83, QA giữ 69, nghi ngờ 15, loại 14 → PM chốt 63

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
- Hiệp 8 là dive-bomber: mỗi rep đầu hạ hai lần (pike rồi lao người), máy tách thành 16; QA gộp còn 9. **PM: tính** (biến thể đủ sâu).
- Hiệp 7: **PM: loại #44–#49** (nông), hiệp còn 4 rep #50–#53 (15:32.8–15:39.1).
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

### 4.4 IMG_0967 curl: máy 72, QA giữ 66, nghi ngờ 1 → PM chốt 65

Curl tạ đơn luân phiên, 4 hiệp; đơn vị rep = một lần co một tay (theo `rep_unit` trong manifest).

| Hiệp | Cửa sổ | QA giữ | Eye count sẵn có | Ghi chú |
|---|---|---|---|---|
| 1 | 00:06–00:58 | 19 | 19 | #1, #2, #5, #6, #7 ảnh đáy chụp lúc cúi nhặt tạ, đỉnh là curl thật |
| 2 | 03:50–04:38 | 14 | 14 | |
| 3 | 07:10–08:02 | 16 | 16 | |
| 4 | 10:30–11:26 | 17 (16 + #72) | 16 | #72 (11:20.4→11:22.5, hai tay cùng vung) là động tác đặt tạ, **PM: không tính** |

- QA LOẠI: #34–#37 (cúi đặt tạ, đi lại), #54, #55 (ghế trống / người ra khỏi khung).
- 65 mốc `image_left_ms`/`image_right_ms` sẵn có khớp 65/65 với rep máy tìm được (±1.2 s).

## 5. Quyết định của PM (2026-12-18)

Nguyên tắc "PT thật sẽ đếm gì", ghi đầy đủ ở [`GROUND_TRUTH_RULES.md`](GROUND_TRUTH_RULES.md).

| Câu hỏi | Quyết định | Lý do theo quy tắc |
|---|---|---|
| pushup-1 #44 | **Không tính → 102** | QA áp quy tắc PM giao: khuỷu đo được 169° ở đáy và 166° ở đỉnh, tức tay không gập. Strip khung 03:57–04:02 cho thấy người đang cúi giãn tay thẳng rồi chống lên tư thế bò. Đầu hạ do đổi tư thế, không phải rep (R3, R4). |
| pushup-2 | **63** | 9 rep dive-bomber đủ sâu nên tính (R2). 6 rep #44–#49 nông nên loại (R3): khuỷu 106–131°, đầu chỉ hạ tới 0,72–0,77 khung hình so với 0,84–0,96 ở các rep lân cận. |
| IMG_0967 #72 | **Không tính → 65** | Vung tạ khi đặt xuống không phải rep (R4). |

Lưu ý góc 2D: trong pushup-1, 56/103 rep có góc khuỷu đo được > 100° dù đầu hạ cùng biên độ, và strip khung cho thấy ngực xuống sát sàn. Camera đặt chính diện làm góc khuỷu 2D lớn hơn thực tế. Vì thế quy tắc dùng độ sâu so với rep lân cận làm tiêu chí chính khi camera chính diện (R3 trong `GROUND_TRUTH_RULES.md`).

## 6. Câu còn mở cho PM

1. QA-21: có yêu cầu Dev chạy lại replay ở 30 fps trên máy thật trước khi kết luận recall không, và có coi đếm thừa khi ngồi/đứng là chặn 2.0 không?

## 7. Vì sao CI replay báo 25 / 30 / 21 trong khi video có 102 / 63 / 200 rep

- **Cùng video, cùng đoạn.** CI replay chạy hết cả video, không cắt đoạn.
- **Khác fps.** Simulator và emulator chỉ xử lý khoảng 5 khung hình mỗi giây, ví dụ 3901 khung cho 780 s của pushup-1. Máy thật xử lý 30 fps. Một rep khoảng 1 giây chỉ có khoảng 5 khung, và pha xuống–lên chỉ 2–3 khung. Bộ đếm hysteresis cần thấy rõ cả đáy và đỉnh nên dễ bỏ lỡ.
- **Baseline chỉ là mốc phát hiện thay đổi.** `current_engine_count` (25, 30) là số engine tự đếm trên replay. `check_video_rep_baseline.py` đòi số mới **bằng đúng** số đó, tăng hay giảm đều đỏ. Nó báo engine vừa đổi hành vi để người xem lại, không đo độ đúng. 25 còn gồm 7 rep đếm thừa ngoài hiệp, nên "25 xanh" không có nghĩa là 25 rep đúng.
- **Con số 21.** Đó là `hud_reps` của pushup-rest-regression; timeline 5 giây ghi 20 trong hiệp và 0 lúc nghỉ. Fixture này không có baseline số. Gate của nó (`check_video_rest_timeline.py`) chỉ kiểm không tăng rep khi nghỉ. Riêng 21 cũng trùng `previous_engine_count` của pushup-2 trước PR #94.

**Đặt tiêu chí ≥ 95 % ở đâu:** so số engine với `human_ground_truth` và `human_sets` theo từng hiệp. Recall tính trong hiệp. Rep đếm ngoài hiệp là đếm thừa, mục tiêu bằng 0. Phép đo phải chạy ở tốc độ khung như máy thật: replay 30 fps, tức xử lý mọi khung không bỏ, hoặc chạy máy thật theo DEVICE_CHECKLIST. Không dùng replay 5 fps của CI làm số đo độ đúng. Baseline CI giữ nguyên vai trò phát hiện thay đổi.
