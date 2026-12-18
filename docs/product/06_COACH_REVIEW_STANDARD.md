# 06 · Chuẩn nội dung Coach review ("như PT thật")

Ngày **2026-12-18** · PM. Áp dụng cho `ai-request` kind `workout_review` (Coach review sau buổi tập, 1 credit) và cho bản dự phòng trên máy. Brief triển khai: `briefs/BR-05_DEV.md`. Đây là vế **"được nhìn thấy"** của core loop (`04_PRODUCT_STRATEGY.md` §4).

> Tên gọi: brief được đặt là **BR-05**. Mã "AC-05" trong handoff đã được dùng cho **Body check-in** (`AI_COACH_PT_HANDOFF.md`, D-37..D-40), nên không dùng lại để tránh nhầm.

## 1. Định dạng: đúng 3 câu, mỗi câu một việc

| Câu | Trường JSON | Nội dung | Bắt buộc |
|---|---|---|---|
| 1 | `compare` | Số liệu **buổi này so với buổi trước cùng bài**: rep (tổng hoặc theo set), nhịp (giây/rep), thời gian nghỉ giữa set **nếu đo được**. Ít nhất 1 con số của buổi này. Nếu chưa có buổi trước thì nói "buổi đầu tiên" kèm số của buổi này | ≥ 1 số; mọi số phải có trong dữ liệu |
| 2 | `good` | **Một** điều làm tốt, có căn cứ trong số liệu: giữ nhịp, set cuối không tụt, ít rep bị đánh dấu, đạt mục tiêu… | Gắn với một chỉ số cụ thể |
| 3 | `next` | **Một** việc cụ thể cho buổi sau: bài, set × rep (hoặc giây), nghỉ, hoặc một điểm kỹ thuật đo được | Có con số hoặc hành động đo được; tăng ≤ ~10 % (08 §4) |

**Giới hạn:**
- Mỗi câu ≤ 160 ký tự, chỉ 1 câu (không có dấu chấm câu giữa câu).
- Tổng ≤ 3 câu.
- Không emoji, không dấu chấm than.

**Giọng:**
- Như một PT nói trực tiếp với người tập: ngắn, cụ thể, xưng "bạn" (VI) / "you" (EN).
- Không khen chung chung, không suy diễn ngoài số liệu.
- Không bình luận ngoại hình, cân nặng hay chẩn đoán (08 §4).

**Ngôn ngữ:**
- EN là gốc (D-41). VI viết tự nhiên, không dịch từng chữ.
- Dùng thuật ngữ của app: rep, set, nhịp, nghỉ, hít đất, cuốn tạ đơn.

## 2. Danh sách cấm

Server và app cùng chặn, không phân biệt hoa thường. Một câu chứa cụm cấm thì cả review bị coi là không hợp lệ.

| EN | VI |
|---|---|
| great job, good job, well done, nice work, awesome, amazing, incredible, fantastic | làm tốt lắm, tuyệt vời, xuất sắc, quá đỉnh, đỉnh, giỏi lắm |
| keep it up, keep up the good work, keep going, you got this, crushing it, beast | cố lên, tiếp tục phát huy, giữ vững phong độ, chiến tiếp |
| stay consistent, consistency is key, every rep counts, no pain no gain | hãy kiên trì, kiên trì là chìa khoá, mỗi rep đều có giá trị |
| listen to your body (trừ câu an toàn), perfect form, flawless | lắng nghe cơ thể (trừ câu an toàn), form hoàn hảo, chuẩn không cần chỉnh |
| diet, calories, protein, weight loss, fat, skinny, bulky | ăn kiêng, calo, protein, giảm cân, mỡ, gầy, béo |

Câu an toàn khi người dùng báo đau đi theo D-34 (AC-03e), không qua chuẩn này.

## 3. Số liệu được dùng

Mọi con số trong câu phải là một trong các loại sau. Ngoài ra không được có số nào khác.
- Số có trong `context.workout`.
- Số có trong `context.previous`.
- Hiệu của hai số trên, hoặc phần trăm thay đổi giữa chúng (làm tròn).
- Mục tiêu buổi sau trong `next_session`.
- Số 0 (ví dụ "0 rep bị đánh dấu").

