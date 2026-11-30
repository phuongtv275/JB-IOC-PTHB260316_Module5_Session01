# Bài 1: Cấu Hình Nginx Reverse Proxy Cơ Bản

Tài liệu này giải thích cấu hình Nginx Reverse Proxy trong file [`default`](default) (thường đặt tại `/etc/nginx/sites-available/default` trên VPS Ubuntu/Debian) để chuyển tiếp toàn bộ request từ cổng `80` sang ứng dụng React Frontend đang chạy ở cổng `3000`.

---

## 1. Khái niệm Reverse Proxy & Tình huống nghiệp vụ

**Reverse Proxy** là máy chủ trung gian đứng trước các ứng dụng backend/frontend. Thay vì để người dùng kết nối trực tiếp tới cổng nội bộ của ứng dụng (`http://domain.com:3000`), mọi request từ trình duyệt sẽ đi qua cổng HTTP tiêu chuẩn (`80`) của Nginx trước, sau đó Nginx âm thầm chuyển tiếp request tới ứng dụng nội bộ và trả kết quả về cho người dùng.

**Luồng hoạt động:**
```text
Client (Trình duyệt) ──[HTTP :80]──▶ Nginx (Reverse Proxy) ──[localhost:3000]──▶ React App
```

Lợi ích:
- Người dùng chỉ cần gõ `http://domain.com` (mặc định cổng 80) thay vì phải nhớ `:3000`.
- Che giấu kiến trúc và cổng chạy thật của ứng dụng bên trong VPS.
- Dễ dàng mở rộng sau này (cấu hình HTTPS/SSL ở Nginx, nén Gzip, cache file tĩnh, giới hạn tốc độ...).

---

## 2. Giải thích cấu hình trong file `default`

```nginx
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    server_name domain.com www.domain.com;

    location / {
        proxy_pass http://localhost:3000;
        proxy_http_version 1.1;

        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
    }
}
```

- **`listen 80 default_server;` và `listen [::]:80 default_server;`**: Yêu cầu Nginx lắng nghe tất cả các kết nối HTTP trên cổng `80` (cả IPv4 và IPv6). Cờ `default_server` đảm bảo khối `server` này là mặc định nếu có request truy cập trực tiếp bằng IP của VPS.
- **`server_name domain.com www.domain.com;`**: Chỉ định tên miền mà virtual host này phục vụ.
- **`location /`**: Khớp với **mọi đường dẫn URL** bắt đầu bằng `/` (tức là toàn bộ request gửi đến trang web).
- **`proxy_http_version 1.1;`**: Sử dụng HTTP/1.1 khi giao tiếp với ứng dụng upstream (cần thiết cho keep-alive và WebSocket).
- **Các chỉ thị `proxy_set_header`**:
  - `Host $host`: Giữ nguyên tên miền gốc mà người dùng gõ trên trình duyệt thay vì bị đổi thành `localhost:3000`.
  - `X-Real-IP $remote_addr` & `X-Forwarded-For $proxy_add_x_forwarded_for`: Truyền địa chỉ IP thật của người dùng xuống cho ứng dụng phía sau (vì nếu không có, ứng dụng sẽ chỉ thấy IP của Nginx là `127.0.0.1`).
  - `X-Forwarded-Proto $scheme`: Cho ứng dụng biết giao thức ban đầu người dùng sử dụng (`http` hoặc `https`).
  - `Upgrade` & `Connection "upgrade"`: Hỗ trợ nâng cấp kết nối WebSocket (cần cho React dev server HMR hoặc các tính năng realtime).

---

## 3. Ý nghĩa của chỉ thị `proxy_pass`

`proxy_pass http://localhost:3000;` là **chỉ thị cốt lõi** biến Nginx thành một Reverse Proxy:

1. **Chuyển hướng xử lý nội bộ:** Khi request khớp với `location /`, Nginx sẽ không tự tìm file HTML/tĩnh trên ổ đĩa (như với `root` hay `try_files`) mà đóng vai trò như một client trung gian, gửi tiếp request đó tới địa chỉ đích `http://localhost:3000`.
2. **Trả phản hồi minh bạch:** Ứng dụng React tại port `3000` xử lý và trả về HTML/JS/CSS cho Nginx; Nginx chuyển nguyên vẹn phản hồi đó về cho trình duyệt. Người dùng không hề thấy port `3000` trên thanh địa chỉ.

> **Lưu ý thực tế:** Khi cấu hình trên VPS, nếu `localhost` phân giải thành IPv6 (`::1`) trong khi ứng dụng React chỉ lắng nghe trên IPv4 (`127.0.0.1`), Nginx có thể thử kết nối `::1:3000` trước rồi mới fallback. Khi triển khai thực tế, nhiều kỹ sư thường viết thẳng `http://127.0.0.1:3000` để tránh độ trễ hoặc lỗi phân giải IPv6 không mong muốn.

---

## 4. Câu hỏi bẫy: Nếu ứng dụng React ở port 3000 bị sập, Nginx sẽ trả về lỗi HTTP Code nào?

**Trả lời: Nginx sẽ trả về mã lỗi HTTP `502 Bad Gateway`.**

### Giải thích nguyên nhân:
1. Tiến trình Nginx vẫn hoạt động bình thường ở cổng `80` và tiếp nhận kết nối từ trình duyệt người dùng.
2. Nginx thực hiện mở kết nối TCP tới máy chủ đích (upstream) là `localhost:3000` theo chỉ thị `proxy_pass`.
3. Vì ứng dụng React ở cổng `3000` đã bị sập (không còn tiến trình nào lắng nghe trên cổng đó), nhân hệ điều hành lập tức từ chối kết nối và trả về lỗi **`Connection refused`**.
4. Nginx (với vai trò Gateway/Proxy) không nhận được phản hồi hợp lệ từ máy chủ phía sau, nên trả về cho trình duyệt mã lỗi **`502 Bad Gateway`** (cổng trung gian nhận được phản hồi lỗi / không kết nối được tới máy chủ đích).

### Phân biệt nhanh với các mã lỗi dễ nhầm:
| Mã lỗi HTTP | Ý nghĩa | Khi nào xảy ra với Nginx Reverse Proxy? |
| :--- | :--- | :--- |
| **`502 Bad Gateway`** | Lỗi từ phía upstream | **App ở port 3000 bị sập / tắt hẳn** (`Connection refused`) hoặc ngắt kết nối giữa chừng trước khi trả header hợp lệ. |
| **`504 Gateway Timeout`** | Upstream quá thời gian chờ | App ở port 3000 **vẫn đang chạy** và nhận request, nhưng xử lý quá lâu vượt quá `proxy_read_timeout` (mặc định 60s) mà không trả về dữ liệu. |
| **`503 Service Unavailable`** | Dịch vụ tạm thời không sẵn sàng | Thường do cấu hình giới hạn tải (`limit_req`, `limit_conn`) hoặc chủ động bảo trì, không phải lỗi mặc định khi app chết. |

---

## 5. Cách kiểm tra và kích hoạt cấu hình trên VPS

```bash
# 1. Sao chép file cấu hình vào sites-available (hoặc chỉnh sửa trực tiếp)
sudo cp default /etc/nginx/sites-available/default

# 2. Đảm bảo đã có symlink trong sites-enabled (mặc định Ubuntu đã có sẵn)
sudo ln -sf /etc/nginx/sites-available/default /etc/nginx/sites-enabled/default

# 3. Kiểm tra cú pháp cấu hình Nginx
sudo nginx -t

# 4. Tải lại Nginx để áp dụng cấu hình mới
sudo systemctl reload nginx
```
