# 03 · Quyết định owner cần chốt (tối đa 5)

Tạo ngày 2026-12-17. **Cập nhật cùng ngày: DN-1..DN-5 đã chốt.** Owner uỷ quyền toàn bộ quyết định sản phẩm cho PM. Bản ghi chính thức: **L-D58** trong `docs/implementation/03_DECISION_LOG.md`.

## Kết quả

| ID | Chốt | Nội dung | PR thực hiện |
|---|---|---|---|
| DN-1 | **A** | 2.0 bật accounts, sync, credits, XP, AI Coach v2. Tắt social, inbox, billing, push | #136 (BR-03) |
| DN-2 | **Biến thể, sửa ngày 2026-12-18 (LIB-09, L-D59)** | 2.0: camera **chỉ đếm push-up**. Curl giữ code sau cờ `ENABLE_CURL_CAMERA` (off); Dev cải thiện curl (mục tiêu ≥ 95 %, 0 rep thừa), đạt trước RC thì bật. Bài khác ghi tay, kể cả trong plan. Một bài chỉ được thêm vào nhóm đếm bằng camera khi replay **≥ 95 % rep đúng và 0 rep thừa**: squat 94,1 % → chưa. Onboarding không hứa "sắp có" | #134 (BR-01), #135 (BR-02) |
| DN-3 | **B** | Tuần tới = 1 credit | #137 |
| DN-4 | **A** | Chỉ GroqCloud | — (giữ nguyên) |
| DN-5 | **A** | Không bán trước 2.2; 10 request/tuần miễn phí | — (giữ nguyên) |
| DN-2 bổ sung | **chốt 2026-12-18** | Lý do sửa: curl đo được 61/65 = 93,8 %, 2 rep thừa (CI run 45482940261), chưa đạt gate do chính DN-2 đặt. Ground truth push-up cũng phải do người đếm (QA-GT) | LIB-09, QA-GT |
| Thêm | — | Đổi "sit-up" thành **Crunch** (VI "Gập bụng"). Body check-in ẩn sau cờ `ENABLE_BODY_PHOTO` (off) | việc mới LIB-08, BC-00 trong `01_BACKLOG.md` |

Phần dưới giữ nguyên các lựa chọn lúc đề xuất, để tra lại.

---

## DN-1 · Bản 2.0 production bật những gì?

Hiện tại `dart_defines.staging.example.json` bật accounts, sync, credits, XP, social, inbox, AI Coach v2. Chưa có file production.

| | Lựa chọn | Hệ quả |
|---|---|---|
| **A** | Bật accounts + sync + XP + credits + AI Coach v2. **Tắt social và inbox** | Tránh 1.2 UGC (chưa có lọc tên, chưa có quy trình report, Q7 còn mở). Age rating đơn giản hơn. Social chuyển sang 2.1 |
| B | Bật như staging (thêm social + inbox) | Phải xong SOC-01 + SOC-02 trước khi nộp; Age rating có user interaction; review lâu hơn |
| C | Tắt hết tính năng tài khoản (2.0 = plan, nhắc lịch, ghi tay, timer, AI v1) | Nộp nhanh nhất, ít rủi ro nhất; nhưng toàn bộ AI Coach v2 và sync nằm chờ |

**Đề xuất: A.** Giữ được điểm khác biệt (AI Coach + sync) mà không phải nhận rủi ro UGC khi chưa có quy trình kiểm duyệt.

## DN-2 · Bài nào được đếm bằng camera trong 2.0?

Trên `main`, tab Exercises chỉ cho chọn push-up. Nhưng plan mặc định có pull-up, curl, overhead extension, và mở camera cho cả ba (phát hiện F-1 trong `00_STATUS_AUDIT.md`). Pull-up có gate A8 còn BLOCKED. Thư viện 8 bài (doc 11) Dev đang làm, chưa push.

