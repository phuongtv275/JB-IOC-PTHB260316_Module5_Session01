# Bài 3: Khám sức khỏe máy chủ với Node Exporter (Vận dụng chuyên sâu)

Tài liệu này trình bày cấu hình [`docker-compose.yml`](docker-compose.yml) để triển khai **Node Exporter** theo dõi phần cứng/hệ điều hành Linux thật của VPS, cấu hình scrape trong [`prometheus.yml`](prometheus.yml), và phân tích rủi ro bảo mật khi public cổng mặc định của Node Exporter.

---

## 1. Các Volume Linux đặc biệt cần mount vào container Node Exporter

Mặc định, mỗi Docker container chạy trong môi trường cô lập (namespace riêng). Nếu không mount các thư mục hệ thống từ Host vào, Node Exporter chỉ đọc được thông số ảo/giới hạn của riêng container đó.

Để đọc được **thông số thực tế của VPS (Host)**, cần mount các volume sau ở chế độ **chỉ đọc (`:ro`)** kết hợp cờ chỉ đường dẫn trong `command`:

| Volume Host -> Container | Vai trò | Cờ tương ứng của Node Exporter |
|---|---|---|
| `/proc:/host/proc:ro` | Hệ thống tệp ảo của kernel chứa thông tin **CPU, RAM, load average, tiến trình, network stats** của Host | `--path.procfs=/host/proc` |
| `/sys:/host/sys:ro` | Hệ thống tệp sysfs chứa thông tin **phần cứng, thiết bị khối (disk), nhiệt độ, card mạng** của Host | `--path.sysfs=/host/sys` |
| `/:/rootfs:ro` | Gốc hệ thống tệp của Host giúp thu thập chính xác **dung lượng ổ cứng, inode, các phân vùng mount thật** | `--path.rootfs=/rootfs` |

> **Lưu ý thêm:**
> - `--collector.filesystem.mount-points-exclude=^/(sys|proc|dev|host|etc)($$|/)`: Loại trừ các mount point ảo bên trong container để tránh trùng lặp hoặc báo sai dung lượng ổ đĩa.
> - `pid: host`: Cho phép Node Exporter nhìn thấy PID namespace của Host (hữu ích cho các thống kê tiến trình).

---

## 2. Cấu hình `docker-compose.yml` và `prometheus.yml`

### File [`docker-compose.yml`](docker-compose.yml)
- Khai báo dịch vụ `node-exporter` sử dụng image `prom/node-exporter:latest` với đầy đủ 3 volume `/proc`, `/sys`, `/` ở chế độ `:ro`.
- Đặt `node-exporter` và `prometheus` trong cùng Docker network `monitoring` để Prometheus gọi trực tiếp bằng tên dịch vụ `node-exporter:9100`.

### Đoạn block `job_name: 'node'` trong [`prometheus.yml`](prometheus.yml)

```yaml
  - job_name: 'node'
    static_configs:
      - targets: ['node-exporter:9100']
```

- Vì Node Exporter xuất metrics tại endpoint mặc định `/metrics`, không cần khai báo `metrics_path` cho job `node`.
- Nếu Node Exporter chạy trực tiếp trên Host bằng `network_mode: host` (không chung bridge network với container Prometheus), target sẽ đổi thành `['host.docker.internal:9100']` hoặc IP của Host/VPS.

---

## 3. Trả lời "Bẫy": Port mặc định & Rủi ro khi Public ra Internet

### Node Exporter chạy ở Port nào?
- Mặc định, Node Exporter lắng nghe tại **Port `9100`** (endpoint `/metrics`).

### Public Port `9100` ra Internet mà không cài mật khẩu có rủi ro không?
**CÓ — Rủi ro bảo mật nghiêm trọng**, vì mặc định Node Exporter **không có xác thực (authentication)** và **không mã hóa (HTTP thuần)**:

1. **Lộ thông tin nhạy cảm phục vụ trinh sát (Information Disclosure):**
   - Ai cũng có thể truy cập `http://<IP-VPS>:9100/metrics` để đọc thông tin chi tiết về hạ tầng: phiên bản Linux kernel (`node_uname_info`), cấu hình CPU/RAM, danh sách mount point và dung lượng ổ cứng, card mạng, và thậm chí trạng thái dịch vụ hệ thống (`systemd`). Kẻ tấn công dùng dữ liệu này để dò lỗ hổng theo đúng phiên bản kernel/OS.
2. **Nguy cơ tấn công từ chối dịch vụ (DoS / Cạn kiệt tài nguyên):**
   - Mỗi request vào `/metrics` buộc Node Exporter quét nhiều tệp trong `/proc` và `/sys`. Kẻ xấu có thể spam request liên tục vào cổng `9100` làm tăng tải CPU/I/O và làm chậm VPS.

### Biện pháp bảo vệ đúng chuẩn:
- **Không** mở port `9100` ra `0.0.0.0` hay ngoài Internet; giao tiếp nội bộ qua Docker network (`node-exporter:9100`) hoặc bind `127.0.0.1:9100:9100` như trong [`docker-compose.yml`](docker-compose.yml).
- Thiết lập Firewall (`ufw` / Security Group) **chặn cổng `9100`** từ bên ngoài, chỉ cho phép IP của Prometheus server kết nối nếu Prometheus nằm ở máy khác.
- Nếu bắt buộc truyền qua mạng công cộng, cấu hình **TLS + Basic Auth** cho Node Exporter (`--web.config.file`) hoặc đặt sau Reverse Proxy (Nginx) có xác thực.

---

## 4. Lệnh triển khai và kiểm tra

```bash
# 1. Kiểm tra cú pháp docker-compose.yml
docker compose config

# 2. Khởi chạy stack Prometheus + Node Exporter
docker compose up -d

# 3. Kiểm tra metrics phần cứng từ Node Exporter (nội bộ trên máy chủ)
curl -s http://127.0.0.1:9100/metrics | head -n 20

# 4. Kiểm tra cú pháp prometheus.yml
docker exec prometheus promtool check config /etc/prometheus/prometheus.yml
```
Sau đó truy cập `http://localhost:9090/targets` để xác nhận target **`node`** đang ở trạng thái **`UP`**.
