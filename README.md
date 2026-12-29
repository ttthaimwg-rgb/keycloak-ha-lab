# Triển khai Cụm Keycloak High Availability (HA) cho Hệ thống Xác thực Tập trung (SSO)

## 1. Kiến trúc và Thành phần Hệ thống
* **Reverse Proxy / Load Balancer (`IF-01`):** Nginx (`nginx:alpine`) chấm dứt kết nối HTTPS tại `[https://sso.lab.local](https://sso.lab.local)` (cổng 80 tự động chuyển hướng 301 sang 443) và cân bằng tải sang 2 node Keycloak.
* **Cụm Xác thực (`FR-01`):** 2 node `keycloak-1` và `keycloak-2` (Keycloak `26.0.8`, chạy chế độ production `start`), đồng bộ phiên qua Infinispan/JGroups kênh `ISPN` và mở cổng quản trị `9000` (`/health/ready`, `/metrics`).
* **Cơ sở dữ liệu dùng chung:** PostgreSQL 16 (`kc-postgres`).
* **Giám sát (`IF-03`, `FR-08`):** Prometheus (chu kỳ thu thập `15s` đảm bảo phát hiện lỗi ≤ 60 giây theo `NFR-04`) và Grafana hiển thị chỉ số `sum(up{job="keycloak"})`.
* **Sao lưu & Phục hồi (`IF-04`, `FR-06`, `FR-07`):** Kịch bản `scripts/backup.sh` dùng `pg_dump -Fc` và quy trình phục hồi chi tiết trong `docs/restore.md` (đã kiểm chứng khôi phục đủ **87 bảng** trên cơ sở dữ liệu trống).

## 2. Hướng dẫn Dựng lại Hệ thống trên Máy sạch (`NFR-03`)
1. **Khai báo tên miền nội bộ:** Thêm dòng `127.0.0.1 sso.lab.local` vào tệp `hosts` của hệ điều hành.
2. **Tạo tệp biến môi trường:**
   ~~~bash
   cp .env.example .env
   # Chỉnh sửa đầy đủ mật khẩu/secret trong tệp .env (gồm POSTGRES_PASSWORD, KC_BOOTSTRAP_ADMIN_PASSWORD, CLIENT_MAU_SECRET, LAB_USER_PASSWORD) trước khi chạy
   ~~~
3. **Tạo chứng chỉ TLS tự ký cho môi trường Lab:**
   ~~~bash
   mkdir -p certs
   openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
     -keyout certs/sso.lab.local.key -out certs/sso.lab.local.crt \
     -subj "/CN=sso.lab.local" -addext "subjectAltName=DNS:sso.lab.local"
   ~~~
4. **Khởi chạy cụm dịch vụ:**
   * Lần đầu khởi tạo database: gắn volume `./realm:/opt/keycloak/data/import:ro` và dùng lệnh `start --import-realm` cho `keycloak-1` để nạp realm `truong-lab`.
   * **Lưu ý bảo mật sau khi import `realm/truong-lab-realm.json`:** Để an toàn cho kho mã nguồn công khai, tệp realm đã xóa `credentials` (mật khẩu người dùng), `KeyProvider` (khóa ký realm sẽ được Keycloak tự sinh mới khi import) và thay `secret` của `client-mau`, `vle-bff` bằng giá trị giữ chỗ (`thay-client-secret-lab`). Sau khi cụm khởi động xong, hãy đăng nhập Admin Console (`https://sso.lab.local/admin`), chọn realm `truong-lab` để đặt lại:
     * **Users → chọn từng tài khoản (`sv001`, `sv002`, `cb001`, `cb002`, `hv001`, `hv002`) → tab Credentials → Set password:** nhập mật khẩu khớp với `LAB_USER_PASSWORD` trong `.env` (tắt `Temporary`).
     * **Clients → `client-mau` (và `vle-bff`) → tab Credentials:** đặt lại **Client secret** khớp với `CLIENT_MAU_SECRET` trong `.env` (hoặc secret riêng cho `vle-bff`).
   * Các lần vận hành bình thường:
     ~~~bash
     docker compose up -d
     ~~~
5. **Kiểm tra hoạt động:**
   ~~~bash
   bash scripts/lay_token.sh sv001
   bash scripts/lay_token.sh cb001
   bash scripts/lay_token.sh hv001
   bash scripts/test_cuoi_ky.sh
   ~~~

## 3. Thông tin Bàn giao Tích hợp OIDC (Cho nhóm ứng dụng)
* **Issuer URL:** `[https://sso.lab.local/realms/truong-lab](https://sso.lab.local/realms/truong-lab)`
* **Discovery Endpoint:** `[https://sso.lab.local/realms/truong-lab/.well-known/openid-configuration](https://sso.lab.local/realms/truong-lab/.well-known/openid-configuration)`
* **Danh sách nhóm (`groups` claim):** `["/sinh_vien"]`, `["/can_bo"]`, `["/hoc_vien"]`
* **Client mẫu kiểm thử:** `client-mau` (tài khoản mẫu: `sv001`, `cb001`, `hv001`)
* **Client bàn giao ứng dụng:** `vle-bff`