| | Lựa chọn | Hệ quả |
|---|---|---|
| **A** | 2.0: camera chỉ cho push-up. Các bài khác vẫn có trong plan nhưng **chỉ ghi tay/timer**. Thư viện 8 bài + engine mới sang 2.1, mỗi bài qua gate riêng | Không có rep sai khi review. Cần BR-01 (S–M). Ghi chú reviewer phải sửa (#125) |
| B | 2.0: push-up + curl bằng camera (curl đã chỉnh L-D39/L-D41 trên video thật của owner). Pull-up, overhead chỉ ghi tay | Thêm giá trị, nhưng curl chưa có ground truth do người đếm (`human_reviewed: false`, L-D37). Cần owner xác nhận trên máy thật |
| C | Chờ thư viện 8 bài rồi mới nộp 2.0 | 2.0 lùi theo tiến độ engine 6 bài; rủi ro cao nhất |

**Đề xuất: A.** Nếu owner đã test curl trên build 20 và đếm đúng, thì chọn **B**.

## DN-3 · Credits của "tuần tới" khi server chỉ trừ 1

App hiện "2 credits" cho next-week nhưng server trừ 1 (F-3). Chưa có billing nên credits chỉ là hạn mức miễn phí.

| | Lựa chọn | Hệ quả |
|---|---|---|
| A | Sửa server theo D-29: giá theo kind (AIC-01, migration + deploy) | Đúng thiết kế; M; owner phải deploy; thêm việc P0 |
| **B** | Đổi D-29 cho 2.0: next-week = **1** credit (sửa app, một dòng trong `CoachCost` + test). Giá theo kind làm cùng billing ở 2.2 | S; không đụng server; app và server khớp ngay |
| C | Tắt thẻ next-week trong 2.0 | Mất một màn AI Coach |

**Đề xuất: B.** Khi chưa bán credits, phân biệt giá chưa đem lại gì, và cách này giảm việc P0.

## DN-4 · Nhà cung cấp AI cho production 2.0

| | Lựa chọn | Hệ quả |
|---|---|---|
| **A** | Chỉ GroqCloud (như staging) | Policy hiện hành đã đúng; không cần consent mới |
| B | Anthropic là chính, Groq dự phòng | Phải đăng bản policy Anthropic (08 §5b), dùng key consent mới; owner quyết chính sách với người dùng 13–17 (Anthropic coi dưới 18 là trẻ vị thành niên) |
| C | Groq là chính, Anthropic dự phòng | Vẫn phải làm mọi việc của B; được lợi ít hơn |

**Đề xuất: A** cho 2.0. Xem lại ở 2.2, cùng body check-in (D-38 đã chọn Anthropic cho phần ảnh).

## DN-5 · Kiếm tiền: khi nào bán Pro, và hạn mức miễn phí của production

D-08 (10 Free / 60 Pro mỗi tuần) mới là giá trị tạm cho staging. D-13 (giá, product ID) chưa có.

| | Lựa chọn | Hệ quả |
|---|---|---|
| **A** | 2.0 và 2.1 không bán. Production giữ **10 request/tuần**. Billing ở 2.2 | Không có rủi ro 3.1.x khi nộp 2.0. Owner cần đặt trần chi phí (`AI_MONTHLY_LIMIT_TOTAL`) |
| B | Billing ở 2.1 | Owner phải chốt D-13 ngay; 2.1 nặng hơn (IAP + thư viện + social) |
| C | Bỏ credits khỏi UI ở 2.0 (chỉ giới hạn ngầm theo ngày) | Đơn giản cho người dùng; nhưng phải làm lại UI khi có Pro |

**Đề xuất: A.**

---

## Việc owner cần làm (không phải lựa chọn, nhưng đang chặn 2.0)

1. Ký duyệt lời văn câu trả lời khi người dùng báo đau (D-34, AC-03e), sau khi người có chuyên môn y khoa/pháp lý đọc. Đang ở trạng thái DRAFT.
2. Tạo backend production (BE-1 Q8) sau khi build 20 qua QA. Các bước nằm trong `05_SUPABASE_SETUP.md` và 08 §6.
3. Đăng 3 trang web v2 (`privacy-policy`, `support`, `delete-account`).
4. Review và merge #125. Quyết định về #103 (L-D40, sửa code đếm).
