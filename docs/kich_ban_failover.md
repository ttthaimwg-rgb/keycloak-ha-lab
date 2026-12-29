# Kịch bản kiểm thử tắt một node (FR-03, FR-08)
1. Grafana hiển thị 2 node. `./lay_token.sh sv001` → in ['/sinh_vien'].
2. `docker stop keycloak-1`; ghi thời điểm T0.
3. Lặp `./lay_token.sh cb001` mỗi 5 giây; ghi thời điểm lần đầu thành công sau T0.
4. Ghi thời điểm Grafana giảm còn 1 (phải ≤ T0 + 60 s).
5. `docker start keycloak-1`; kiểm tra Grafana trở lại 2.
Ghi bảng: T0, thời điểm đăng nhập lại thành công, thời điểm Grafana đổi, kết luận.
