# Quy tắc ground truth đếm rep (áp dụng cho mọi fixture)

Ban hành: **2026-12-18**, PM (được owner uỷ quyền) chốt. QA ghi lại. Áp dụng cho mọi video fixture, smoke clip và bản ghi máy thật dùng để đo tiêu chí ship "rep đúng ≥ 95 %, 0 rep thừa".

Nguyên tắc gốc: **đếm như một PT thật đứng cạnh người tập**. Rep nào PT sẽ đếm cho học viên thì tính, rep nào PT sẽ nói "cái đó chưa tính" thì không tính.

## Quy tắc

| Mã | Quy tắc | Ví dụ đã áp dụng |
|---|---|---|
| **R1** | Rep **đủ biên độ** thì tính: đi từ đỉnh xuống đáy và trở lại đỉnh, cùng độ sâu với các rep lân cận trong hiệp. | Phần lớn rep của 3 fixture push-up. |
| **R2** | **Biến thể đủ sâu** của cùng động tác vẫn tính, mỗi chu kỳ là 1 rep dù đầu/thân hạ hai lần trong chu kỳ. | Dive-bomber pushup-2 19:52–20:21: tính 9 rep, không tính 16. |
| **R3** | Rep **nông** không tính. Push-up được coi là nông khi khuỷu gập > 100° ở đáy, hoặc ngực/đầu dừng rõ ràng cao hơn các rep lân cận. | pushup-2 #44–#49: khuỷu 106–131°, đầu hạ tới 0,72–0,77 so với 0,84–0,96 ở rep lân cận, nên loại. |
| **R4** | Động tác **không phải rep** thì không tính: đổi tư thế, vào/ra hiệp, giãn cơ, đặt/nhặt dụng cụ, đứng, ngồi, quỳ. | pushup-1 #44 (chuyển từ cúi giãn sang tư thế bò, tay thẳng); IMG_0967 #72 (vung tạ khi đặt xuống); pushup-2 #32–#33, #79–#83 (ngồi giãn, child's pose). |
| **R5** | Rep **dở chừng** không tính: xuống rồi bỏ, không lên lại đỉnh, hoặc dừng nửa chừng để nghỉ. | Chưa gặp trong 4 fixture hiện có. |
| **R6** | Curl: rep là **một lần co một tay** từ duỗi lên co và hạ lại. Hai tay cùng lúc tính theo `rep_unit` của manifest. Vung tạ lấy đà khi nhặt/đặt không tính (R4). | IMG_0967 = 65. |

## Cách đo khi áp quy tắc

1. **Góc khuỷu 2D chỉ đáng tin khi camera đặt ngang (nhìn từ bên).** Khi camera đặt chính diện, góc khuỷu đo từ khung hình bị lớn hơn thực tế. Ví dụ pushup-1 có 56/103 rep đo > 100° dù ngực xuống sát sàn. Khi đó dùng **độ sâu so với rep lân cận** (vị trí đầu/vai ở đáy) làm tiêu chí chính cho R3, và góc chỉ để tham khảo.
2. **Nghi ngờ thì xem khung hình.** Rep nào chỉ số đo nằm sát ngưỡng thì QA xuất strip khung quanh mốc đó (script `docs/qa/ground_truth/tools/strip.py`) và quyết theo R1–R5. Ghi lý do vào trường `pm_reason` của file `*_reps.json`.
3. **Tổng theo hiệp phải khớp.** `human_sets` có dạng `[start_s, end_s, reps]`. Tổng cột reps phải bằng `human_ground_truth`, và test `a9_stabilization_test.dart` kiểm điều này. Khung thời gian của hiệp bắt đầu ở rep tính đầu tiên.
4. **Không còn ô mở.** Sau khi PM chốt, `human_ground_truth_doubtful = 0`, không còn `human_ground_truth_range`, và có `human_reviewed: true`, `reviewed_by`, `reviewed_on`, `ground_truth_rules: "docs/qa/GROUND_TRUTH_RULES.md"`.

## Cách dùng để đo tiêu chí ship

- **Recall** = số rep engine đếm **trong** các hiệp ÷ `human_ground_truth`. Ngưỡng ship 2.0 là ≥ 95 %.
- **Rep thừa** = mọi rep engine đếm **ngoài** các hiệp, cộng phần vượt quá số người đếm trong một hiệp. Ngưỡng ship là 0.
- Đo ở tốc độ khung như máy thật, tức xử lý mọi khung ở 30 fps, hoặc đo trên máy thật. Replay CI ~5 fps chỉ dùng để phát hiện thay đổi (`current_engine_count`), không dùng làm số đo độ đúng.

## Quy trình cho fixture mới

1. QA tạo contact sheet đánh số và file `*_reps.json` bằng công cụ trong `docs/qa/ground_truth/tools/`.
2. QA tự áp R1–R6 và đánh dấu ô còn nghi ngờ.
3. PM xem sheet và chốt từng ô nghi ngờ theo quy tắc này.
4. QA ghi vào manifest, cập nhật test và mở PR chỉ chứa docs/qa và fixture/test.

Đổi quy tắc cần PM chốt lại và đếm lại mọi fixture bị ảnh hưởng.
