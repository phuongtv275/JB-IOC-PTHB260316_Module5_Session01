# Bài 4: Tối Ưu Hóa Và Reload Cấu Hình Không Gián Đoạn

Tài liệu này giải thích các tối ưu hiệu năng trong file [`default`](default) (`client_max_body_size` và nén `gzip`) cùng quy trình kiểm tra và nạp lại cấu hình an toàn trên môi trường Production (**Zero-downtime reload**).

---

## 1. Xử lý lỗi `413 Request Entity Too Large` bằng `client_max_body_size`

### Nguyên nhân lỗi
Mặc định, Nginx chỉ cho phép phần thân (body) của mỗi HTTP request tối đa **`1MB`** (`client_max_body_size 1m`). Khi người dùng tải lên ảnh Avatar dung lượng `3MB`, Nginx chặn ngay từ cổng vào và trả về mã lỗi **`413 Request Entity Too Large`** trước khi request kịp chạm tới Backend.

### Giải pháp
Thêm chỉ thị sau vào block `server` (hoặc `http` trong `/etc/nginx/nginx.conf`, hoặc `location /api/upload` nếu chỉ muốn nới lỏng riêng route upload):

```nginx
client_max_body_size 10M;
```

- Cho phép kích thước payload lên tới **10MB** (đủ thoải mái cho ảnh Avatar 3MB mà vẫn chặn được các file quá khổ gây tốn băng thông/RAM).
- *(Lưu ý kèm theo: Nếu Backend phía sau như Spring Boot, Express hoặc PHP-FPM cũng có giới hạn upload riêng, cần cấu hình tương ứng ở Backend để đồng bộ.)*

---

## 2. Tối ưu tốc độ tải trang bằng nén Gzip

Bật Gzip giúp nén các tài nguyên dạng văn bản (HTML, CSS, JS, JSON...) trước khi truyền qua mạng xuống trình duyệt — thường giảm **60% – 80%** dung lượng truyền tải.

```nginx
gzip on;
gzip_vary on;
gzip_proxied any;
gzip_comp_level 6;
gzip_min_length 1024;
gzip_types
    text/plain
    text/css
    application/javascript
    text/javascript
    application/json
    application/xml
    image/svg+xml;
```

**Giải thích từng chỉ thị:**
- **`gzip on;`**: Bật tính năng nén Gzip. (Riêng MIME type **`text/html`** luôn được Nginx nén mặc định khi `gzip on;`, không cần liệt kê lại trong `gzip_types` để tránh cảnh báo `duplicate MIME type "text/html"`.)
- **`gzip_vary on;`**: Gửi kèm header `Vary: Accept-Encoding` để các proxy/CDN trung gian phân biệt bản nén và bản không nén.
- **`gzip_proxied any;`**: Cho phép nén cả dữ liệu nhận được từ máy chủ upstream (`localhost:3000`, `localhost:8080`) qua `proxy_pass`, vì mặc định Nginx bỏ qua một số response từ proxy.
- **`gzip_comp_level 6;`**: Mức nén từ `1` (nhanh nhất, nén ít) đến `9` (nén tối đa, tốn CPU nhất). Mức `5`–`6` là điểm cân bằng tối ưu nhất cho production.
- **`gzip_min_length 1024;`**: Chỉ nén các response có dung lượng từ `1KB` trở lên (file quá nhỏ sau khi nén thêm header Gzip có thể không tiết kiệm được gì).
- **`gzip_types ...;`**: Danh sách các định dạng văn bản được nén (CSS, JS, JSON, XML, SVG...). *Không nên nén file ảnh/video như `.jpg`, `.png`, `.mp4` vì chúng đã được nén sẵn.*

*(Có thể đặt block `gzip` này trong `/etc/nginx/nginx.conf` ở khối `http { ... }` để áp dụng cho toàn bộ các domain trên VPS, hoặc đặt trong từng khối `server { ... }` như file [`default`](default).)*

---

## 3. Câu hỏi bẫy: `systemctl restart nginx` vs `systemctl reload nginx` trên Production

### A. Lệnh nào phải gõ TRƯỚC TIÊN?
Trước khi áp dụng bất kỳ thay đổi nào trên production, **bắt buộc** phải kiểm tra lỗi cú pháp file cấu hình bằng lệnh:

```bash
sudo nginx -t
```

Nếu cú pháp hợp lệ, kết quả sẽ hiển thị:
```text
nginx: the configuration file /etc/nginx/nginx.conf syntax is ok
nginx: configuration file /etc/nginx/nginx.conf test is successful
```
Chỉ khi thấy 2 dòng này mới được phép nạp cấu hình mới. Nếu có lỗi cú pháp, sửa ngay trước khi reload/restart.

---

### B. Trên Production dùng `reload` hay `restart`?
**Bắt buộc dùng `sudo systemctl reload nginx`** (thường gộp an toàn thành `sudo nginx -t && sudo systemctl reload nginx`).

### C. Sự khác biệt chí mạng đối với khách hàng đang online

| Tiêu chí | `systemctl restart nginx` (NGUY HIỂM) | `systemctl reload nginx` (AN TOÀN — Zero-downtime) |
| :--- | :--- | :--- |
| **Cơ chế hoạt động** | Dừng (kill) toàn bộ tiến trình Nginx (Master + Workers) rồi khởi động lại từ đầu. | Gửi tín hiệu `SIGHUP` tới Master process. Master kiểm tra config mới, sinh ra **Worker mới** nhận kết nối mới, còn **Worker cũ** tiếp tục xử lý nốt request đang chạy rồi mới tự thoát êm ái (*graceful shutdown*). |
| **Trải nghiệm khách hàng online** | **Mất kết nối đột ngột (Connection Reset):** Khách đang thanh toán đơn hàng, đang upload ảnh hoặc đang tải trang sẽ gặp lỗi mạng/mất phiên ngay lập tức; hệ thống có khoảng downtime. | **Không gián đoạn (Zero-downtime):** Không một kết nối nào bị ngắt giữa chừng; request cũ hoàn thành bình thường, request mới dùng ngay cấu hình mới. |
| **Rủi ro khi file config bị lỗi cú pháp** | **Sập toàn bộ web:** Nginx tắt xong và không thể khởi động lại được do lỗi cú pháp $\rightarrow$ toàn hệ thống chết cho đến khi sửa xong. | **Web vẫn sống:** Nginx từ chối nạp cấu hình lỗi và tiếp tục chạy bằng cấu hình hợp lệ cũ trong RAM. |
