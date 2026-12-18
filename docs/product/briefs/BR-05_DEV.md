# BR-05 · Coach review như PT thật — brief Dev

**Backlog:** AIC-11 (mới), AIC-03, AIC-04, AIC-06.

**Ưu tiên**
- PR A + PR B: **P0** cho 2.0. Đây là vế "được nhìn thấy" của core loop, và 2.0 bật AI Coach v2.
- PR C: **P1**. Stub hiện tại vẫn chạy được, nên làm trước RC nếu kịp, không thì đưa vào 2.1.

**Ước lượng:** M + M + L.

**Phụ thuộc**
- Owner deploy migration và function (08 §6).
- DN-3 = B: mọi kind có giá ≤ 1.
- DN-4 = A: chỉ Groq.

**Rủi ro store**
- 1.4.1: không lời khuyên y tế.
- 5.1.1 / 5.1.2: không thêm loại dữ liệu mới. Riêng PR C phải kiểm lại lời văn policy §8 (xem dưới).

**Chuẩn nội dung:** `docs/product/06_COACH_REVIEW_STANDARD.md`. Đây là nguồn duy nhất cho định dạng 3 câu, danh sách cấm, số liệu được dùng, 10 ví dụ và mẫu dự phòng.

Tên gọi: không dùng "AC-05", vì mã này đã là Body check-in trong handoff.

## Hiện trạng (`main` @ `952d4cd`)
- `workout_review` trả `{summary, fixes[2-3], next_session[]}`. Prompt chỉ có một câu yêu cầu chung (`prompts.ts:105-112`). Validator chỉ cắt độ dài (`schema.ts`, `CAPS.text` 1200).
- App gửi `WorkoutRecord.toAiPayload()`: reps, sets, target, duration, quality (`avg_rep_sec`, `flagged_reps`, `quality_score`…). Không có rep theo set, thời gian nghỉ hay buổi trước. Phần so sánh "Compared with last time" được tính trên máy (`coach_trend.dart`).
- `ai_credit_consume` luôn trừ 1 (`20261125000100_ai_coach_v2.sql`).
- Chưa có kind `daily_pick` / `week_plan`. App dùng stub 1 (pick dựng trên máy) và stub 5 (week chỉ đổi target), theo `10_AI_COACH_PT_UI.md`.

## PR A · App: dữ liệu + hiển thị + dự phòng
1. **Payload `workout_review`** (chỉ thêm, không đổi khoá cũ):
   - `set_reps[]`: tính từ `rep_details[].set`.
   - `rest_avg_sec`: chỉ gửi khi đo được. Dev xác nhận nguồn: mốc thời gian rep hoặc thời gian nghỉ thực tế của routine, ghi rõ trong PR. Không đo được thì **không gửi khoá**.
   - `context.previous`: `toAiPayload()` của buổi trước cùng bài, kèm `set_reps`, `rest_avg_sec` và `day` (thứ, theo locale).
   - Vẫn không gửi gì ngoài số liệu (08 §3).
2. **Luật chung** trong một file `supabase/contracts/coach_review_rules.json`:
   - danh sách cấm EN/VI;
   - giới hạn: 3 câu, 160 ký tự;
   - enum `next_action`.

   App giữ một bản copy trong assets. Test so sánh byte hai bản (giống quy ước ARB).
3. **Validator Dart** theo `06` §6, gồm cả kiểm tra "mọi số thuộc tập cho phép". App kiểm lại sau server.
4. **Bản dự phòng trên máy** theo `06` §5, dùng khi:
   - offline: không gửi request, không trừ credit;
   - server trả `invalid_answer` hoặc lỗi.

   Dùng mẫu EN/VI trong ARB và nhãn "Summary from your numbers" / "Tóm tắt từ số liệu của bạn".
5. **`CoachReviewPage`** hiện 3 câu theo thứ tự, mỗi câu một dòng, không gạch đầu dòng.
   - "Apply to plan" giữ nguyên (D-35), dùng `next_session`.
   - Khối "Compared with last time" trên máy được **bỏ** khi có câu 1, để tránh lặp; giữ lại khi đang hiện bản dự phòng.

