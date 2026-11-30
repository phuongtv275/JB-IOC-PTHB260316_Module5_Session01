# Bài 5: Phân Tích Kiến Trúc — API Gateway (Spring Cloud) vs Reverse Proxy (Nginx)

> **Tình huống:** *"Chúng ta đã có Spring Cloud Gateway đảm nhiệm việc gom API rồi, tại sao vẫn phải tốn tài nguyên chạy thêm Nginx ở phía trước nó nữa? Bỏ Nginx đi, mở cổng 80 cho Spring Gateway luôn!"*

**Kết luận kiến trúc (Architect Verdict): KHÔNG ĐƯỢC BỎ NGINX.**  
Nginx và Spring Cloud Gateway **không trùng lặp chức năng**, mà bổ trợ cho nhau ở **hai tầng hoàn toàn khác nhau** theo nguyên tắc **Separation of Concerns** (tách biệt trách nhiệm) và **Defense in Depth** (phòng thủ theo chiều sâu).

---

## 1. Phản biện luận điểm "Chạy thêm Nginx gây tốn tài nguyên"

Đây là ngộ nhận phổ biến khi chỉ nhìn vào tính năng *"cùng chuyển tiếp request"*:
- **Chi phí của Nginx cực thấp:** Nginx viết bằng C với kiến trúc *event-driven, non-blocking*, chỉ tiêu tốn khoảng **5–20 MB RAM** khi chạy và xử lý hàng chục nghìn kết nối đồng thời với mức CPU rất nhỏ.
- **Bỏ Nginx mới thực sự gây tốn tài nguyên (và sập hệ thống):** Nếu đẩy toàn bộ traffic thô từ Internet vào thẳng JVM (Spring Cloud Gateway), Spring Gateway sẽ phải tự gánh TLS/SSL handshake, tự nén Gzip, tự trả file tĩnh React và hứng trọn bot scan / DDoS tầng mạng. Khi JVM bị quá tải GC hoặc cạn heap vì traffic rác, cả hệ thống Microservices phía sau sẽ tê liệt theo.

---

## 2. Thế mạnh của Nginx — "Lá chắn rìa mạng" (Edge Network / L4–L7)

Nginx đứng ở **rìa mạng (Edge Network)**, tiếp xúc trực tiếp với Internet ở cổng `80`/`443`:

1. **Chống DDoS & Rate Limiting tầng mạng ("Chặn đạn"):**
   - Hấp thụ hiệu quả các cuộc tấn công tầng kết nối như *Slowloris*, flood TCP/HTTP, bot dò quét lỗ hổng (`/wp-admin`, `/.env`) trước khi request kịp chạm tới tầng Java.
   - Dùng `limit_req_zone` và `limit_conn_zone` để chặn IP spam ở tốc độ C-native, đồng thời giới hạn payload bằng `client_max_body_size` (ví dụ chặn ngay các request upload 1GB vào Gateway).
2. **SSL/TLS Termination & Quản lý chứng chỉ tập trung:**
   - Nginx xử lý bắt tay TLS và giải mã HTTPS rất nhanh nhờ thư viện OpenSSL tầng hệ thống, dễ dàng tích hợp **Let's Encrypt / Certbot** và tự động redirect `80 -> 443`.
   - Spring Cloud Gateway bên trong chỉ cần giao tiếp HTTP nội bộ nhẹ nhàng, không phải cấu hình keystore `.jks`/`.p12` phức tạp hay khởi động lại JVM mỗi lần gia hạn chứng chỉ.
3. **Phục vụ Static Assets & Tối ưu băng thông:**
   - Các hệ thống E-commerce luôn có Frontend (React/Vue build ra HTML/JS/CSS) và ảnh/media. Nginx phục vụ file tĩnh bằng cơ chế `sendfile` (zero-copy từ kernel), kết hợp nén **Gzip/Brotli** và HTTP Caching — giải phóng hoàn toàn tài nguyên cho Backend.
