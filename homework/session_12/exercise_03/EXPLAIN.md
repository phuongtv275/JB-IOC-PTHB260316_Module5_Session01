# Bài tập 3: Cấu hình Header Security (Vận dụng chuyên sâu)

Tài liệu này trình bày cấu hình bổ sung các HTTP Security Headers trong [`secure.example.com.conf`](secure.example.com.conf) nhằm bảo vệ ứng dụng khỏi các tấn công web phổ biến (Clickjacking, MIME-sniffing, SSL stripping) và cách kiểm chứng bằng `curl -I`.

---

## 1. File cấu hình Nginx hoàn chỉnh

```nginx
server {
    listen 443 ssl;
    server_name secure.example.com;

    ssl_certificate /etc/nginx/ssl/server.crt;
    ssl_certificate_key /etc/nginx/ssl/server.key;

    # HTTP Security Headers
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;

    location / {
        proxy_pass http://localhost:8080;
    }
}
```

### Lưu ý kỹ thuật khi dùng `add_header` trong Nginx:
- **Từ khóa `always`**: Mặc định, `add_header` chỉ gắn header cho các mã phản hồi thành công/chuyển hướng (`200`, `201`, `204`, `206`, `301`, `302`, `303`, `304`, `307`, `308`). Thêm `always` đảm bảo các header bảo mật vẫn được trả về cả khi ứng dụng gặp lỗi `4xx`/`5xx`.
- **Quy tắc kế thừa trong Nginx**: Các `add_header` đặt trong block `server` sẽ được kế thừa xuống `location /` nếu `location /` không khai báo bất kỳ `add_header` nào khác. Nếu sau này thêm `add_header` riêng trong một `location`, cần khai báo lại các security header trong `location` đó (hoặc tách thành file snippet `include`).

---

## 2. Ý nghĩa các Security Headers đã cấu hình

| Header | Giá trị | Tác dụng bảo mật |
| :--- | :--- | :--- |
| **`X-Frame-Options`** | `SAMEORIGIN` | Chống tấn công **Clickjacking** — chỉ cho phép nhúng trang web vào `<iframe>` / `<frame>` thuộc cùng domain (`secure.example.com`), chặn các website bên ngoài nhúng ẩn trang của bạn. |
| **`X-Content-Type-Options`** | `nosniff` | Chống tấn công **MIME-sniffing / XSS** — buộc trình duyệt tuân thủ đúng `Content-Type` do server trả về, không tự ý đoán hoặc thực thi một file text/ảnh như JavaScript/HTML. |
| **`Strict-Transport-Security` (HSTS)** | `max-age=31536000; includeSubDomains` | Bắt buộc trình duyệt chỉ giao tiếp qua **HTTPS** trong vòng **1 năm** (`31536000` giây) cho cả domain chính và toàn bộ subdomain (`includeSubDomains`), ngăn chặn tấn công hạ cấp giao thức (**SSL Stripping / MITM**). |

---

## 3. Kiểm tra cấu hình và kiểm chứng bằng `curl -I`

### Bước 1: Kiểm tra cú pháp và tải lại Nginx
```bash
sudo nginx -t && sudo systemctl reload nginx
```

### Bước 2: Dùng `curl -I` để kiểm chứng HTTP Response Headers
```bash
curl -I https://secure.example.com
```

> **Trường hợp test trong môi trường lab/local:**
> - Nếu chứng chỉ `/etc/nginx/ssl/server.crt` là self-signed, thêm cờ `-k` (`--insecure`):
>   ```bash
>   curl -Ik https://secure.example.com
>   ```
> - Nếu chưa trỏ DNS thật về IP máy chủ, dùng thêm `--resolve`:
>   ```bash
>   curl -Ik --resolve secure.example.com:443:127.0.0.1 https://secure.example.com
>   ```

**Kết quả mong đợi (mẫu output):**
```http
HTTP/1.1 200 OK
Server: nginx
Content-Type: text/html
...
X-Frame-Options: SAMEORIGIN
X-Content-Type-Options: nosniff
Strict-Transport-Security: max-age=31536000; includeSubDomains
```