## PR B · Server: schema + prompt `workout_review` v3
1. **Response mới:**
   ```
   {
     compare: string,
     good: string,
     next: string,
     next_action: "same" | "add_rep" | "add_set" | "less_rest" | "more_rest" | "depth" | "pace" | "placement",
     next_session: [...]
   }
   ```
   - Thêm `review_version: 3` vào request.
   - Vẫn trả `summary` (= 3 câu nối lại) và `fixes` (= [`next`]) để bản app cũ trên staging không vỡ.
   - JSON Schema: đóng, mọi trường bắt buộc.
2. **Prompt** (`prompts.ts`, EN/VI) gồm:
   - vai PT;
   - quy tắc 3 câu của `06` §1;
   - danh sách cấm;
   - "chỉ dùng số trong context; nếu thiếu số nghỉ thì không nói về nghỉ";
   - 1 ví dụ tốt (T1) làm few-shot;
   - `PT_RULES` hiện có (08 §4) giữ nguyên.
3. **Validator TS** theo `06` §6, dùng chung `coach_review_rules.json`. Tập số cho phép được dựng từ `context.workout`, `context.previous`, các hiệu và phần trăm làm tròn, `next_session`, và 0.
4. **Không hợp lệ:** gọi lại provider **1 lần** với lời nhắc sửa lỗi (không trừ thêm). Vẫn sai thì hoàn credit và trả 422 `{error: "invalid_answer"}`. Log chỉ ghi `outcome: invalid` và tên luật bị vi phạm, không ghi nội dung.
5. **Giữ chặn target:** `next_session` ngoài giới hạn plan vẫn bị bỏ, và câu 3 không được nêu một target đã bị bỏ.

## PR C · Server: `daily_pick` (0 credit) và `week_plan` (1 credit), bỏ stub
1. **Migration mới:**
   - `ai_credit_consume(p_user, p_request_id, p_kind, p_amount int)`, giá do function truyền theo bảng `KIND_COST`: `daily_pick` 0, mọi kind khác 1 (DN-3 = B).
   - Với giá 0: không ghi ledger trừ tiền, nhưng vẫn đếm vào `ai_usage_counts` cho `AI_MONTHLY_LIMIT_TOTAL`, **không** đếm vào giới hạn theo người/ngày.
2. **`daily_pick`:**
   - Mỗi người tối đa 1 lần mỗi ngày UTC. Bảng `ai_daily_pick(user_id, day, answer jsonb)`, RLS chỉ chủ sở hữu đọc. Lần gọi thứ hai cùng ngày trả bản đã lưu, không gọi provider.
   - Response: `{exercise, sets, reps|seconds, rest, reason}`. `reason` là 1 câu ≤ 160 ký tự, có số, qua danh sách cấm.
   - Điều kiện: D-31 (lần mở Home đầu tiên trong ngày, online, có consent coach, không chạy nền), D-32 (≥ 3 buổi). App bỏ stub 1, giữ lựa chọn trên máy làm dự phòng khi lỗi hoặc offline.
3. **`week_plan`:**
   - Response: `{days: [{date, current: targets[], suggested: targets[], move_to?: date, rest: bool}], summary}`, giá 1.
   - App bỏ stub 5. Accept chỉ đổi buổi đã lên lịch (D-35), có Undo; dời buổi đi qua `PlanRepository` (reschedule hiện có).
4. **Policy:** `daily_pick` tự gửi một request mỗi ngày khi người dùng mở Home (đã consent). Dev đọc lại mục 8 của policy và consent v2.
   - Nếu chưa nói tới việc này, mở PR privacy riêng, không bật PR C trước khi PR privacy được merge.
   - App Privacy / Data safety: cùng loại dữ liệu, không đổi.
5. **Contract:** cập nhật `supabase/contracts/credits.json` (kinds, giá, 422).

## Bộ 20 buổi mẫu
File `supabase/functions/ai-request/fixtures/review_samples.json`, dùng chung cho test TS và Dart. Mỗi mẫu có `workout`, `previous` (có thể null), `plan`, `locale`.

