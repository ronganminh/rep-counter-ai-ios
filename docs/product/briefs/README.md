# Briefs

Mỗi item P0 có hai file. `*_DEV.md` dành cho phiên Dev: phạm vi, AC, test, PR-ready. `*_QA.md` dành cho phiên QA: test plan.

| Brief | Backlog | Trạng thái | Chờ quyết định |
|---|---|---|---|
| BR-01 Camera chỉ mở bài đã qua gate | LIB-01 | sẵn sàng | DN-2 (mặc định A) |
| BR-02 Không hứa tính năng chưa có + link membership | ST-01, NT-01 | sẵn sàng | DN-2 (nhãn curl) |
| BR-03 Cấu hình production + gate | ST-02 | sẵn sàng | DN-1 (mặc định A) |

Quy tắc chung cho Dev:
- Mỗi brief là một PR nhỏ, base `main`.
- Không sửa `rep_counter.dart`, `rep_tracker.dart`, `placement.dart`, `pose_mapper.dart`, `_onFrame`, `_consumePose`, `_handle` (R-01).
- CI xanh: `flutter analyze --fatal-infos`, `flutter test`, replay, `check_app_store_readiness.py`.
- Thêm một dòng L-D mới vào `03_DECISION_LOG.md` nếu PR chốt một hành vi.
- Không merge, không deploy.
- Nếu owner chọn khác phương án mặc định, đọc mục "Nếu owner chọn khác" trong brief.
