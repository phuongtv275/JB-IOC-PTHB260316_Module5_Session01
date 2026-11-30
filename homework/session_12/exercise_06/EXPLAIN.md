# Bài tập 6: Thiết kế Mô hình Mạng Bảo mật (Sáng tạo)

Tài liệu này trình bày kiến trúc mạng bảo mật cho hệ thống Microservices với Docker Compose ([`docker-compose.yml`](docker-compose.yml)) và cấu hình định tuyến Nginx API Gateway ([`nginx.conf`](nginx.conf)).

---

## 1. File `docker-compose.yml` hoàn chỉnh

```yaml
version: '3'
services:
  gateway:
    image: nginx:alpine
    ports:
      - "80:80"
    volumes:
      - ./nginx.conf:/etc/nginx/conf.d/default.conf:ro
    networks:
      - app-network

  user-service:
    image: my-user-api
    networks:
      - app-network

  order-service:
    image: my-order-api
    networks:
      - app-network

  db:
    image: postgres:15
    networks:
      - app-network

networks:
  app-network:
    driver: bridge
```

---

## 2. Mô hình mạng bảo mật & Giải pháp sử dụng Internal Network của Docker

```mermaid
flowchart LR
    Internet["Client / Internet"] -->|"HTTP :80 (Điểm chạm duy nhất)"| Gateway["gateway (nginx:alpine)<br/>ports: 80:80"]

    subgraph Network["app-network (Docker Custom Bridge Network)"]
        Gateway -->|"http://user-service:8080<br/>(Docker DNS)"| User["user-service<br/>(Không mở ports)"]
        Gateway -->|"http://order-service:8080<br/>(Docker DNS)"| Order["order-service<br/>(Không mở ports)"]
        User -->|"postgres://db:5432"| DB["db (postgres:15)<br/>(Không mở ports)"]
        Order -->|"postgres://db:5432"| DB
    end
```

### Nguyên tắc bảo vệ các dịch vụ nội bộ:
1. **Cách ly bề mặt tấn công (Single Entry Point):**
   - Duy nhất service `gateway` khai báo `ports: - "80:80"`, là cửa ngõ duy nhất nhận kết nối từ bên ngoài VPS/Internet (kết hợp UFW chỉ mở cổng `80`/`443` và `22`).
   - Các service `user-service`, `order-service` và `db` **không khai báo `ports:`**, nên Docker không tạo rule NAT/port-forwarding trên máy chủ host. Người dùng từ Internet hoàn toàn không thể truy cập trực tiếp vào Postgres (`5432`) hay các API nội bộ.
2. **Giao tiếp nội bộ trong `app-network`:**
   - Mọi container cùng tham gia vào mạng bridge riêng `app-network` (tách biệt với mạng `bridge` mặc định của Docker).
   - Các container trong cùng `app-network` có thể trao đổi dữ liệu trực tiếp với nhau qua mạng nội bộ của Docker mà không cần expose cổng ra host.

> **Mở rộng thực tế (Production Defense-in-Depth):** Nếu muốn chặn tuyệt đối các microservice và database gọi ra ngoài Internet (tránh rò rỉ dữ liệu nếu bị chiếm quyền), có thể tách thành 2 network: `edge-network` (cho `gateway`) và `backend-network` với cờ `internal: true` (cho `gateway`, `user-service`, `order-service`, `db`). Khi đó `gateway` vẫn phục vụ cổng `80` qua `edge-network`, còn tầng `backend-network` bị cô lập hoàn toàn khỏi Internet cả chiều vào lẫn chiều ra.

---

## 3. Cách Nginx gọi đến `user-service` dựa trên Docker DNS

Trong mạng `bridge` tùy chỉnh (`app-network`), Docker cung cấp sẵn một **Embedded DNS Server** tại địa chỉ `127.0.0.11` bên trong mỗi container:

1. **Đăng ký tên dịch vụ tự động:** Khi Docker Compose khởi tạo `app-network`, tên của từng service (`gateway`, `user-service`, `order-service`, `db`) tự động được đăng ký vào Docker DNS gắn với IP nội bộ của container tương ứng (ví dụ `172.20.0.3`).
2. **Nginx định tuyến theo tên service:** Trong [`nginx.conf`](nginx.conf), thay vì hardcode IP dễ thay đổi khi container restart, ta cấu hình:
   ```nginx
   location /api/users/ {
       proxy_pass http://user-service:8080;
   }
   ```
3. **Luồng phân giải tên miền nội bộ:**
   - Khi có request `GET /api/users/...` đi vào cổng `80` của `gateway`, Nginx gửi truy vấn DNS hỏi địa chỉ của hostname `user-service` tới Docker Embedded DNS (`127.0.0.11`).
   - Docker DNS trả về IP nội bộ hiện tại của container `user-service` trong `app-network`.
   - Nginx chuyển tiếp request qua mạng nội bộ tới đúng container `user-service:8080` và trả kết quả về cho client.
   - Tương tự, `user-service` và `order-service` kết nối tới database bằng hostname `db` (ví dụ `jdbc:postgresql://db:5432/...`).

> **Lưu ý:** Tính năng phân giải tên service bằng Docker DNS chỉ hoạt động trên **custom/user-defined bridge network** (`app-network`), **không** hoạt động trên mạng `bridge` mặc định của Docker.
