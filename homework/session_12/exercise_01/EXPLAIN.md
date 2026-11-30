# Bài tập 1: Xử lý sự cố sập Nginx (Vận dụng cơ bản)

Tài liệu này phân tích nguyên nhân lỗi cú pháp trong file cấu hình `/etc/nginx/sites-enabled/app.conf`, cách khắc phục (file đã sửa lưu tại [`app.conf`](app.conf)) và các lệnh kiểm tra, tải lại dịch vụ Nginx an toàn.

---

## 1. Phân tích thông báo lỗi & Xác định nguyên nhân

**Thông báo lỗi từ Nginx:**
```text
nginx: [emerg] unexpected "proxy_set_header" in /etc/nginx/sites-enabled/app.conf:7
```

**Đoạn cấu hình gốc gây lỗi:**
```nginx
1: server {
2:     listen 80;
3:     server_name example.com;
4:
5:     location / {
6:         proxy_pass http://localhost:8080
7:         proxy_set_header Host $host;
8:         proxy_set_header X-Real-IP $remote_addr;
9:     }
10: }
```

### Nguyên nhân chính xác:
- **Vị trí lỗi thực tế:** **Dòng 6** (`proxy_pass http://localhost:8080`) bị **thiếu dấu chấm phẩy (`;`)** ở cuối chỉ thị.
- **Tại sao Nginx lại báo lỗi ở dòng 7 (`unexpected "proxy_set_header"`)?**
  - Trong cú pháp cấu hình Nginx, mỗi chỉ thị đơn (simple directive) **bắt buộc phải kết thúc bằng dấu `;`**, và một chỉ thị có thể viết trải dài qua nhiều dòng.
  - Vì dòng 6 thiếu dấu `;`, bộ phân tích cú pháp (parser) của Nginx hiểu rằng chỉ thị `proxy_pass` vẫn chưa kết thúc và đọc tiếp xuống dòng 7.
  - Khi gặp từ khóa `proxy_set_header` ở dòng 7, Nginx tưởng đây là tham số thừa của `proxy_pass` (vốn chỉ nhận một tham số đích) nên dừng lại ở mức `[emerg]` và báo `unexpected "proxy_set_header" in ...:7`.

---

## 2. Cách sửa cấu hình

Thêm dấu chấm phẩy `;` vào cuối dòng 6:

```diff
     location / {
-        proxy_pass http://localhost:8080
+        proxy_pass http://localhost:8080;
         proxy_set_header Host $host;
         proxy_set_header X-Real-IP $remote_addr;
     }
```

**File [`app.conf`](app.conf) hoàn chỉnh sau khi sửa:**
```nginx
server {
    listen 80;
    server_name example.com;

    location / {
        proxy_pass http://localhost:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }
}
```

---

## 3. Lệnh kiểm tra cấu hình và khởi động / tải lại Nginx

Trước khi áp dụng cấu hình mới, luôn chạy kiểm tra cú pháp để tránh làm gián đoạn dịch vụ:

### Bước 1: Kiểm tra cú pháp cấu hình (`nginx -t`)
```bash
sudo nginx -t
```
Nếu cấu hình hợp lệ, kết quả trả về sẽ có dạng:
```text
nginx: the configuration file /etc/nginx/nginx.conf syntax is ok
nginx: configuration file /etc/nginx/nginx.conf test is successful
```

### Bước 2: Tải lại hoặc khởi động lại dịch vụ Nginx
- **Tải lại cấu hình không gián đoạn (Zero-downtime reload)** khi Nginx vẫn đang chạy:
  ```bash
  sudo systemctl reload nginx
  ```
  *(Hoặc dùng `sudo nginx -s reload`)*
- **Khởi động lại / khởi động dịch vụ** nếu Nginx đã bị dừng hoặc không thể tự khởi động trước đó:
  ```bash
  sudo systemctl restart nginx
  # hoặc nếu dịch vụ đang stopped:
  sudo systemctl start nginx
  ```
- **Gộp lệnh an toàn (chỉ reload khi test syntax thành công):**
  ```bash
  sudo nginx -t && sudo systemctl reload nginx
  ```
- **Kiểm tra trạng thái dịch vụ sau khi xử lý:**
  ```bash
  sudo systemctl status nginx
  ```
