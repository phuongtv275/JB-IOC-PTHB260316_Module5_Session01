# Bài 4: Liên minh Docker Compose (Prometheus + App) (Vận dụng chuyên sâu)

Tài liệu này trình bày cách đóng gói cụm giám sát khép kín gồm `ecommerce-api` và `prometheus` trong [`docker-compose.yml`](docker-compose.yml), cấu hình scrape nội bộ trong [`prometheus.yml`](prometheus.yml) và cơ chế nạp lại cấu hình không cần restart.

---

## 1. Cụm Docker Compose khép kín & Docker Network mặc định

Khi chạy `docker compose up -d` mà không khai báo mục `networks:` tùy chỉnh, Docker Compose tự động tạo một **bridge network mặc định** cho toàn bộ cụm (tên `<tên-thư-mục>_default`) có sẵn **Docker Embedded DNS**.

- **Service `ecommerce-api`:**
  - Không cấu hình `ports:` (không ánh xạ cổng `8080` ra máy Host / Internet), chỉ dùng `expose: ["8080"]` nên an toàn tuyệt đối trước truy cập từ bên ngoài.
- **Service `prometheus`:**
  - Mở `ports: ["9090:9090"]` để Dev truy cập dashboard Prometheus tại `http://localhost:9090`.
  - Gọi tới backend trực tiếp bằng tên service `ecommerce-api:8080` trong [`prometheus.yml`](prometheus.yml):
    ```yaml
    scrape_configs:
      - job_name: 'ecommerce-api'
        metrics_path: '/actuator/prometheus'
        static_configs:
          - targets: ['ecommerce-api:8080']
    ```

---

## 2. Nạp file `prometheus.yml` từ Host vào Container (Bind Mount)

- **Trong [`docker-compose.yml`](docker-compose.yml):** Sử dụng thẻ `volumes` để bind mount file trên Host vào đường dẫn cấu hình mặc định trong container Prometheus:
  ```yaml
  volumes:
    - ./prometheus.yml:/etc/prometheus/prometheus.yml:ro
  ```
- **Lệnh chạy cụm Docker Compose:**
  ```bash
  docker compose up -d
  ```
- *(Tham khảo nếu chạy thuần bằng `docker run` không qua Compose)*:
  ```bash
  docker run -d --name prometheus \
    -p 9090:9090 \
    -v $(pwd)/prometheus.yml:/etc/prometheus/prometheus.yml:ro \
    prom/prometheus \
    --config.file=/etc/prometheus/prometheus.yml \
    --storage.tsdb.path=/prometheus \
    --web.enable-lifecycle
  ```

---

## 3. Trả lời "Bẫy": Sửa `prometheus.yml` trên Host có tự nhận không?

**Không.** Khi bạn chỉnh sửa file `prometheus.yml` trên máy Host, Prometheus đang chạy **không tự động phát hiện và nạp lại cấu hình mới** (Prometheus chỉ đọc file cấu hình khi khởi động hoặc khi được yêu cầu reload tường minh).

### Cách 1: Hot-reload qua HTTP API `/-/reload` (Khuyến nghị — không downtime)
- Điều kiện: Container Prometheus phải được bật cờ `--web.enable-lifecycle` (đã cấu hình sẵn trong [`docker-compose.yml`](docker-compose.yml)).
- Lệnh gọi sau khi sửa `prometheus.yml`:
  ```bash
  curl -X POST http://localhost:9090/-/reload
  ```
  Nếu cấu hình hợp lệ, API trả về HTTP `200 OK` và Prometheus áp dụng config mới ngay lập tức mà không cần tắt container.

### Cách 2: Gửi tín hiệu `SIGHUP` hoặc Restart container
- Gửi tín hiệu `SIGHUP` vào container Prometheus (cũng reload không cần restart):
  ```bash
  docker kill -s HUP prometheus
  ```
- Hoặc khởi động lại service nếu không bật `--web.enable-lifecycle`:
  ```bash
  docker compose restart prometheus
  ```

> **Lưu ý thực tế về Bind Mount 1 file đơn lẻ:** Một số trình soạn thảo (như `vim` hoặc editor lưu kiểu atomic bằng cách tạo file mới rồi ghi đè) có thể làm đổi *inode* của file trên Host, khiến container vẫn thấy nội dung file cũ cho đến khi restart (`docker compose restart prometheus`) hoặc chuyển sang bind mount cả thư mục cấu hình (`./prometheus:/etc/prometheus:ro`).
