# Hướng dẫn Sao lưu và Phục hồi Cơ sở dữ liệu Keycloak (FR-06, FR-07)

## 1. Quy trình Sao lưu (Backup)
Chạy lệnh sau tại thư mục gốc của dự án:
~~~bash
bash scripts/backup.sh
~~~
Tệp sao lưu định dạng nén Custom (`pg_dump -Fc`) sẽ được tạo trong thư mục `backups/` theo định dạng tên `keycloak_YYYYMMDD_HHMMSS.dump`.

## 2. Quy trình Phục hồi trên Cơ sở dữ liệu trống (Restore)
1. **Tạo cơ sở dữ liệu PostgreSQL mới hoàn toàn trống:**
   ~~~bash
   docker exec kc-postgres psql -U keycloak -d postgres -c "CREATE DATABASE keycloak_restore;"
   ~~~
2. **Nạp dữ liệu từ tệp sao lưu vào cơ sở dữ liệu trống:**
   *(Thay `<ten_tep_backup.dump>` bằng tên tệp thực tế trong thư mục `backups/`)*
   ~~~bash
   docker exec -i kc-postgres pg_restore -U keycloak -d keycloak_restore --no-owner --role=keycloak < backups/<ten_tep_backup.dump>
   ~~~
   *(Kiểm chứng sau phục hồi: database `keycloak_restore` có đủ **87 bảng** và 6 tài khoản mẫu)*
3. **Cho phép kiểm thử qua HTTP nội bộ trên DB tạm `keycloak_restore` (không áp dụng lên DB chính) và khởi động node Keycloak kiểm thử:**
   ~~~bash
   docker exec kc-postgres psql -U keycloak -d keycloak_restore -c "UPDATE realm SET ssl_required='NONE' WHERE name='truong-lab';"
   docker run -d --name keycloak-restore-test \
     --network keycloak-ha-lab_keycloak-net \
     -p 18080:8080 \
     -e KC_DB=postgres \
     -e KC_DB_URL=jdbc:postgresql://kc-postgres:5432/keycloak_restore \
     -e KC_DB_USERNAME=keycloak \
     -e KC_DB_PASSWORD=<POSTGRES_PASSWORD trong .env> \
     -e KC_HTTP_ENABLED=true \
     -e KC_HOSTNAME_STRICT=false \
     -e KC_CACHE=local \
     quay.io/keycloak/keycloak:26.0 start
   ~~~
4. **Kiểm tra đăng nhập tài khoản mẫu (`hv001`)** qua API token hoặc cổng `http://localhost:18080` để xác nhận dữ liệu phục hồi nguyên vẹn, sau đó dọn dẹp container `keycloak-restore-test` và database tạm `keycloak_restore`.