| # | Tình huống |
|---|---|
| 1–2 | Push-up, rep tăng, có nhịp + nghỉ (EN, VI) |
| 3–4 | Push-up, rep giảm, nghỉ dài hơn (EN, VI) |
| 5–6 | Buổi đầu tiên, không có `previous` (EN, VI) |
| 7 | Thiếu quality (`has_enough_data` false) |
| 8 | Không đo được nghỉ (không có `rest_avg_sec`) |
| 9 | Một set duy nhất |
| 10 | Rep bằng buổi trước, nhịp chậm hơn |
| 11 | Nhiều rep bị đánh dấu (flagged tăng) |
| 12 | Đạt đúng mục tiêu mọi set |
| 13 | Vượt mục tiêu > 20 % (câu 3 vẫn chỉ tăng ≤ 10 %) |
| 14 | Buổi partial (khôi phục) |
| 15 | Push-up hẹn giờ 45 s (timed) |
| 16 | Curl với cờ `ENABLE_CURL_CAMERA` (bài khác profile) |
| 17 | Buổi trước cách 14 ngày |
| 18 | Số lẻ thập phân: nhịp 1,95 giây; câu viết "2,0" hoặc "1.95" đều phải được chấp nhận (luật làm tròn ở `06` §6) |
| 19 | Rep rất thấp (3 rep) |
| 20 | Plan có progressive overload bật, có suggestion mở |

## Acceptance criteria (đo được)
- **AC1.** Mọi review giao cho người dùng, từ server hay dự phòng, qua 100 % luật `06` §6. Test chạy validator trên mọi đường trả về.
- **AC2.** Bản dự phòng trên máy cho cả 20 mẫu × 2 ngôn ngữ qua validator, đúng 3 câu, mỗi câu ≤ 160 ký tự. Unit test Dart.
- **AC3.** Validator **từ chối** cả 5 ví dụ xấu X1–X5 và **chấp nhận** cả 5 ví dụ tốt T1–T5 (EN và VI), trên cả TS và Dart.
- **AC4.** Câu 1 luôn có ≥ 1 số của buổi này. Mọi số đều thuộc tập cho phép. Mẫu 8 (không đo được nghỉ) không nhắc đến nghỉ.
- **AC5.** Eval thật: script `tool/eval_coach_review.ts` chạy trên staging với Groq, owner chạy, không chạy trong CI. Chạy 20 mẫu × 2 ngôn ngữ; **≥ 36/40 câu trả lời qua validator ngay lần đầu**, và 40/40 sau tối đa 1 lần gọi lại. Báo cáo JSON chỉ chứa luật bị vi phạm, đưa vào PR.
- **AC6.** `invalid_answer` sau lần gọi lại → credit được hoàn. Test Deno kiểm số dư trước/sau bằng 0.
- **AC7.** Offline: không có request, không trừ credit, hiện bản dự phòng có nhãn. Widget test.
- **AC8 (PR C).**
  - `daily_pick` gọi 2 lần cùng ngày → provider chỉ được gọi 1 lần, số dư không đổi.
  - `week_plan` trừ đúng 1.
  - Giới hạn tháng tính cả `daily_pick`.
  - Test RLS cho `ai_daily_pick`.
- **AC9.** Log không chứa nội dung, số liệu hay user id. Mở rộng `coach_v2_test.ts` hiện có.
- **AC10.** Cờ `ENABLE_AI_COACH_V2` tắt → app không đổi gì.

## Test
- Deno (`deno test --no-remote`):
  - schema v3, validator (5 tốt / 5 xấu, 20 mẫu với câu trả lời giả của provider);
  - retry 1 lần rồi refund;
  - `KIND_COST`;
  - `daily_pick` cache;
  - `week_plan` schema.
- Dart:
  - validator;
  - bản dự phòng (20 × 2);
  - payload (`set_reps`, `rest_avg_sec`, `previous`);
  - `CoachReviewPage` 3 dòng, EN/VI, cỡ chữ 2.0;
  - luật JSON khớp byte với bản server.
- SQL: migration lên/xuống trên Supabase local, RLS `ai_daily_pick`.

## PR
Thêm một dòng L-D mới cho mỗi PR.
- A: `feat(coach): review numbers (sets, rest, previous), 3-line review and on-phone fallback (BR-05 A)`
- B: `feat(ai-request): workout_review v3, three grounded sentences, validator and one retry (BR-05 B)`
- C: `feat(ai-request): daily_pick at 0 credits, week_plan at 1; app drops stubs 1 and 5 (BR-05 C)`