4. **An toàn vận hành & Zero-downtime Reload:**
   - Nginx chạy theo mô hình Master–Worker, hỗ trợ bind cổng đặc quyền (`80`/`443`) an toàn và nạp lại cấu hình tức thì bằng `nginx -t && systemctl reload nginx` mà **không rớt kết nối đang mở**. Ngược lại, khởi động lại một service Spring Boot mất từ vài giây đến vài chục giây.

---

## 3. Thế mạnh của Spring Cloud Gateway — "Bộ não định tuyến nghiệp vụ" (Application Layer)

Spring Cloud Gateway nằm sau Nginx, thuộc **tầng ứng dụng Microservices** và hiểu sâu ngữ cảnh của hệ thống Java/Spring:

1. **Tích hợp Service Discovery (Eureka / Consul / Kubernetes):**
   - Định tuyến động thông qua tên service (`lb://product-service`, `lb://order-service`) kết hợp Client-side Load Balancing. Khi một microservice tăng/giảm số lượng instance hoặc đổi IP/port, Gateway tự cập nhật danh sách mà không cần sửa file cấu hình Nginx thủ công.
2. **Bảo mật tầng ứng dụng (JWT / OAuth2 / RBAC):**
   - Xác thực chữ ký JWT, kiểm tra hạn token, gọi Identity Provider / OAuth2 server, phân quyền theo vai trò (`ROLE_ADMIN`, `ROLE_CUSTOMER`) và giải mã ngữ cảnh người dùng (`X-User-Id`, `X-Tenant-Id`) gắn vào header nội bộ cho các service phía sau. *(Nginx bản mã nguồn mở không hỗ trợ kiểm tra logic phân quyền phức tạp và tương tác hệ sinh thái Spring Security tốt như Spring Cloud Gateway.)*
3. **Filter nghiệp vụ & Resilience (Khả năng chịu lỗi):**
   - Viết custom `GatewayFilter` / `GlobalFilter` bằng Java để biến đổi request/response, rewrite path, gắn `Correlation-ID` phục vụ Distributed Tracing (Micrometer/Zipkin).
   - Tích hợp **Circuit Breaker (Resilience4j)**, cơ chế **Retry**, và **Fallback** (trả về dữ liệu dự phòng/thông báo thân thiện khi `order-service` tạm thời gặp sự cố thay vì văng lỗi thô).
4. **Rate Limiting theo danh tính người dùng (Business Rate Limit):**
   - Kết hợp Redis (Token Bucket) để giới hạn theo `userId`, `API Key` hoặc gói cước khách hàng — giải quyết bài toán mà Rate Limit theo IP ở Nginx không làm được (ví dụ: 500 nhân viên cùng dùng chung 1 IP mạng công ty).

---

## 4. Bảng so sánh nhanh Nginx vs Spring Cloud Gateway

| Tiêu chí | Nginx (Edge Reverse Proxy) | Spring Cloud Gateway (API Gateway) |
| :--- | :--- | :--- |
| **Vị trí kiến trúc** | Rìa mạng (Edge Network, cổng `80`/`443`) | Tầng ứng dụng (nội bộ, cổng `8080`) |
| **Công nghệ nền tảng** | Ngôn ngữ C, Event-driven cực nhẹ | Java / JVM, Project Reactor (WebFlux/Netty) |
| **Xử lý SSL/TLS & Static** | **Xuất sắc** (OpenSSL, `sendfile`, Gzip/Brotli) | Kém phù hợp, lãng phí JVM Heap/CPU |
| **Chặn DDoS / Bot tầng mạng** | **Xuất sắc** (`limit_req`, `limit_conn`, WAF) | Không chuyên, dễ bị cạn tài nguyên trước |
| **Service Discovery (Eureka)** | Không tự tích hợp (bản Open Source cấu hình tĩnh) | **Bản địa (Native)** (`lb://service-name`) |
| **Bảo mật JWT / Filter nghiệp vụ** | Hạn chế (chủ yếu xử lý header/path đơn giản) | **Xuất sắc** (Spring Security, Filter Java, Tracing) |
| **Circuit Breaker / Fallback** | Chỉ có healthcheck/failover cơ bản | **Chuyên sâu** (Resilience4j, Retry, Fallback) |
| **Cập nhật cấu hình** | **Zero-downtime** (`systemctl reload nginx`) | Cần restart hoặc Spring Cloud Bus/Actuator refresh |

