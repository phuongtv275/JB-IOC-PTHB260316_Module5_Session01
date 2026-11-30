# Bài 3: Bảo Mật Bằng HTTPS Với Let's Encrypt

Tài liệu này tổng hợp quy trình cài đặt SSL/TLS miễn phí từ **Let's Encrypt** bằng **Certbot**, mẫu cấu hình HTTPS thủ công cho Nginx và cơ chế tự động gia hạn chứng chỉ trên Linux cho domain `api.my-ecommerce.com`.

Các file đính kèm trong thư mục:
- [`certbot_ssl_setup.sh`](certbot_ssl_setup.sh): Tập hợp các lệnh cài đặt, cấp chứng chỉ và cấu hình auto-renew.
- [`api.my-ecommerce.com.conf`](api.my-ecommerce.com.conf): Mẫu cấu hình Nginx viết tay hỗ trợ HTTPS (Port `443`) và tự động chuyển hướng từ HTTP (Port `80`).

---

## 1. Chuỗi lệnh cài đặt `certbot` và `python3-certbot-nginx` trên Ubuntu

```bash
sudo apt update
sudo apt install -y certbot python3-certbot-nginx
```

- **`certbot`**: Công cụ dòng lệnh chính thức giao tiếp với máy chủ ACME của Let's Encrypt để xin cấp và gia hạn chứng chỉ SSL.
- **`python3-certbot-nginx`**: Plugin giúp Certbot đọc, phân tích và tự động sửa file cấu hình Nginx (thêm block `listen 443 ssl`, đường dẫn chứng chỉ và rule redirect HTTP $\rightarrow$ HTTPS) mà không cần chỉnh sửa bằng tay.

> **Điều kiện tiên quyết:** Domain `api.my-ecommerce.com` phải đã trỏ bản ghi DNS `A` về IP public của VPS, và tường lửa (UFW / Security Group) phải mở sẵn cổng `80` và `443`.

---

## 2. Lệnh cấp phát SSL tự động và cấu hình Nginx

```bash
sudo certbot --nginx -d api.my-ecommerce.com
```

Khi chạy lệnh trên, Certbot sẽ thực hiện tuần tự:
1. Tạo một đường dẫn xác thực tạm thời trên Nginx ở cổng `80` (`/.well-known/acme-challenge/...`) để Let's Encrypt kiểm tra quyền sở hữu domain (cơ chế **HTTP-01 Challenge**).
2. Nếu xác thực thành công, Let's Encrypt cấp chứng chỉ và Certbot lưu vào thư mục `/etc/letsencrypt/live/api.my-ecommerce.com/`.
3. Plugin Nginx tự động cập nhật file cấu hình virtual host để bật SSL trên cổng `443` và hỏi/thiết lập redirect toàn bộ truy cập `http://` sang `https://`, sau đó reload Nginx.

*(Nếu muốn chạy tự động hoàn toàn không cần bấm phím xác nhận, có thể thêm `--non-interactive --agree-tos -m <email> --redirect`.)*

---

## 3. Cấu hình Nginx viết tay cho HTTPS (Port 443)

Xem chi tiết trong file [`api.my-ecommerce.com.conf`](api.my-ecommerce.com.conf). Hai thành phần quan trọng nhất khi cấu hình thủ công:

### A. Redirect từ HTTP (Port 80) sang HTTPS (Port 443)
```nginx
server {
    listen 80;
    listen [::]:80;
    server_name api.my-ecommerce.com;

    return 301 https://$host$request_uri;
}
```
- Trả về mã **`301 Moved Permanently`** giúp trình duyệt và công cụ tìm kiếm (Google SEO) ghi nhận chuyển hướng vĩnh viễn sang `https://`, đồng thời giữ nguyên đường dẫn và tham số (`$request_uri`).

### B. Khai báo chứng chỉ SSL trên Port 443
```nginx
server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name api.my-ecommerce.com;

    ssl_certificate     /etc/letsencrypt/live/api.my-ecommerce.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/api.my-ecommerce.com/privkey.pem;
    ...
}
```
- **`ssl_certificate`**: Trỏ tới file `fullchain.pem` — chứa chứng chỉ của domain **kèm chuỗi chứng chỉ trung gian (Intermediate CA)** của Let's Encrypt. *(Không nên trỏ vào `cert.pem` vì một số trình duyệt hoặc ứng dụng mobile sẽ báo lỗi không tin cậy do thiếu chuỗi trung gian.)*
- **`ssl_certificate_key`**: Trỏ tới file `privkey.pem` — khóa bí mật (Private Key) tương ứng dùng để giải mã phiên TLS.
- **SSL Termination tại Nginx**: Nginx giải mã HTTPS từ client ở cổng `443`, sau đó gửi request HTTP nội bộ tới Backend (`http://localhost:8080`) kèm header `X-Forwarded-Proto $scheme` (giá trị `https`) để Backend biết kết nối gốc của người dùng là bảo mật.

---

## 4. Câu hỏi bẫy: Chứng chỉ Let's Encrypt hết hạn sau 90 ngày — Thiết lập tự động gia hạn (Auto-Renew) như thế nào?

Chứng chỉ Let's Encrypt chỉ có hiệu lực **90 ngày** (nhằm khuyến khích tự động hóa và giảm rủi ro nếu lộ khóa). Không bao giờ gia hạn bằng tay; trên Linux ta thiết lập tự động bằng **Systemd Timer** hoặc **Cronjob**.

### Cách 1: Dùng Systemd Timer (Mặc định trên Ubuntu hiện đại)
Khi cài đặt `certbot` qua `apt`, Ubuntu tự động tạo sẵn service và timer `certbot.timer` chạy **2 lần mỗi ngày** với thời gian ngẫu nhiên:

```bash
# Kiểm tra trạng thái timer đang chạy hay chưa
sudo systemctl status certbot.timer

# Xem lịch chạy tiếp theo
sudo systemctl list-timers | grep certbot

# Chạy thử nghiệm (dry-run) để chắc chắn gia hạn không bị lỗi
sudo certbot renew --dry-run
```

### Cách 2: Dùng Cronjob (Khi dùng môi trường không có systemd timer hoặc muốn tự kiểm soát lịch)
Mở crontab của user `root` (`sudo crontab -e`) và thêm dòng sau:

```cron
0 3 * * * /usr/bin/certbot renew --quiet --deploy-hook "systemctl reload nginx"
```

**Giải thích các tham số:**
- `0 3 * * *`: Chạy kiểm tra định kỳ vào lúc **03:00 sáng mỗi ngày**.
- `certbot renew`: Certbot kiểm tra thời hạn chứng chỉ; nếu còn **trên 30 ngày** thì bỏ qua không làm gì, chỉ thực hiện gia hạn khi chứng chỉ còn **dưới 30 ngày** (tức sau khoảng 60 ngày sử dụng).
- `--quiet`: Tắt output thông thường, chỉ ghi log nếu có lỗi.
- `--deploy-hook "systemctl reload nginx"`: Chỉ chạy lệnh `reload` Nginx **khi và chỉ khi chứng chỉ thực sự vừa được gia hạn mới**, giúp Nginx nạp file `fullchain.pem` mới vào RAM mà không làm ngắt kết nối của người dùng đang truy cập.
