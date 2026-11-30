# Bài tập 2: Tối ưu Timeout cho Proxy (Vận dụng cơ bản)

Tài liệu này trình bày cấu hình khắc phục lỗi `504 Gateway Time-out` tại [`api.example.com.conf`](api.example.com.conf) khi ứng dụng Spring Boot xử lý tác vụ export báo cáo mất khoảng 90 giây.

---

## 1. Nguyên nhân gây lỗi `504 Gateway Time-out`

- Theo mặc định, Nginx đặt giá trị `proxy_read_timeout` là **60 giây**.
- Khi client gọi `/api/export/`, Nginx chuyển request tới Spring Boot (`localhost:8080`). Do quá trình tạo báo cáo mất ~90 giây mới trả dữ liệu về, Nginx chờ quá 60 giây không nhận được phản hồi nên chủ động đóng kết nối tới upstream và trả về mã lỗi **`504 Gateway Time-out`**.
- Việc cấu hình timeout ngay trong block `location /api/export/` giúp chỉ nới lỏng thời gian chờ cho riêng endpoint export nặng, tránh ảnh hưởng tới các API thông thường khác.

---

## 2. Cấu hình Nginx sau khi cập nhật

```nginx
server {
    listen 80;
    server_name api.example.com;

    location /api/export/ {
        proxy_pass http://localhost:8080;

        # Cấu hình timeout cho endpoint export báo cáo (~90s)
        proxy_connect_timeout 60s;
        proxy_send_timeout 120s;
        proxy_read_timeout 120s;
    }
}
```

---

## 3. Ý nghĩa của các thông số timeout

| Chỉ thị | Giá trị | Mặc định | Ý nghĩa |
| :--- | :--- | :--- | :--- |
| **`proxy_read_timeout`** | `120s` | `60s` | **Chỉ thị chính xử lý lỗi 504.** Thời gian tối đa Nginx chờ đọc phản hồi từ Backend giữa **hai lần đọc liên tiếp** (không phải tổng thời gian truyền toàn bộ file). Đặt `120s` để dư dả cho tác vụ export mất ~90s. |
| **`proxy_send_timeout`** | `120s` | `60s` | Thời gian tối đa giữa **hai lần ghi liên tiếp** khi Nginx gửi request (header/body) sang Backend. Nếu quá thời gian này mà Backend không nhận thêm dữ liệu, kết nối sẽ bị đóng. |
| **`proxy_connect_timeout`** | `60s` | `60s` | Thời gian tối đa để Nginx thiết lập kết nối TCP ban đầu tới Backend (`localhost:8080`). Không cần tăng lên `120s` (tài liệu Nginx cũng khuyến cáo thông số này thường không vượt quá `75s`) vì Backend xử lý lâu sau khi đã kết nối thành công chứ không phải do kẹt bắt tay TCP. |

---

## 4. Kiểm tra và áp dụng cấu hình

```bash
sudo nginx -t && sudo systemctl reload nginx
```
