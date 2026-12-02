# Bài 2: Bật Radar cho Spring Boot (Actuator & Prometheus)

Tài liệu này trình bày cách bổ sung dependency vào [`build.gradle`](build.gradle), cấu hình [`application.yml`](application.yml) để mở endpoint Prometheus an toàn, và giải thích "bẫy" định dạng JSON vs Prometheus text format.

---

## 1. Cập nhật Dependency trong `build.gradle`

Trong dự án Spring Boot dùng Gradle, cần thêm **2 dependency** vào khối `dependencies`:

```groovy
dependencies {
    // 1. Spring Boot Actuator: cung cấp hạ tầng giám sát (health, metrics, ...)
    implementation 'org.springframework.boot:spring-boot-starter-actuator'

    // 2. Micrometer Prometheus Registry: chuyển metrics sang định dạng Prometheus text
    // và mở endpoint /actuator/prometheus
    runtimeOnly 'io.micrometer:micrometer-registry-prometheus'
}
```

> **Lưu ý:** Có thể dùng `runtimeOnly` (khuyến nghị vì chỉ cần lúc chạy để xuất metrics) hoặc `implementation` nếu mã nguồn có gọi trực tiếp các class của Prometheus registry. Phiên bản sẽ được Spring Boot Dependency Management tự động quản lý đồng bộ.

---

## 2. Giải thích "Bẫy": Thiếu `micrometer-registry-prometheus`

- Nếu **chỉ thêm** `spring-boot-starter-actuator` mà **quên** `io.micrometer:micrometer-registry-prometheus`:
  - Actuator chỉ cung cấp endpoint mặc định `/actuator/metrics` (và `/actuator/metrics/{tên_metric}`) trả về dữ liệu ở định dạng **JSON** (dành cho con người hoặc công cụ đọc JSON).
  - Endpoint `/actuator/prometheus` **sẽ không tồn tại** (hoặc trả `404`), và ứng dụng không thể xuất dữ liệu ở **Prometheus text exposition format** (`# HELP ...`, `# TYPE ...`, `jvm_memory_used_bytes{...}`).
  - Prometheus server không hiểu định dạng JSON của `/actuator/metrics`, dẫn đến không thể scrape dữ liệu.
- **Dependency còn thiếu:** `io.micrometer:micrometer-registry-prometheus` (Micrometer Prometheus Registry).

---

## 3. Cấu hình `application.yml` an toàn

File cấu hình hoàn chỉnh được lưu tại [`application.yml`](application.yml):

```yaml
spring:
  application:
    name: backend-service

management:
  endpoints:
    web:
      exposure:
        include: health,prometheus
        exclude: env,shutdown
  endpoint:
    prometheus:
      enabled: true
    env:
      enabled: false
    shutdown:
      enabled: false
  metrics:
    tags:
      application: ${spring.application.name}
```

### Ý nghĩa bảo mật của cấu hình trên:
1. **`include: health,prometheus`**: Thay vì dùng `'*'` (mở toàn bộ), ta chỉ cho phép expose 2 endpoint phục vụ kiểm tra sống/chết (`/actuator/health`) và thu thập metrics (`/actuator/prometheus`).
2. **`exclude: env,shutdown` & `enabled: false`**:
   - `/actuator/env`: có thể làm lộ biến môi trường, mật khẩu DB, API key nếu cấu hình sai.
   - `/actuator/shutdown`: cho phép tắt ứng dụng từ xa qua HTTP `POST`.
   - Việc tắt tường minh (`enabled: false`) và đưa vào `exclude` đảm bảo 2 endpoint này luôn bị khóa, kể cả khi về sau có người sửa `include`.
   - *(Lưu ý: từ Spring Boot 3.4+, thuộc tính `management.endpoint.<id>.enabled` được thay dần bằng `management.endpoint.<id>.access: none`, còn trên Spring Boot 2.x / 3.0–3.3 dùng `enabled: false`.)*

---

## 4. Kiểm tra kết quả sau khi chạy ứng dụng

1. **Build lại project Gradle:**
   ```bash
   ./gradlew clean build
   ```
2. **Kiểm tra endpoint Prometheus trả về chuẩn text:**
   ```bash
   curl http://localhost:8080/actuator/prometheus
   ```
   Kết quả hợp lệ phải ở dạng text Prometheus (không phải JSON), ví dụ:
   ```text
   # HELP jvm_memory_used_bytes The amount of used memory
   # TYPE jvm_memory_used_bytes gauge
   jvm_memory_used_bytes{application="backend-service",area="heap",...} 4.194304E7
   # HELP process_cpu_usage The "recent cpu usage" for the Java Virtual Machine process
   # TYPE process_cpu_usage gauge
   process_cpu_usage{application="backend-service"} 0.012345
   ```
3. **Kiểm tra các endpoint nguy hiểm đã bị đóng:**
   ```bash
   curl -i http://localhost:8080/actuator/env       # Trả về 404 Not Found
   curl -i -X POST http://localhost:8080/actuator/shutdown  # Trả về 404 Not Found
   ```