| Trường | Nguồn hiện có (`main`) | Ghi chú |
|---|---|---|
| `reps`, `sets`, `target_reps`, `duration_seconds` | `WorkoutRecord.toAiPayload()` | có |
| `avg_rep_sec` (nhịp), `flagged_reps`, `quality_score` | `WorkoutQuality.toAiPayload()` | có khi `has_enough_data` |
| `set_reps[]` (rep theo set) | **mới**, tính trên máy từ `rep_details[].set` | BR-05 PR A |
| `rest_avg_sec` (nghỉ trung bình giữa set) | **mới** nếu đo được (Dev xác nhận nguồn: mốc thời gian rep hoặc `routine.restSeconds` thực tế); không đo được thì **bỏ trống**, và câu 1 không nói về nghỉ | BR-05 PR A |
| `context.previous` | **mới**: `toAiPayload()` của buổi trước cùng bài, app gửi | BR-05 PR A |

## 4. Mười ví dụ (dữ liệu chung)

Buổi này, hít đất: 3 set, `set_reps` [13, 12, 11] = 36 rep, `avg_rep_sec` 2.1, `rest_avg_sec` 75, `flagged_reps` 1, mục tiêu 3 × 12.
Buổi trước (thứ Hai): 3 set, [12, 11, 9] = 32 rep, `avg_rep_sec` 2.4, `rest_avg_sec` 90, `flagged_reps` 3.

### Tốt

T1–T2 dùng dữ liệu chung ở trên. T3–T5 là các tình huống khác; số trong câu là số của tình huống đó.

**T1**
- EN:
  1. 36 push-ups, 4 more than Monday, at 2.1 s per rep instead of 2.4, with 75 s rest instead of 90.
  2. Your last set held 11 reps where Monday's dropped to 9, so the end of the workout is getting stronger.
  3. Next time do 3 × 13 with 75 s rest, and end a set when a rep no longer reaches full depth.
- VI:
  1. 36 rep hít đất, hơn thứ Hai 4 rep, nhịp 2,1 giây/rep thay vì 2,4, nghỉ 75 giây thay vì 90.
  2. Set cuối giữ được 11 rep trong khi thứ Hai tụt còn 9, phần cuối buổi của bạn đang khoẻ lên.
  3. Buổi sau làm 3 × 13, nghỉ 75 giây, và dừng set khi rep không còn xuống đủ sâu.

**T2** (nhấn vào chất lượng)
- EN:
  1. 3 sets of 13, 12 and 11 push-ups, with flagged reps down from 3 to 1.
  2. You kept 2.1 s per rep across all three sets, which shows the pace is controlled, not rushed.
  3. Keep 3 × 12 next time and aim for 0 flagged reps before adding more.
- VI:
  1. 3 set hít đất 13, 12 và 11 rep, số rep bị đánh dấu giảm từ 3 xuống 1.
  2. Bạn giữ 2,1 giây/rep suốt cả ba set, nhịp đang được kiểm soát chứ không vội.
  3. Buổi sau giữ 3 × 12 và đặt mục tiêu 0 rep bị đánh dấu trước khi tăng thêm.

**T3** (buổi đầu tiên, chưa có buổi trước)
- EN:
  1. First push-up workout logged: 3 sets, 26 reps, about 2.5 s per rep.
  2. All three sets reached at least 8 reps, a solid base to build on.
  3. Next time repeat 3 × 9 with 90 s rest so we have a fair comparison.
- VI:
  1. Buổi hít đất đầu tiên: 3 set, 26 rep, khoảng 2,5 giây/rep.
  2. Cả ba set đều đạt từ 8 rep trở lên, đủ làm nền để tăng dần.
  3. Buổi sau lặp lại 3 × 9, nghỉ 90 giây để có số so sánh công bằng.

**T4** (buổi kém hơn, không đổ lỗi)
- EN:
  1. 28 reps today against 32 on Monday, with rest up from 90 s to 120 s.
  2. The first set still reached 12 reps, the same as Monday.
  3. Keep 3 × 10 next time with 90 s rest, and only move up once all three sets reach 10.
- VI:
  1. Hôm nay 28 rep so với 32 rep hôm thứ Hai, thời gian nghỉ tăng từ 90 lên 120 giây.
  2. Set đầu vẫn đạt 12 rep, bằng thứ Hai.
  3. Buổi sau giữ 3 × 10, nghỉ 90 giây, và chỉ tăng khi cả ba set đều đạt 10.

