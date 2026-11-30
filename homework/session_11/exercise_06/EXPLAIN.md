# Bài 6: Load Balancing Và Subdomain Routing Toàn Diện

Tài liệu này giải thích thiết kế file cấu hình [`nginx.conf`](nginx.conf) hoàn chỉnh nhằm đáp ứng tình huống tăng tải đột biến ngày Black Friday (Load Balancing 3 instance Backend) và tách riêng cổng quản trị qua Subdomain (`admin.my-ecommerce.com`).

---

## 1. Kiến trúc tổng thể

```text
                                 ┌──(Host: admin.my-ecommerce.com)──▶ React Admin (localhost:4000)
Client ──[HTTP :80]──▶ Nginx ────┤
                                 │                                  ┌──▶ Backend 1 (localhost:8080)
                                 └──(Host: my-ecommerce.com)────────┼──▶ Backend 2 (localhost:8081)  [/api/*]
                                                                    ├──▶ Backend 3 (localhost:8082)
                                                                    └──▶ Frontend  (localhost:3000)  [/]
```

---

## 2. Subdomain Routing (`admin.my-ecommerce.com`)

Nginx dùng chỉ thị `server_name` kết hợp HTTP `Host` header mà trình duyệt gửi lên để phân biệt lưu lượng đi vào cùng cổng `80`:

- Khi người dùng truy cập `http://admin.my-ecommerce.com`, Nginx khớp với block `server` có `server_name admin.my-ecommerce.com;` và proxy toàn bộ request tới container React Admin ở `http://localhost:4000`.
- Khi người dùng truy cập `http://my-ecommerce.com` (hoặc `www.my-ecommerce.com`), Nginx khớp với block `server` chính, tách `/api/` sang cụm Backend và `/` sang Frontend `localhost:3000`.

> **Lưu ý DNS:** Để `admin.my-ecommerce.com` hoạt động thực tế, cần tạo thêm bản ghi DNS `A` (hoặc `CNAME`) cho subdomain `admin` trỏ về cùng địa chỉ IP public của VPS.

---

## 3. Load Balancing (Round Robin) & Tự động Failover khi node 8080 chết

### A. Khối `upstream backend_api`
```nginx
upstream backend_api {
    server localhost:8080 max_fails=3 fail_timeout=30s;
    server localhost:8081 max_fails=3 fail_timeout=30s;
    server localhost:8082 max_fails=3 fail_timeout=30s;
}
```
- **Thuật toán Round Robin:** Khi không khai báo thuật toán khác (`least_conn`, `ip_hash`), Nginx mặc định phân phối request tuần tự đều cho cả 3 instance: Request 1 $\rightarrow$ `8080`, Request 2 $\rightarrow$ `8081`, Request 3 $\rightarrow$ `8082`, Request 4 $\rightarrow$ quay lại `8080`...
- **Khớp vào `location /api/`:** Chỉ thị `proxy_pass http://backend_api;` trỏ tới tên nhóm `upstream` thay vì một địa chỉ IP/port đơn lẻ.

### B. Cơ chế tự động xử lý khi server `8080` chết (Passive Health Check & Failover)
```nginx
proxy_next_upstream error timeout http_502 http_503 http_504;
proxy_next_upstream_tries 3;
proxy_connect_timeout 3s;
```
Quá trình tự phục hồi diễn ra qua 2 lớp bảo vệ:
1. **Chuyển tiếp tức thì ngay trong cùng 1 request (`proxy_next_upstream`):** Khi `localhost:8080` vừa chết, lần kết nối tới `8080` sẽ bị lỗi (`Connection refused` / timeout `3s`). Nginx **không** trả lỗi `502` về cho khách hàng mà lập tức đẩy chính request đó sang node tiếp theo (`8081` hoặc `8082`). Khách hàng vẫn nhận được dữ liệu bình thường.
2. **Tạm cô lập node chết (`max_fails=3 fail_timeout=30s`):** Nếu `8080` thất bại `3` lần liên tiếp trong vòng `30` giây, Nginx đánh dấu `8080` là tạm ngưng (*unavailable*) trong `30` giây và chỉ đẩy toàn bộ traffic sang `8081` và `8082`. Hết `30` giây, Nginx gửi thử lại 1 request để kiểm tra; nếu `8080` đã được khởi động lại, nó tự động quay lại vòng chia tải.

---

## 4. Kiểm tra và áp dụng cấu hình an toàn

```bash
# 1. Sao chép vào /etc/nginx/nginx.conf (nên backup file cũ trước)
sudo cp /etc/nginx/nginx.conf /etc/nginx/nginx.conf.bak
sudo cp nginx.conf /etc/nginx/nginx.conf

# 2. Kiểm tra cú pháp cấu hình
sudo nginx -t

# 3. Nạp lại cấu hình không gián đoạn (Zero-downtime)
sudo systemctl reload nginx
```
