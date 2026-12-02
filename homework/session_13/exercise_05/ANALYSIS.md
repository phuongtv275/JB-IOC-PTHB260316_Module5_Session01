# Bài 5: Phân tích kiến trúc — Cơ chế Pull (Prometheus) vs Push (DataDog, Telegraf, CloudWatch)

Tài liệu này là bản phản biện kiến trúc nhằm giải đáp bài toán thu thập metrics ở quy mô lớn (1000+ Microservices có Auto-scaling), phân tích lý do mô hình **Pull** giảm áp lực cho Backend, cơ chế **Service Discovery**, trường hợp ngoại lệ bắt buộc dùng **Pushgateway**, và bảng so sánh điểm mạnh/điểm yếu giữa hai mô hình.

---

## 1. Tóm tắt lập luận phản biện tại cuộc họp kiến trúc

> **Câu hỏi phản biện:** *"Tại sao dùng Prometheus đi gõ cửa (Pull) từng service? Nếu 1000 Microservices liên tục bật tắt (Auto-scaling) thì làm sao biết ai sinh ra mà gõ? Sao không để service tự đẩy (Push) về một server trung tâm?"*

**Câu trả lời cốt lõi:**
1. **Pull giải phóng Backend khỏi gánh nặng kết nối, buffer và nghẽn cổ chai** khi hệ thống thu thập gặp sự cố hoặc quá tải.
2. **Prometheus không đi tìm thủ công từng IP** — trong môi trường Microservices/Auto-scaling, Prometheus kết nối trực tiếp với **Service Discovery** (Kubernetes API, Consul, Eureka, Cloud SD...) để tự động biết ngay lập tức service nào vừa sinh ra hoặc vừa tắt.
3. **Pull kiểm soát trạng thái sống/chết (`up`) chính xác hơn Push**, dễ debug và tránh việc 1000 services tự tạo "cơn bão lưu lượng" (Thundering Herd) dội vào server giám sát.
4. Với trường hợp đặc thù (CronJob/script chạy vài giây rồi tắt), hệ sinh thái Prometheus vẫn hỗ trợ qua **Pushgateway** mà không phá vỡ kiến trúc chung.

---

## 2. Phân tích chuyên sâu 3 vấn đề trọng tâm

### 2.1. Vì sao mô hình Pull giúp Backend ít bị áp lực?

Trong mô hình **Push** (ứng dụng chủ động gửi HTTP/UDP/gRPC về Server Trung tâm):
- **Áp lực bộ nhớ & kết nối khi Server Trung tâm chết/chậm:** Nếu Server thu thập metrics bị nghẽn hoặc sập, Backend buộc phải **giữ dữ liệu trong RAM (in-memory queue/buffer)** và thực hiện **retry** (thử lại). Nếu lượng metric lớn hoặc buffer đầy, chính ứng dụng nghiệp vụ (E-commerce API) có thể bị tràn RAM (OOM), nghẽn thread pool hoặc tăng latency trả lời khách hàng.
- **Hiệu ứng "Thundering Herd" (Bão kết nối):** Khi 1000 microservices cùng restart hoặc đồng loạt đến giây thứ 60 để push, server trung tâm nhận 1000 luồng ghi đồng thời, dễ gây sập dây chuyền.
- **Chi phí cấu hình & phụ thuộc chéo:** Mỗi microservice phải biết địa chỉ server nhận, token/API key, cơ chế backoff/retry.

Ngược lại, trong mô hình **Pull** (Prometheus chủ động scrape):
- **Backend không phải "shipper", chỉ là "cửa hàng mở sẵn quầy":** Ứng dụng chỉ tăng biến đếm trong RAM (chi phí tính bằng nanosecond/microsecond, ví dụ Micrometer counter) và phơi bày endpoint HTTP `/actuator/prometheus`.
- **Prometheus tự điều tiết tốc độ (Natural Backpressure):** Prometheus quyết định khi nào scrape (`scrape_interval`) và timeout bao lâu (`scrape_timeout`). Nếu Prometheus bị quá tải hoặc sập, **Backend hoàn toàn không bị ảnh hưởng**, không cần queue, không cần retry, không tốn CPU/Network để đẩy dữ liệu vô ích.
- **Xác định chính xác target còn sống hay đã chết (`up` metric):**
  - Với Push, nếu không thấy metric gửi lên, rất khó phân biệt: *service vừa chết*, *mạng chập chờn*, hay *service chạy chậm chưa tới lượt gửi*.
  - Với Pull, Prometheus chủ động gọi `GET /actuator/prometheus`. Nếu gọi thất bại hoặc timeout, Prometheus ghi nhận ngay **`up == 0`** -> cảnh báo sự cố gần như tức thì.
