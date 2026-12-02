# Bài 1: Khắc phục lỗi Scrape Metrics (Vận dụng cơ bản)

Tài liệu này phân tích nguyên nhân Prometheus báo lỗi `State: DOWN` / `Error: connection refused`, giải thích bẫy endpoint mặc định của Spring Boot Actuator và trình bày file cấu hình đã sửa tại [`prometheus.yml`](prometheus.yml).

---

## 1. Phân tích nguyên nhân: `localhost` trong Docker trỏ đi đâu?

**Cấu hình gốc (gây lỗi):**
```yaml
scrape_configs:
  - job_name: 'backend'
    static_configs:
      - targets: ['localhost:8080']
```

**Trả lời câu hỏi:**
- Khi Prometheus chạy trong **Docker Container** (chế độ mạng `bridge` mặc định) còn Backend chạy trực tiếp trên **Host (máy chủ thật)**, mỗi container có một **network namespace** và giao diện loopback (`127.0.0.1` / `localhost`) riêng biệt.
- Do đó, `localhost:8080` trong `prometheus.yml` sẽ trỏ tới **chính bên trong container Prometheus** (cổng `8080` của container Prometheus), **không phải** máy chủ Host nơi Backend đang chạy.
- Vì container Prometheus chỉ lắng nghe ở cổng `9090` và không có tiến trình nào chạy ở cổng `8080` bên trong container đó, yêu cầu scrape bị từ chối ngay lập tức và giao diện `http://localhost:9090/targets` báo:
  - `State: DOWN`
  - `Error: connection refused`

---

## 2. Bẫy endpoint mặc định & Spring Boot Actuator

- **Endpoint mặc định của Prometheus:** Nếu không khai báo `metrics_path`, Prometheus sẽ tự động gọi vào đường dẫn `/metrics` trên target (tức `http://<target>/metrics`).
- **Endpoint của Spring Boot:** Với ứng dụng Spring Boot (dùng `spring-boot-starter-actuator` và `micrometer-registry-prometheus`), endpoint xuất metrics chuẩn Prometheus là **`/actuator/prometheus`**, không phải `/metrics`.
- **Có cần thêm `metrics_path` không?**
  - **Có, bắt buộc.** Nếu không thêm `metrics_path: '/actuator/prometheus'`, Prometheus sẽ gọi nhầm vào `/metrics` và gặp lỗi `404 Not Found` (hoặc không thu thập được metrics của Spring Boot).
  - Ngoài ra, phía Spring Boot cũng cần mở endpoint này trong `application.properties` / `application.yml`:
    ```yaml
    management:
      endpoints:
        web:
          exposure:
            include: health,prometheus
    ```

---

## 3. Cấu hình `prometheus.yml` sau khi sửa

File hoàn chỉnh được lưu tại [`prometheus.yml`](prometheus.yml):

```yaml
global:
  scrape_interval: 15s

scrape_configs:
  - job_name: 'backend'
    metrics_path: '/actuator/prometheus'
    static_configs:
      - targets: ['host.docker.internal:8080']
```

### Lưu ý theo môi trường triển khai
- **Docker Desktop (Windows / macOS):** `host.docker.internal` hoạt động sẵn.
- **Docker trên Linux:** Thêm ánh xạ `host-gateway` khi khởi chạy container Prometheus, hoặc thay `host.docker.internal` bằng IP cầu nối Docker (`172.17.0.1`) / IP VPS thật:
  ```bash
  docker run -d --name prometheus \
    -p 9090:9090 \
    --add-host=host.docker.internal:host-gateway \
    -v $(pwd)/prometheus.yml:/etc/prometheus/prometheus.yml \
    prom/prometheus
  ```
- **Lưu ý tường lửa trên Host/VPS:** Đảm bảo cổng `8080` cho phép kết nối từ mạng Docker (ví dụ `172.17.0.0/16`) nếu bật `ufw` hoặc `iptables`.

---

## 4. Kiểm tra cấu hình và xác minh kết quả

1. **Kiểm tra cú pháp `prometheus.yml` bằng `promtool` (trong container hoặc local):**
   ```bash
   docker exec prometheus promtool check config /etc/prometheus/prometheus.yml
   ```
2. **Tải lại cấu hình hoặc khởi động lại Prometheus:**
   ```bash
   docker restart prometheus
   ```
3. **Kiểm tra trên trình duyệt:**
   - Truy cập `http://localhost:9090/targets`
   - Target `backend` (`http://host.docker.internal:8080/actuator/prometheus`) chuyển sang trạng thái **`UP`**.
