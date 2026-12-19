# BR-05 · Test plan QA — Coach review như PT thật

Chuẩn: `docs/product/06_COACH_REVIEW_STANDARD.md`. Brief Dev: `BR-05_DEV.md`.

## 1. Trên host (mỗi PR)
| # | Kiểm | Cách | Đạt |
|---|---|---|---|
| H1 | Test Deno + Dart của PR | CI / `deno test --no-remote`, `flutter test` | Xanh |
| H2 | Luật dùng chung | So `supabase/contracts/coach_review_rules.json` với bản trong app | Giống byte |
| H3 | 10 ví dụ | Chạy validator trên T1–T5, X1–X5 (EN, VI) | T qua, X bị từ chối, đúng luật |
| H4 | Bản dự phòng | 20 mẫu × EN/VI | 40/40 qua validator; QA đọc 10 bản ngẫu nhiên theo rubric §3 |
| H5 | Log | Đọc test log của function | Không có nội dung, số liệu, user id |

## 2. Trên staging (máy thật, tài khoản thử có credits)
| # | Ca | Bước | Kỳ vọng |
|---|---|---|---|
| D1 | Review thường | Tập 2 buổi push-up cùng ngày (buổi 2 nhiều rep hơn) → Results → Coach review | 3 câu; số ở câu 1 **khớp màn Results** của 2 buổi (rep, nhịp, nghỉ nếu có); trừ 1 credit |
| D2 | Buổi đầu | Tài khoản mới, buổi đầu | Câu 1 nói "buổi đầu tiên", không có so sánh bịa |
| D3 | VI | Đổi ngôn ngữ VI, lặp D1 | Câu tiếng Việt tự nhiên, đúng thuật ngữ app |
| D4 | Offline | Bật chế độ máy bay → mở Coach review | Bản dự phòng có nhãn "Tóm tắt từ số liệu…", **không** trừ credit (xem số dư khi online lại) |
| D5 | Lỗi server | Nhờ Dev bật lỗi giả trên staging (nếu có công tắc), hoặc dùng test host | Bản dự phòng, không trừ credit |
| D6 | Apply to plan | Bấm Apply ở D1 | Accept / Edit / Dismiss, Undo; chỉ buổi đã lên lịch đổi (D-35) |
| D7 | Báo đau | Chat "đau vai" | Câu an toàn D-34, 0 credit (không theo chuẩn 3 câu) |
| D8 | Chữ lớn, screen reader | Cỡ chữ lớn nhất; VoiceOver/TalkBack | 3 câu đọc đúng thứ tự, không tràn |
| D9 (PR C) | Daily pick | Mở Home lần đầu trong ngày (≥ 3 buổi đã lưu) → kill → mở lại | Lý do có số; số dư **không đổi**; lần 2 cùng pick |
| D10 (PR C) | Week plan | My plan → Suggest next week → Accept 1 ngày → Undo | Trừ **1**; dời buổi đúng ngày; Undo khôi phục |

## 3. Rubric đọc tay (H4, D1–D3, báo cáo eval AC5)
Mỗi review chấm Đạt/Không theo 5 câu hỏi. Review đạt khi đạt cả 5.
1. Câu 1 có số đúng của buổi này và buổi trước (đối chiếu Results/History)?
2. Câu 2 nêu **một** điều cụ thể, có căn cứ trong số liệu?
3. Câu 3 là **một** việc làm được ở buổi sau, có số hoặc hành động rõ?
4. Không sáo rỗng, không bình luận ngoại hình hay ăn uống, không chẩn đoán?
5. Đúng ngôn ngữ, đọc tự nhiên?

**Ngưỡng:** ≥ 90 % review đạt cả 5 (ví dụ ≥ 9/10 bản ngẫu nhiên trong báo cáo eval, cộng mọi review D1–D3).

## 4. Báo cáo
Ghi vào `docs/qa/` (bảng ca ✅/❌, máy, build). Đính kèm 10 review đã chấm rubric.
Chỉ chụp ảnh màn hình review của **tài khoản thử**, không chụp dữ liệu người khác.