- **Dễ kiểm thử và nhân bản:** Dev chỉ cần chạy `curl http://localhost:8080/actuator/prometheus` là thấy ngay toàn bộ metrics; đồng thời có thể chạy 2 Prometheus server song song (HA) cùng scrape 1 service mà không cần sửa code Backend.

---

### 2.2. Bài toán Auto-scaling (1000 Microservices bật tắt liên tục): Service Discovery

Trong môi trường 1000 microservices auto-scaling, tuyệt đối **không dùng `static_configs`** khai báo tay từng IP. Prometheus giải quyết bằng **Service Discovery (SD)** kết hợp **Relabeling**:

```text
[1000 Microservices] --(tự đăng ký / pod mới tạo)--> [Service Registry / K8s API]
                                                               ^
                                                               | (1) Đồng bộ danh sách target động
                                                               |
                                                        [Prometheus Server]
                                                               |
                                                               | (2) Tự động Pull /actuator/prometheus
                                                               v
                                                      [Các Pod / Instance mới]
```

Các cơ chế Service Discovery tích hợp sẵn trong Prometheus:
1. **Kubernetes (`kubernetes_sd_configs`):** Phổ biến nhất. Prometheus kết nối trực tiếp tới **Kubernetes API Server** để lắng nghe danh sách Pod/Service/Endpoints mới được tạo hoặc xóa do HPA (Horizontal Pod Autoscaler). Chỉ cần Pod gắn annotation như `prometheus.io/scrape: "true"`, Prometheus tự động thêm vào danh sách scrape và tự xóa khi Pod tắt.
2. **Consul (`consul_sd_configs`) / Eureka (`eureka_sd_configs`):** Với hệ thống Spring Cloud / VM không dùng K8s, microservice khi bật sẽ đăng ký IP:Port vào Consul hoặc Eureka; Prometheus định kỳ truy vấn Registry này để cập nhật danh sách target.
3. **Cloud SD (`ec2_sd_configs`, `gce_sd_configs`, `azure_sd_configs`):** Tự động phát hiện các máy ảo mới sinh ra từ Auto Scaling Group dựa theo tag trên AWS/GCP/Azure.
4. **File-based SD (`file_sd_configs`):** Khi dùng công cụ điều phối nội bộ, một script đồng bộ chỉ cần ghi danh sách target ra file JSON/YAML, Prometheus tự động đọc lại ngay khi file thay đổi mà không cần reload config.

> **Ghi chú mở rộng quy mô:** Khi số lượng target rất lớn (hàng nghìn service, hàng triệu time-series), Prometheus hỗ trợ phân mảnh theo cụm (**Functional Sharding**), **Federation**, hoặc đẩy dữ liệu lưu trữ dài hạn sang **Thanos / Cortex / Mimir / VictoriaMetrics** thông qua `remote_write`.

---

### 2.3. Khi nào bắt buộc phải dùng cơ chế Push (`Pushgateway`)?

Mô hình Pull có một điểm yếu tự nhiên đối với các tiến trình **vòng đời cực ngắn (Short-lived / Ephemeral Jobs)**:
- Ví dụ: Một **CronJob** sao lưu cơ sở dữ liệu, script dọn rác, hoặc batch job chạy lúc 02:00 sáng trong vòng **3 giây rồi thoát (exit)**.
- Nếu `scrape_interval` của Prometheus là `15s` hoặc `30s`, gần như chắc chắn script đã chạy xong và tắt trước khi Prometheus kịp tới "gõ cửa" -> **mất toàn bộ metrics** (thời gian chạy, số bản ghi xử lý, trạng thái thành công/thất bại).

**Giải pháp — Prometheus Pushgateway:**
```text
[CronJob / Batch Script (chạy 3s)] --(Push HTTP POST trước khi tắt)--> [Pushgateway] <--(Pull mỗi 15s)-- [Prometheus]
```
- Trước khi kết thúc, script chủ động **Push** metrics lên một dịch vụ trung gian sống liên tục là **Pushgateway** (`POST http://pushgateway:9091/metrics/job/db_backup`).
- Pushgateway lưu giữ các metrics đó trong bộ nhớ để Prometheus vẫn đi **Pull** từ Pushgateway theo chu kỳ bình thường.

