# Bài tập 4: Tích hợp UFW và Docker (Vận dụng chuyên sâu)

Tài liệu này giải thích cách cấu hình port binding trong [`docker-compose.yml`](docker-compose.yml) để khóa cổng `8080` chỉ cho phép truy cập nội bộ (`127.0.0.1`), khắc phục tình trạng Docker tự mở cổng vượt qua tường lửa UFW.

---

## 1. Cấu hình `docker-compose.yml` mới

```yaml
version: '3'
services:
  backend:
    image: my-spring-boot-app:latest
    ports:
      - "127.0.0.1:8080:8080"
```

Thay đổi cốt lõi: đổi `"8080:8080"` thành **`"127.0.0.1:8080:8080"`**.

---

## 2. Cơ chế Docker vượt UFW và cách `127.0.0.1` ngăn chặn truy cập trái phép

### Vì sao `"8080:8080"` vẫn lộ ra Internet dù đã bật UFW?
1. **Bind trên mọi giao diện mạng (`0.0.0.0`):** Khi không chỉ định IP host, `"8080:8080"` tương đương `"0.0.0.0:8080:8080"`, tức là Docker mở cổng `8080` trên **tất cả** card mạng (bao gồm cả IP public như `eth0`).
2. **Docker can thiệp trực tiếp vào `iptables`:**
   - UFW mặc định chủ yếu quản lý các rule lọc gói tin đi vào máy chủ trên chain `INPUT` (ví dụ `ufw-user-input`).
   - Trong khi đó, Docker chèn rule `DNAT` ở bảng `nat` (`PREROUTING` -> `DOCKER`) để chuyển hướng traffic từ cổng `8080` thẳng vào IP nội bộ của container trên bridge network (`docker0`), đi qua chain **`FORWARD`** (nơi Docker đã thêm rule `ACCEPT` sẵn) thay vì đi vào `INPUT`. Do đó, các rule chặn cổng `8080` của UFW bị bỏ qua.

### Vì sao `"127.0.0.1:8080:8080"` giải quyết triệt để vấn đề?
1. **Chỉ lắng nghe trên Loopback (`127.0.0.1`):** Cú pháp `<HOST_IP>:<HOST_PORT>:<CONTAINER_PORT>` ép Docker chỉ bind cổng `8080` vào giao diện mạng ảo nội bộ `lo` (`127.0.0.1`), không mở trên card mạng public (`eth0`).
2. **Chặn đứng truy cập từ bên ngoài:** Rule `DNAT` trong `iptables` của Docker chỉ khớp khi gói tin có đích là `127.0.0.1:8080` (và `net.ipv4.conf.all.route_localnet` mặc định tắt trên Linux nên gói tin từ Internet không thể giả định tuyến vào `127.0.0.1`). Kết quả là mọi truy cập từ Internet tới `http://<Public-IP>:8080` đều bị từ chối hoàn toàn.
3. **Nginx trên cùng host vẫn proxy bình thường:** Nginx chạy trực tiếp trên máy chủ gửi request qua loopback (`proxy_pass http://127.0.0.1:8080;` hoặc `http://localhost:8080;`), nên vẫn kết nối ổn định tới Spring Boot trong container mà người ngoài chỉ đi qua duy nhất cổng `80`/`443` của Nginx.

```text
Internet ──[Public-IP:8080]──▶ BỊ CHẶN (Không bind trên card mạng ngoài + UFW deny)
Internet ──[Public-IP:80/443]──▶ Nginx ──[127.0.0.1:8080]──▶ Container Backend (:8080)
```

---

## 3. Lệnh áp dụng và kiểm tra xác minh

```bash
# 1. Tạo lại container với cấu hình port mapping mới
docker compose up -d

# 2. Kiểm tra socket đang lắng nghe (phải thấy 127.0.0.1:8080, KHÔNG phải 0.0.0.0:8080 hay *:8080)
ss -tulpn | grep 8080

# 3. Kiểm tra thực tế từ bên trong VPS (Thành công)
curl -I http://127.0.0.1:8080

# 4. Kiểm tra từ máy bên ngoài tới Public IP (Phải bị timeout hoặc Connection refused)
curl -I http://<VPS_PUBLIC_IP>:8080
```
