#!/bin/bash
# Chuỗi lệnh cài đặt Certbot, cấp phát SSL Let's Encrypt cho api.my-ecommerce.com
# và thiết lập tự động gia hạn (auto-renew) trên Ubuntu.

# ==============================================================================
# 1. Cài đặt Certbot và plugin tích hợp Nginx trên Ubuntu
# ==============================================================================
sudo apt update
sudo apt install -y certbot python3-certbot-nginx

# (Tùy chọn) Đảm bảo tường lửa UFW cho phép lưu lượng HTTP (80) & HTTPS (443)
# sudo ufw allow 'Nginx Full'

# ==============================================================================
# 2. Cấp phát chứng chỉ SSL và tự động cấu hình Nginx cho domain
# ==============================================================================
# Lưu ý: Trước khi chạy, đảm bảo DNS record A của api.my-ecommerce.com
# đã trỏ về IP public của VPS và Nginx đã có server_name api.my-ecommerce.com.
sudo certbot --nginx -d api.my-ecommerce.com

# Có thể thêm cờ không tương tác (non-interactive) nếu chạy tự động:
# sudo certbot --nginx -d api.my-ecommerce.com --non-interactive --agree-tos -m admin@my-ecommerce.com --redirect

# ==============================================================================
# 3. Kiểm tra cơ chế tự động gia hạn (Auto-Renew) mỗi 90 ngày
# ==============================================================================
# Trên Ubuntu, gói apt certbot tự động cài sẵn systemd timer (chạy 2 lần/ngày).
sudo systemctl status certbot.timer --no-pager
sudo systemctl list-timers | grep certbot

# Chạy thử quá trình gia hạn (không ghi đè chứng chỉ thật) để xác nhận hoạt động đúng
sudo certbot renew --dry-run

# ==============================================================================
# 4. Thiết lập Cronjob thủ công (trong trường hợp không dùng systemd timer)
# ==============================================================================
# Chạy `sudo crontab -e` và thêm dòng sau để kiểm tra gia hạn lúc 03:00 sáng mỗi ngày;
# chỉ reload Nginx khi chứng chỉ thực sự được cấp mới (--deploy-hook):
#
# 0 3 * * * /usr/bin/certbot renew --quiet --deploy-hook "systemctl reload nginx"