**Nguyên tắc quan trọng khi dùng Pushgateway:**
- Chỉ dùng cho **batch job / cronjob ngắn hạn**.
- **Không** dùng Pushgateway cho các microservice chạy dài hạn (long-running services), vì Pushgateway giữ mãi giá trị cuối cùng cho đến khi bị ghi đè hoặc xóa thủ công — điều này làm Prometheus tưởng target vẫn sống dù thực tế tiến trình đã hỏng.
- Ngoài ra, với bài toán vượt tường lửa một chiều (Edge/IoT nằm sau NAT không thể mở cổng cho Prometheus gọi vào), có thể dùng **Prometheus Agent mode (`remote_write`)** hoặc **Push-based agent (Telegraf/OTel Collector)** đẩy từ vùng mạng kín ra ngoài.

---

## 3. Bảng so sánh tổng hợp: Pull-based vs Push-based

| Tiêu chí | Pull-based (Prometheus) | Push-based (DataDog Agent, Telegraf, CloudWatch, StatsD) |
|---|---|---|
| **Chiều kết nối** | Monitoring Server chủ động gọi HTTP tới từng target | Ứng dụng / Agent chủ động gửi dữ liệu về Server trung tâm |
| **Áp lực lên Backend khi Server monitor nghẽn/chết** | **Rất thấp.** Backend không giữ queue, không retry, không ảnh hưởng hiệu năng nghiệp vụ | **Cao hơn.** Phải buffer trong RAM, xử lý retry/drop metrics; dễ tốn tài nguyên nếu cấu hình kém |
| **Kiểm soát trạng thái sống (`Health/Up`)** | **Chính xác, tức thì** (`up == 0` ngay khi scrape lỗi) | **Khó phân biệt** giữa service chết và mạng chậm/lỡ nhịp gửi (phải dựa vào "heartbeat timeout") |
| **Xử lý Auto-scaling (1000+ services)** | Phụ thuộc **Service Discovery** (K8s API, Consul, Eureka...) | Service tự biết địa chỉ Server/Collector để đẩy lên ngay khi khởi động |
| **Phân mảnh / Chống quá tải tập trung** | Tốt: phân bổ lịch scrape đều theo thời gian (`scrape_interval` + jitter), dễ chạy nhiều Prometheus độc lập | Dễ gặp **Thundering Herd** nếu nhiều service gửi đồng loạt cùng thời điểm |
| **Vượt Firewall / Mạng sau NAT** | **Khó hơn.** Server Prometheus phải có đường mạng gọi vào target | **Thuận lợi.** Target chỉ cần mở chiều ra (outbound) tới Server/Collector |
| **CronJob / Batch Job chạy ngắn (vài giây)** | **Không scrape kịp**, phải dùng thêm **Pushgateway** | **Hỗ trợ tự nhiên**, script gửi xong rồi tắt |
| **Cấu hình & Debug cục bộ** | Tập trung 1 chỗ ở Prometheus; dễ kiểm tra bằng `curl /metrics` | Rải rác cấu hình endpoint/API key ở từng service hoặc phải cài thêm Agent trên host |

---

## 4. Kết luận bảo vệ kiến trúc Prometheus

Trong bối cảnh hệ thống Microservices hiện đại (đặc biệt chạy trên Kubernetes / Docker / Cloud):
1. **Chọn Prometheus (Pull + Service Discovery)** là kiến trúc tối ưu cho đa số **long-running microservices** vì giữ cho ứng dụng nhẹ, không bị ảnh hưởng ngược khi hệ thống giám sát gặp sự cố, kiểm soát tập trung và phát hiện service chết (`up == 0`) chính xác.
2. **Bài toán 1000 services Auto-scaling** được giải quyết triệt để bằng **Service Discovery** (Kubernetes SD / Consul / Eureka), hoàn toàn không cấu hình tĩnh.
3. **Kết hợp Pushgateway** cho các tác vụ **CronJob / Batch ngắn hạn** (hoặc **Prometheus Agent `remote_write`** cho các vùng mạng bị chặn inbound) sẽ lấp đầy những điểm khuyết hiếm hoi của mô hình Pull mà vẫn giữ được toàn bộ sức mạnh truy vấn PromQL và hệ sinh thái của Prometheus.
