# Bài 2: Định Tuyến Request Đến API Gateway (Path-Based Routing)

Tài liệu này giải thích cấu hình Nginx trong file [`default`](default) (tương ứng `/etc/nginx/sites-available/default`) để thực hiện **Path-based Routing** trên cùng một domain ở cổng `80`: tách luồng request API sang Backend API Gateway (`localhost:8080`) và các request giao diện sang Frontend React (`localhost:3000`).

---

## 1. Kiến trúc Path-Based Routing

Thay vì phải tách Frontend ở `domain.com` và API ở `domain.com:8080` (dễ gây lỗi CORS và bất tiện cho người dùng), Nginx đứng ở cổng `80` sẽ đọc phần đường dẫn (URI path) của mỗi request để quyết định nơi chuyển tiếp:

```text
                        ┌──[/api/*]──▶ http://localhost:8080 (Backend API Gateway)
Client ──[HTTP :80]──▶ Nginx
                        └──[còn lại: /, /about, /products]──▶ http://localhost:3000 (React Frontend)
```

---

## 2. Giải thích cấu hình với 2 block `location`

### A. Block `location /api/` (Backend API Gateway)
```nginx
location /api/ {
    proxy_pass http://localhost:8080;
    proxy_http_version 1.1;

    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```
- **`location /api/`**: Khớp với mọi đường dẫn bắt đầu bằng `/api/` (ví dụ `/api/products`, `/api/orders/123`).
- **Cơ chế ưu tiên của Nginx:** Với các `location` dạng prefix (tiền tố), Nginx luôn chọn **prefix dài nhất khớp với URL**. Vì `/api/` dài hơn `/`, mọi request `/api/...` sẽ đi vào block này thay vì rơi vào `location /`.
- **Lưu ý dấu `/` ở cuối `proxy_pass`:**
  - Dùng `proxy_pass http://localhost:8080;` (**không** có `/` ở cuối): Nginx giữ nguyên đường dẫn `/api/...` khi gửi tới Backend (ví dụ `http://domain.com/api/products` $\rightarrow$ `http://localhost:8080/api/products`).
  - Nếu viết `http://localhost:8080/;` (**có** `/` ở cuối): Nginx sẽ cắt bỏ tiền tố `/api/` và chỉ gửi `/products` tới port `8080`. Cần chọn đúng theo cấu hình route của API Gateway.

### B. Block `location /` (Frontend React)
```nginx
location / {
    proxy_pass http://localhost:3000;
    ...
}
```
- Đóng vai trò là nhánh mặc định (fallback) cho mọi request không bắt đầu bằng `/api/` như `/`, `/about`, `/products`, file JS/CSS của React... và chuyển tiếp tới `http://localhost:3000`.

### C. Các Header quan trọng khi proxy
- **`Host $host`**: Giữ nguyên tên miền gốc (`domain.com`) thay vì bị đổi thành `localhost:8080` hay `localhost:3000`.
- **`X-Real-IP $remote_addr`**: Gửi địa chỉ IP của thiết bị kết nối trực tiếp tới Nginx (thường là IP thật của client).
- **`X-Forwarded-For $proxy_add_x_forwarded_for`**: Giữ chuỗi IP qua các tầng proxy.
- **`X-Forwarded-Proto $scheme`**: Cho Backend biết người dùng ban đầu gọi bằng `http` hay `https`.

---

## 3. Câu hỏi bẫy: Tại sao phải truyền Header `X-Forwarded-For`? Nếu không truyền, Backend sẽ thấy IP của ai?

### Nếu không truyền `X-Forwarded-For`, Backend sẽ thấy IP của ai?
**Backend sẽ chỉ nhìn thấy IP của máy chủ Nginx — cụ thể là `127.0.0.1` (hoặc `::1`)** do cả hai chạy trên cùng VPS.

**Lý do:** Ở tầng TCP/IP, kết nối mạng đi vào cổng `8080` của Backend được thiết lập trực tiếp bởi tiến trình **Nginx**, chứ không phải từ trình duyệt của người dùng. Do đó, biến địa chỉ nguồn kết nối (`REMOTE_ADDR`) mà Backend đọc được từ socket luôn là địa chỉ nội bộ của Nginx (`127.0.0.1`).

### Tại sao bắt buộc phải truyền `X-Forwarded-For`?
1. **Ghi log & Truy vết (Audit / Debugging):** Nếu mọi request đều hiển thị nguồn là `127.0.0.1`, đội ngũ vận hành không thể biết request đó đến từ người dùng nào khi cần điều tra lỗi hoặc truy vết hành vi bất thường.
2. **Giới hạn tốc độ (Rate Limiting) & Chống tấn công:** Nếu Backend áp dụng rate-limit theo IP (ví dụ: mỗi IP tối đa 100 request/phút) mà không đọc `X-Forwarded-For`, mọi người dùng đều bị gộp chung thành một IP `127.0.0.1` $\rightarrow$ chỉ cần 1 người gửi nhiều request hoặc toàn bộ hệ thống có >100 request/phút là **tất cả người dùng khác đều bị chặn oan**.
3. **Bảo mật & Nghiệp vụ E-commerce:** Các tính năng như chặn IP spam (IP Blacklist), phát hiện gian lận thanh toán (Fraud Detection), hoặc thống kê khu vực địa lý (GeoIP) đều cần IP thật của client.
4. **Hỗ trợ đi qua nhiều tầng Proxy / CDN:** Khác với `X-Real-IP` chỉ giữ 1 IP duy nhất, biến `$proxy_add_x_forwarded_for` của Nginx sẽ nối thêm IP mới vào danh sách có sẵn (ví dụ: `<IP_Client>, <IP_CDN>`), giúp Backend lần ra IP gốc ngay cả khi hệ thống đặt sau Cloudflare hoặc Load Balancer.

---

## 4. Cách kiểm tra và áp dụng cấu hình trên VPS

```bash
# 1. Sao chép file cấu hình vào sites-available
sudo cp default /etc/nginx/sites-available/default

# 2. Kiểm tra cú pháp Nginx
sudo nginx -t

# 3. Tải lại Nginx để áp dụng cấu hình
sudo systemctl reload nginx
```
