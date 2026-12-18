# QA-GT · Ground truth push-up do người đếm — brief QA

**Ưu tiên** P0 (điều kiện để M1/M2 của 2.0 có nghĩa) · **Ước lượng** M (QA) + S (PM xác nhận) · **Quyết định** L-D59 · **Không đổi** engine, baseline hay CI

## Vì sao
`test/fixtures/video_ground_truth.json` trên `main` có `human_ground_truth: null` cho cả 3 video push-up:
- `pushup-a` (pushup-1): baseline 25;
- `pushup-b` (pushup-2): baseline 30;
- `pushup-rest-regression`: chưa có baseline.

Hai số 25 và 30 là **regression baseline**, không phải số thật (R-02). Vì vậy tiêu chí M1 (≥ 95 % rep đúng) và M2 (0 rep thừa) trong `02_RELEASE_PLAN.md` §2 chưa đo được cho push-up.

## Đầu vào
| Fixture (CI `ios-ci.yml`) | Asset | Ghi chú |
|---|---|---|
| `pushup-1` | `pushup-test.mp4` | baseline app 25 |
| `pushup-2` | `pushup-test-2.mp4` | baseline app 30 |
| `pushup-rest-regression` | `pushup-rest-regression.mp4` (SHA-256 `1e1919ec…dc853`) | ~30,5 phút, các set ngắn xen 9 khoảng nghỉ dài (`rest_intervals_ms`) |

**Lấy video:** CI tải video theo `video_id` trong `ios-ci.yml`. Máy cloud có thể không tới được host chứa video. Nếu không tải được, báo PM; không tìm nguồn khác. Phương án dự phòng: owner gửi file, hoặc tạo artifact từ job CI (job này đã tải video).

**Công cụ:** `tool/clip_rep_sheet.py` (#129) vẽ contact sheet, mỗi rep một ô ở điểm đổi chiều (`#3 · 7,4 s`), kèm dải tín hiệu. Script chỉ *gợi ý*; số chính thức là số người xác nhận.

## Việc QA làm
1. Với mỗi video, chạy `clip_rep_sheet.py --exercise push_up`. Video dài: chia `--window` theo từng set (dùng `rest_intervals_ms` cho rest-regression), mỗi set một sheet.
2. Xem video ở 0,5×, đối chiếu từng ô. Đánh dấu:
   - **rep đủ:** xuống tới điểm thấp rồi lên lại;
   - **rep một phần:** không đủ biên độ. Ghi riêng, **không** tính vào ground truth;
   - **rep script bỏ sót:** thêm thời điểm;
   - **ô không phải rep** (nghỉ, chỉnh tư thế): gạch bỏ.
3. Lập bảng cho mỗi video: set, thời điểm bắt đầu–kết thúc, rep đủ, rep một phần, thời điểm từng rep (giây, 1 chữ số thập phân).
4. Với `pushup-rest-regression`: xác nhận **0 rep** trong mọi khoảng nghỉ. Nếu thấy chuyển động giống rep trong lúc nghỉ, ghi thời điểm. Đây là nơi dễ sinh rep thừa nhất.
5. Ghi kết quả vào `docs/qa/GROUND_TRUTH_PUSHUP.md`, ảnh sheet vào `docs/qa/ground_truth/`. Mở PR docs (chỉ `docs/qa/`). **Không** sửa `video_ground_truth.json`: việc đó làm sau khi PM xác nhận, trong PR riêng.

## PM xác nhận
- PM xem từng sheet và các thời điểm có ghi chú (rep một phần, rep bị gạch). Nếu cần, mở video tại đúng thời điểm đó.
- PM ghi "đã xác nhận, ngày …" và số cuối cùng vào `GROUND_TRUTH_PUSHUP.md`.
- Sau đó Dev/QA mở PR điền `human_ground_truth` và `human_reviewed: true`. Mỗi video có ghi chú "counted by QA, confirmed by PM <ngày>".

## Acceptance criteria
- AC1. Cả 3 video có bảng theo set, có thời điểm từng rep; rep một phần tách riêng.
- AC2. Mỗi rep đủ có một ô trong sheet; mỗi ô bị gạch có lý do.
- AC3. Rest-regression: mỗi khoảng nghỉ có kết luận "0 rep" hoặc danh sách thời điểm nghi ngờ.
- AC4. Kèm so sánh với số app hiện tại (baseline 25 / 30 và số mới nhất trong log CI): đúng, sót, thừa, % đúng. Chỉ là số tham khảo cho tới khi PM xác nhận.
- AC5. PR chỉ chứa `docs/qa/**`; không đổi code, fixture hay CI.

## Rủi ro
- Không tải được video trong cloud → báo PM ngay (xem "Lấy video").
- Góc quay có thể che rep → ghi "không xác định được" kèm thời điểm, không đoán.