**T5** (thiếu số liệu chất lượng)
- EN:
  1. 30 reps in 3 sets, 2 more than last time; the camera didn't see enough to measure pace today.
  2. You hit the 3 × 10 target in every set.
  3. Next time place the phone a little farther back at hip height so pace can be measured, and try 3 × 11.
- VI:
  1. 30 rep trong 3 set, hơn lần trước 2 rep; hôm nay camera chưa thấy đủ để đo nhịp.
  2. Bạn đạt mục tiêu 3 × 10 ở cả ba set.
  3. Buổi sau đặt máy lùi xa hơn một chút, ngang hông để đo được nhịp, và thử 3 × 11.

### Xấu (và vì sao)

| # | Câu | Lỗi |
|---|---|---|
| X1 | "Great job today! Keep up the good work and stay consistent." / "Làm tốt lắm! Cố lên nhé." | Cụm cấm; không có số; không có việc cho buổi sau |
| X2 | "You did 36 reps, 4 more, 2.1 s per rep, 75 s rest, quality 82, flagged 1, duration 6 min, and your form is improving and your pace is better." | Dồn số liệu, nhiều ý trong 1 câu, > 160 ký tự, "quality 82" không giải thích |
| X3 | "Your form was perfect and your chest is getting bigger." | "perfect form" là cụm cấm; khen không có căn cứ; bình luận ngoại hình |
| X4 | "Next time do 3 × 20." | Tăng từ 12 lên 20 (> 10 %); không có câu so sánh và câu làm tốt |
| X5 | "You did 40 reps, up from 30." | Số không có trong dữ liệu (bịa) |

## 5. Khi không có mạng hoặc AI lỗi

App dựng 3 câu từ **mẫu** trên máy với cùng định dạng và cùng số liệu. Bản này:
- không gọi AI, không trừ credit;
- có nhãn nhỏ "Summary from your numbers" / "Tóm tắt từ số liệu của bạn", không gọi là Coach.

Mẫu (chọn theo tình huống, điền số):

| Tình huống | Câu 1 | Câu 2 | Câu 3 |
|---|---|---|---|
| Có buổi trước, rep tăng | "{reps} reps, {delta} more than {day}{pace_clause}{rest_clause}." | Chỉ số tốt nhất theo thứ tự: set cuối không tụt → ít rep đánh dấu hơn → đạt mục tiêu → nhịp đều | "Next time: {sets} × {next_reps}{rest_next}." (+1 rep/set, ≤ 10 %) |
| Có buổi trước, rep giảm/bằng | "{reps} reps against {prev_reps} on {day}{rest_clause}." | Set tốt nhất: "Your best set reached {best} reps." | Giữ mục tiêu: "Keep {sets} × {target} until every set reaches it." |
| Buổi đầu | "First {exercise} workout: {sets} sets, {reps} reps{pace_clause}." | "Every set reached at least {min_set} reps." | "Next time repeat {sets} × {min_set+1} so you can compare." |

Bản VI tương ứng do Dev viết trong ARB. Các mẫu phải tự qua được validator của mục 6.

## 6. Kiểm tra tự động (dùng chung server + app)

Một review được giao cho người dùng chỉ khi qua **hết** các điều kiện:
1. Đúng 3 trường `compare`, `good`, `next`, không rỗng.
2. Mỗi trường là 1 câu, ≤ 160 ký tự, không emoji, không "!".
3. Không chứa cụm nào trong danh sách cấm (mục 2).
4. Câu 1 có ≥ 1 số; câu 3 có ≥ 1 số hoặc thuộc danh sách hành động kỹ thuật cho phép (`next_action` enum, xem BR-05).
5. **Mọi** số trong 3 câu thuộc tập số cho phép (mục 3). So sánh sau khi chuẩn hoá dấu thập phân "," ↔ ".", bỏ đơn vị, và chấp nhận số đã làm tròn tới 0 hoặc 1 chữ số thập phân của một số cho phép (1,95 → 2 hoặc 2,0 hoặc 1,95).
6. Ngôn ngữ đúng `locale`: VI có dấu tiếng Việt; EN không có ký tự tiếng Việt.

Không qua → server hoàn credit, trả `error: "invalid_answer"`, app hiện bản mẫu ở mục 5 (D-33: lỗi không bị trừ).
