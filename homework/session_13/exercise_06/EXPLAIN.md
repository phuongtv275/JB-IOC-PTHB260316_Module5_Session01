# Bài 6: The Ultimate Monitoring Stack — Cảnh báo thông minh (Sáng tạo)

Tài liệu này trình bày kiến trúc trọn bộ 4 container (`ecommerce-api`, `node-exporter`, `prometheus`, `alertmanager`), luật cảnh báo PromQL trong [`alert_rules.yml`](alert_rules.yml), cấu hình kết nối Alertmanager trong [`prometheus.yml`](prometheus.yml) / [`alertmanager.yml`](alertmanager.yml), và giải thích cơ chế chống báo động ảo (False Alarm).

---

## 1. Kiến trúc 4 Container trong `docker-compose.yml`

File [`docker-compose.yml`](docker-compose.yml) kết nối cả 4 dịch vụ trên cùng một Docker bridge network (`monitoring`):

1. **`ecommerce-api`**: Ứng dụng Spring Boot backend, chỉ mở nội bộ cổng `8080` (`expose`), không public ra Internet.
2. **`node-exporter`**: Thu thập chỉ số phần cứng/OS thật của VPS thông qua các volume `/proc`, `/sys`, `/` ở chế độ `:ro`, giao tiếp nội bộ cổng `9100`.
3. **`prometheus`**:
   - Scrape metrics từ `ecommerce-api:8080/actuator/prometheus` và `node-exporter:9100/metrics`.
   - Nạp luật cảnh báo từ [`alert_rules.yml`](alert_rules.yml) và gửi cảnh báo sang `alertmanager:9093`.
   - Mở cổng `9090` cho Dev theo dõi giao diện & trạng thái Alerts (`http://localhost:9090/alerts`).
4. **`alertmanager`**:
   - Nhận sự kiện `FIRING` / `RESOLVED` từ Prometheus qua cổng `9093`.
   - Gom nhóm (grouping), khử trùng lặp (deduplication), định tuyến và bắn thông báo khẩn cấp tới kênh Slack/Email của đội Dev theo [`alertmanager.yml`](alertmanager.yml).

---

## 2. Cấu hình kết nối Prometheus với Alertmanager & Alert Rules

Trong [`prometheus.yml`](prometheus.yml):

```yaml
global:
  scrape_interval: 15s
  evaluation_interval: 15s

alerting:
  alertmanagers:
    - static_configs:
        - targets:
            - 'alertmanager:9093'

rule_files:
  - '/etc/prometheus/alert_rules.yml'
```

- `evaluation_interval: 15s`: Cứ mỗi 15 giây, Prometheus sẽ đánh giá lại các biểu thức PromQL trong `alert_rules.yml`.
- `alerting.alertmanagers`: Chỉ định Prometheus đẩy các alert đạt trạng thái `FIRING` sang container `alertmanager:9093`.

---

## 3. Luật cảnh báo PromQL trong `alert_rules.yml`

File [`alert_rules.yml`](alert_rules.yml) định nghĩa 2 luật rõ ràng cho CPU và RAM (đều có `for: 1m`):

- **CPU máy chủ > 90% liên tục 1 phút:**
  ```yaml
  expr: (1 - avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[1m]))) * 100 > 90
  for: 1m
  ```
- **RAM máy chủ > 90% liên tục 1 phút:**
  ```yaml
  expr: (1 - (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)) * 100 > 90
  for: 1m
  ```
  *(Dùng `node_memory_MemAvailable_bytes` thay vì `MemFree_bytes` vì Linux tận dụng RAM rỗi làm page cache có thể thu hồi ngay khi ứng dụng cần.)*

---

## 4. Trả lời "Bẫy": CPU giật 99% trong 2 giây rồi tụt — có nên báo động lúc 3h sáng không?

**KHÔNG NÊN.** Một đỉnh nhọn thoáng qua (transient spike) kéo dài 2 giây (ví dụ lúc Garbage Collection hoặc vừa có một burst request ngắn) rồi hệ thống tự hồi phục ngay không phải sự cố sập hệ thống. Nếu cứ giật 1–2 giây là gửi Email/Slack gọi Dev dậy lúc 3 giờ sáng sẽ gây **Alert Fatigue (nhờn cảnh báo)** — khiến đội ngũ mệt mỏi và dễ bỏ qua các cảnh báo nghiêm trọng thật sự.

### Cơ chế chặn báo động ảo (False Alarm) trong Prometheus:
1. **Tham số `for: 1m` trong Alert Rule (cơ chế chính):**
   - Vòng đời của một Alert trong Prometheus gồm 3 trạng thái:
     `INACTIVE` -> `PENDING` -> `FIRING`
   - Khi điều kiện `> 90%` lần đầu đúng, Prometheus **chưa gửi cảnh báo sang Alertmanager**, mà chỉ chuyển alert sang trạng thái **`PENDING`**.
   - Nếu CPU giật lên 99% trong 2 giây rồi tụt xuống dưới 90%, ở lần đánh giá tiếp theo (sau `evaluation_interval: 15s`), điều kiện trở về sai -> alert quay lại `INACTIVE` và **bị hủy hoàn toàn**.
   - Chỉ khi điều kiện `> 90%` giữ đúng **liên tục suốt `1m`** (đủ thời gian `for: 1m`), Prometheus mới chuyển sang **`FIRING`** và đẩy sang Alertmanager để gửi thông báo.
2. **Các cơ chế hỗ trợ thêm:**
   - Hàm `rate(node_cpu_seconds_total{mode="idle"}[1m])` tính trung bình tốc độ trong cửa sổ `1m`, giúp làm mượt nhiễu tức thời.
   - Tham số `group_wait: 30s` trong [`alertmanager.yml`](alertmanager.yml) giúp gom các cảnh báo liên quan vừa kích hoạt cùng lúc thành 1 thông báo gọn gàng thay vì spam nhiều tin nhắn rời rạc.

---

## 5. Lệnh triển khai và kiểm tra

```bash
# 1. Kiểm tra cú pháp docker-compose.yml
docker compose config

# 2. Khởi chạy toàn bộ 4 container
docker compose up -d

# 3. Kiểm tra cú pháp file cấu hình Prometheus & Alert Rules
docker exec prometheus promtool check config /etc/prometheus/prometheus.yml
docker exec prometheus promtool check rules /etc/prometheus/alert_rules.yml

# 4. Kiểm tra cú pháp file Alertmanager
docker exec alertmanager amtool check-config /etc/alertmanager/alertmanager.yml
```

Sau khi chạy, kiểm tra:
- Prometheus Targets: `http://localhost:9090/targets`
- Prometheus Alerts (`INACTIVE` / `PENDING` / `FIRING`): `http://localhost:9090/alerts`
- Alertmanager UI: `http://localhost:9093`
