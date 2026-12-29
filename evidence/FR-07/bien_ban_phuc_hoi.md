# Biên bản Kiểm thử Phục hồi Cơ sở dữ liệu (FR-07)

- **Thời gian thực hiện:** 10/12/2026
- **Người thực hiện:** Tô Thành Thái
- **Tệp sao lưu nguồn:** `backups/keycloak_20261210_212229.dump` (207 KB)
- **Cơ sở dữ liệu đích (trống ban đầu):** `keycloak_restore` trên PostgreSQL 16 (khôi phục đủ 87 bảng dữ liệu)
- **Phiên bản Keycloak kiểm thử:** 26.0.8 (chế độ `start`, cổng `18080`)
- **Kết quả kiểm thử:**
  1. Khôi phục toàn bộ bảng dữ liệu qua `pg_restore` thành công, không phát sinh lỗi.
  2. Khởi động container `keycloak-restore-test` trỏ vào `keycloak_restore` thành công.
  3. Xác thực tài khoản mẫu `hv001` qua cổng `18080` thành công, token trả về đúng claim `["/hoc_vien"]`.
- **Kết luận:** ĐẠT yêu cầu FR-07.