---

## 5. Sơ đồ luồng dữ liệu (Data Flow) chuẩn trong hệ thống Microservices

```mermaid
flowchart TD
    Client["Client (Trình duyệt / Mobile App)"] -->|"HTTPS :443"| Nginx["Nginx Edge Reverse Proxy (:80 -> :443)"]

    subgraph Edge["Tầng rìa mạng (Public Network)"]
        Nginx
    end

    Nginx -->|"1. Chặn DDoS / Rate Limit IP / SSL Termination"| Nginx
    Nginx -->|"2. Request tĩnh: /, /assets/*.js, *.css"| Static["React Frontend Build / Static Server (:3000)"]
    Nginx -->|"3. Request API: /api/* (HTTP nội bộ + X-Forwarded-*)"| Gateway["Spring Cloud Gateway (:8080)"]

    subgraph Internal["Tầng ứng dụng nội bộ (Private Network / Localhost)"]
        Gateway -->|"4. Xác thực JWT + Rate Limit User + Circuit Breaker"| Eureka["Eureka Service Discovery"]
        Gateway -->|"lb://product-service"| Product["Product Service"]
        Gateway -->|"lb://order-service"| Order["Order Service"]
        Gateway -->|"lb://payment-service"| Payment["Payment Service"]
    end
```

### Diễn giải luồng đi chuẩn của một Request:
1. **Client $\rightarrow$ Nginx (`HTTPS :443`):** Người dùng truy cập `https://my-ecommerce.com`. Nếu gọi `:80`, Nginx redirect `301` sang `:443`.
2. **Tại Nginx (Edge Layer):**
   - Kiểm tra rate limit theo IP, lọc request quá kích thước (`client_max_body_size`), giải mã SSL/TLS.
   - Nếu là request giao diện/tài nguyên tĩnh (`/`, `/products`, `.js`, `.css`), Nginx phục vụ trực tiếp hoặc chuyển tới Frontend (:3000) và nén Gzip trả về ngay — **không làm phiền Spring Cloud Gateway**.
   - Nếu là request bắt đầu bằng `/api/`, Nginx gắn các header `Host`, `X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto` rồi chuyển tiếp vào mạng nội bộ tới **Spring Cloud Gateway (`127.0.0.1:8080`)**.
3. **Tại Spring Cloud Gateway (Application Layer):**
   - Xác thực JWT token, kiểm tra quyền, áp dụng Circuit Breaker và Rate Limit theo `userId` (lưu trên Redis).
   - Tra cứu địa chỉ service đang khỏe mạnh từ **Eureka Server** và định tuyến tới đúng microservice (`product-service`, `order-service`, `payment-service`).
4. **Tính bảo mật mạng:** Toàn bộ cổng `8080` của Gateway và cổng của các microservice con **chỉ mở nội bộ** (`127.0.0.1` hoặc private VPC, bị UFW/Firewall chặn từ bên ngoài). Kẻ tấn công từ Internet chỉ có duy nhất một cửa ngõ để chạm tới là **Nginx**.

---

## 6. Kết luận

Việc giữ **Nginx ở phía trước Spring Cloud Gateway** là chuẩn mực công nghiệp cho hệ thống Microservices:
- **Nginx** làm nhiệm vụ *"người gác cổng bọc thép"* ở rìa mạng: giải mã SSL, nén/cache file tĩnh, chặn tấn công tầng mạng.
- **Spring Cloud Gateway** làm nhiệm vụ *"nhạc trưởng điều phối nghiệp vụ"* bên trong: xác thực JWT, hỏi Eureka tìm service, chạy Circuit Breaker và điều hướng API thông minh.

Tham khảo mẫu cấu hình Nginx Edge minh họa tại [`edge-nginx.conf`](edge-nginx.conf).
