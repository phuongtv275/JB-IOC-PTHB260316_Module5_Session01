# Bài tập 5: Phân tích Log Truy Cập Nâng Cao (Phân tích)

Tài liệu này trình bày pipeline câu lệnh Linux để tìm ra **Top 5 địa chỉ IP** gửi request dẫn tới mã lỗi HTTP `404` nhiều nhất từ `/var/log/nginx/access.log` (kèm file log mẫu [`access.log`](access.log) và script [`analyze_404.sh`](analyze_404.sh)).

---

## 1. Câu lệnh Pipeline hoàn chỉnh

```bash
grep '" 404 ' /var/log/nginx/access.log | awk '{print $1}' | sort | uniq -c | sort -nr | head -n 5
```

*(Nếu muốn lọc riêng các IP dò quét `.env` trả về `404`, có thể thay bước `grep` bằng: `grep -E '\.env.*" 404 ' /var/log/nginx/access.log`.)*

---

## 2. Mô tả tác dụng của từng lệnh trong chuỗi Pipeline

| Thứ tự | Câu lệnh | Tác dụng chi tiết |
| :--- | :--- | :--- |
| **1** | `grep '" 404 ' /var/log/nginx/access.log` | Lọc ra những dòng log có mã trạng thái HTTP là **`404`**. Dấu ngoặc kép và khoảng trắng (`" 404 `) bám ngay sau phần request (`"GET /.env HTTP/1.1" 404 ...`) giúp tránh bắt nhầm số `404` ở dung lượng byte phản hồi hoặc trong tên đường dẫn URL. |
| **2** | `awk '{print $1}'` | Tách mỗi dòng log theo khoảng trắng và trích xuất **cột đầu tiên (`$1`)**, chính là địa chỉ **IP của client** (ví dụ `192.168.1.15`, `10.0.0.5`). |
| **3** | `sort` | Sắp xếp danh sách các địa chỉ IP theo thứ tự bảng chữ cái để **gom các IP giống nhau đứng liền kề nhau** (điều kiện bắt buộc trước khi dùng `uniq`). |
| **4** | `uniq -c` | Gộp các dòng IP trùng lặp liên tiếp thành một dòng duy nhất và thêm số lần xuất hiện ở đầu dòng nhờ cờ `-c` (*count*). |
| **5** | `sort -nr` | Sắp xếp lại kết quả theo giá trị số (`-n`: *numeric*) và đảo ngược từ lớn đến nhỏ (`-r`: *reverse*) để các IP có số lỗi `404` cao nhất đứng đầu danh sách. |
| **6** | `head -n 5` | Chỉ giữ lại **5 dòng đầu tiên** — tương ứng với **Top 5 IP** gây nhiều lỗi `404` nhất. |

---

## 3. Minh họa luồng dữ liệu qua từng bước (với dữ liệu mẫu)

**Đầu vào ([`access.log`](access.log)):**
```text
192.168.1.15 - - [10/Oct/2023:13:55:36 +0000] "GET /.env HTTP/1.1" 404 153 "-" "Mozilla/5.0"
10.0.0.5 - - [10/Oct/2023:13:55:37 +0000] "GET /.env HTTP/1.1" 404 153 "-" "curl/7.68.0"
192.168.1.15 - - [10/Oct/2023:13:55:38 +0000] "GET /api/.env HTTP/1.1" 404 153 "-" "Mozilla/5.0"
172.16.0.2 - - [10/Oct/2023:13:56:01 +0000] "GET / HTTP/1.1" 200 1024 "-" "Mozilla/5.0"
```

1. **Sau `grep '" 404 '`:** loại bỏ dòng `200 OK` của `172.16.0.2`, còn 3 dòng lỗi `404`.
2. **Sau `awk '{print $1}'`:**
   ```text
   192.168.1.15
   10.0.0.5
   192.168.1.15
   ```
3. **Sau `sort | uniq -c | sort -nr | head -n 5`:**
   ```text
         2 192.168.1.15
         1 10.0.0.5
   ```

> **Gợi ý xử lý tiếp theo:** Sau khi phát hiện IP bot quét (ví dụ `192.168.1.15`), có thể chặn nhanh bằng UFW (`sudo ufw deny from 192.168.1.15`) hoặc tự động hóa bằng **Fail2Ban** với bộ lọc `nginx-botsearch`.
