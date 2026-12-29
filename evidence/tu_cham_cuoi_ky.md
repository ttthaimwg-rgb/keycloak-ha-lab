# Báo Cáo Tự Chấm & Tổng Kết Cuối Kỳ — Keycloak HA Lab

- **Đề tài:** Triển khai Cụm Keycloak High Availability (HA) cho Hệ thống Xác thực Tập trung (SSO) (`SRS-TTTN-K1`)
- **Nhóm thực hiện:** Nhóm 17
  - Tô Thành Thái (`DH52301788`)
  - Nguyễn Tấn Tài (`DH52301738`)
- **Thời điểm kiểm thử & tổng kết:** 30/12/2026 (`02:26:08` – `02:27:32`)
- **Bằng chứng kiểm thử tự động:** `evidence/ket_qua_test_cuoi_ky.txt` (`PASS=27 | FAIL=0`)

---

## 1. Bảng Trạng Thái Yêu Cầu Chức Năng (FR-01 .. FR-08) & Phi Chức Năng (NFR-01 .. NFR-04)

| Mã | Nội dung yêu cầu | Trạng thái | Kết quả thực tế & Bằng chứng xác minh |
|---|---|---|---|
| **FR-01** | Triển khai cụm Keycloak HA (≥ 2 node, Infinispan `ispn`, PostgreSQL dùng chung) | **Đạt** | `docker-compose.yml` vận hành đủ 6 container (`kc-postgres` healthy, `keycloak-1`, `keycloak-2`, `kc-nginx`, `kc-prometheus`, `kc-grafana`) trên network `keycloak-ha-lab_keycloak-net`. Bằng chứng: `evidence/FR-01/` (3 ảnh `docker compose ps`, log `ISPN000094`). |
| **FR-02** | Reverse Proxy HTTPS & cân bằng tải qua Nginx (`https://sso.lab.local`) | **Đạt** | `nginx/nginx.conf` chuyển hướng 80 → 443 TLS, cân bằng tải sang `keycloak-1:8080` & `keycloak-2:8080` với `proxy_next_upstream`. Discovery endpoint trả HTTP `200`. Bằng chứng: `evidence/FR-02/` (2 ảnh), `evidence/ket_qua_test_cuoi_ky.txt` (`FR-05.0`). |
| **FR-03** | Chịu lỗi (Failover) khi 1 node Keycloak dừng đột ngột | **Đạt** | Kiểm thử tự động dừng `keycloak-1` tại `2026-12-30 02:26:14`; cả 3 tài khoản `sv001`, `cb001`, `hv001` vẫn lấy token HTTP `200` đúng `groups` qua `keycloak-2`. Bật lại `keycloak-1` cụm phục hồi đủ 2 node. Bằng chứng: `evidence/ket_qua_test_cuoi_ky.txt` (`FR-03.0`–`FR-03.6`), `evidence/FR-03/`. |
| **FR-04** | Khởi tạo realm `truong-lab`, 3 nhóm, 6 tài khoản mẫu & client OIDC | **Đạt** | Đã export realm từ DB và làm sạch secret ra `realm/truong-lab-realm.json` (`90.220` bytes, `2.548` dòng), chứa 3 nhóm (`sinh_vien`, `can_bo`, `hoc_vien`), 6 người dùng (`sv001..002`, `cb001..002`, `hv001..002`) và các client (`client-mau`, `vle-bff`). Bằng chứng: `evidence/FR-04/` (2 ảnh), `realm/truong-lab-realm.json`. |
| **FR-05** | Xác thực OIDC qua API JWT kèm claim `groups` và từ chối sai thông tin | **Đạt** | Kiểm thử tự động xác nhận `sv001` → `["/sinh_vien"]`, `cb001` → `["/can_bo"]`, `hv001` → `["/hoc_vien"]` (HTTP `200`); sai mật khẩu và sai `client_secret` đều trả HTTP `401` và không cấp `access_token`. Cả `scripts/lay_token.sh` và `scripts/test_cuoi_ky.sh` đều nạp secret từ `.env`. Bằng chứng: `evidence/ket_qua_test_cuoi_ky.txt` (`FR-05.0`–`FR-05.5`), `evidence/FR-05/`. |
| **FR-06** | Sao lưu cơ sở dữ liệu PostgreSQL tự động (`pg_dump -Fc`) | **Đạt** | Chạy `bash scripts/backup.sh` trong phiên kiểm thử tạo thành công tệp `backups/keycloak_20261230_022700.dump` (`210.874` bytes > 0). Bằng chứng: `scripts/backup.sh`, `evidence/FR-06/FR-06.png`, `evidence/ket_qua_test_cuoi_ky.txt`. |
| **FR-07** | Phục hồi dữ liệu trên DB trống và kiểm chứng qua node Keycloak độc lập | **Đạt** | Tạo DB trống `keycloak_restore` (`0` bảng), nạp bằng `pg_restore --no-owner` khôi phục `87` bảng (`>= 80`) và đủ `6/6` tài khoản mẫu; bật tạm `keycloak-restore-test` cổng `18080` (`ssl_required='NONE'` chỉ trên `keycloak_restore`), `hv001` trả HTTP `200` + `["/hoc_vien"]`, sai mật khẩu trả HTTP `401`; đã dọn sạch container và DB tạm. Bằng chứng: `evidence/ket_qua_test_cuoi_ky.txt` (`FR-07.1`–`FR-07.13`), `evidence/FR-07/` (đã thống nhất `87` bảng trong `bien_ban_phuc_hoi.md`). |
| **FR-08** | Giám sát số node Keycloak qua Prometheus & Grafana | **Đạt (có lưu ý)** | Prometheus (`localhost:9090`) thu thập `/metrics` cổng `9000` mỗi `15s`; Grafana (`localhost:3000`) có panel `Số node Keycloak đang chạy` (`sum(up{job="keycloak"})`) với ảnh minh họa trạng thái `2` (xanh) và `1` (đỏ). Lưu ý: thư mục `grafana/` hiện chưa chứa file JSON dashboard/provisioning. Bằng chứng: `prometheus/`, `evidence/FR-08/`. |
| **NFR-01** | Tính sẵn sàng cao khi mất 1 node xác thực | **Đạt** | Đã chứng minh qua kiểm thử dừng `keycloak-1`: Nginx `proxy_next_upstream` chuyển sang `keycloak-2` không làm gián đoạn cấp token cho `sv001`, `cb001`, `hv001`. |
| **NFR-02** | Bảo mật thông tin nhạy cảm, tách `.env`, không lộ secret ra log | **Đạt** | `.env`, `certs/*.key`, `backups/*.dump` đều bị loại khỏi Git (`git ls-files` xác nhận không theo dõi); `docker-compose.yml`, `scripts/lay_token.sh` và `scripts/test_cuoi_ky.sh` nạp biến từ `.env`, không in secret ra log. Đã làm sạch mật khẩu/secret mẫu tại `docs/restore.md`, `evidence/FR-06/restore.md`, `scripts/lay_token.sh` và loại bỏ `credentials`/`privateKey`/key provider/client secret thật khỏi `realm/truong-lab-realm.json` để an toàn khi công khai repo. |
| **NFR-03** | Tái lập hệ thống trên máy sạch từ mã nguồn & tài liệu | **Đạt (có lưu ý)** | Đầy đủ `docker-compose.yml`, `.env.example` (8 biến giữ chỗ), `README.md` (kèm hướng dẫn đặt lại mật khẩu/secret sau khi import realm), `realm/truong-lab-realm.json` sạch, `docs/restore.md`. Lưu ý: chưa có JSON dashboard trong `grafana/` để tự động nạp panel Grafana. |
| **NFR-04** | Phát hiện sự cố node trên hệ thống giám sát trong ≤ 60 giây | **Đạt** | `prometheus/prometheus.yml` đặt `scrape_interval: 15s`; đo thực tế trong `scripts/test_cuoi_ky.sh`: `sum(up{job="keycloak"})` giảm từ `2` xuống `1` sau `24s` (≤ `60s`). |

---

## 2. Bảng Tự Chấm Thang 10.0 Theo 6 Tiêu Chí Báo Cáo

| STT | Tiêu chí đánh giá | Trọng số | Điểm thành phần (/10) | Điểm quy đổi | Căn cứ chấm thực tế |
|---:|---|---:|---:|---:|---|
| 1 | **Mức độ hoàn thành yêu cầu** | 25% | 9.2 | 2.30 | Hoàn thành 8/8 FR và 4/4 NFR; `27/27` ca kiểm thử tự động trong `scripts/test_cuoi_ky.sh` đều PASS. Trừ nhẹ do `grafana/` chưa lưu JSON provisioning. |
| 2 | **Thiết kế kiến trúc & cấu hình** | 20% | 9.0 | 1.80 | Kiến trúc phân lớp chuẩn (Nginx TLS -> 2 node Keycloak 26.0.8 Infinispan -> PostgreSQL 16 + Prometheus + Grafana), healthcheck DB và `proxy_next_upstream` cấu hình hợp lý. Trừ nhẹ do thiếu cấu hình dashboard Grafana dạng mã (IaC). |
| 3 | **Kiểm thử & bằng chứng nghiệm thu** | 20% | 9.0 | 1.80 | Có kịch bản kiểm thử tự động `scripts/test_cuoi_ky.sh` bao phủ cả happy-path, negative-path (`401`), failover (`24s <= 60s`), backup/restore độc lập (`87` bảng); đủ 8 thư mục `evidence/FR-01..FR-08`. Trừ nhẹ do vài ảnh cũ hiển thị mật khẩu mẫu trên dòng lệnh và ảnh `FR-03` hơi hẹp. |
| 4 | **Quản lý rủi ro & an toàn bảo mật** | 15% | 9.2 | 1.38 | `.gitignore` chặn tốt `.env`, `certs/*.key`, `backups/*.dump`; `test_cuoi_ky.sh` có `trap cleanup EXIT`; đã làm sạch toàn bộ secret/privateKey/credentials trong `realm/truong-lab-realm.json`, `scripts/lay_token.sh`, `docs/restore.md` và `evidence/FR-06/restore.md`. |
| 5 | **Báo cáo, tài liệu & trình bày** | 10% | 8.8 | 0.88 | `README.md`, `docs/restore.md`, `docs/kich_ban_failover.md`, `evidence/FR-07/bien_ban_phuc_hoi.md`, `evidence/ket_qua_test_cuoi_ky.txt` rõ ràng, nhất quán số liệu `87` bảng. Trừ nhẹ do còn khâu cập nhật số liệu/ảnh cuối kỳ vào báo cáo `.docx`. |
| 6 | **Đóng góp nhóm & quản lý mã nguồn** | 10% | 9.0 | 0.90 | Phân chia nhiệm vụ rõ giữa 2 thành viên (Tô Thành Thái, Nguyễn Tấn Tài); đóng gói bản nộp cuối kỳ sạch lịch sử secret tại tag `cuoi-ky`. |
| | **TỔNG ĐIỂM TỰ CHẤM** | **100%** | — | **9.06 / 10.0** | **Đạt yêu cầu nghiệm thu cuối kỳ & sẵn sàng công khai repo** |

---

## 3. Danh Sách Đầu Việc Thủ Công Còn Lại (Trước Khi Nộp Chính Thức)

1. **Bổ sung bằng chứng & cấu hình Grafana (khuyến nghị):**
   - Xuất JSON dashboard `Keycloak HA Monitor` từ Grafana lưu vào thư mục `grafana/` để phục vụ dựng lại trên máy sạch (`NFR-03`).
   - (Tùy chọn) Chụp bổ sung ảnh mới thay các ảnh cũ có lộ lệnh mật khẩu mẫu trong terminal (`FR-03`, `FR-05`, `FR-07/token.png`).
2. **Hoàn thiện hồ sơ nộp cuối kỳ:**
   - Cập nhật bảng kết quả kiểm thử (`27/27 PASS`, Prometheus giảm còn `1` sau `24s`, restore `87` bảng) vào tệp báo cáo `.docx`.
   - Quay video demo vận hành cụm HA (đăng nhập SSO, tắt `keycloak-1`, quan sát Grafana `2 → 1 → 2`, backup & restore).
