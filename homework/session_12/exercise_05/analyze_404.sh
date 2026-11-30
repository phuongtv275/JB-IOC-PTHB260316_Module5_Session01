#!/bin/bash
# Tìm Top 5 địa chỉ IP gây ra nhiều mã lỗi HTTP 404 nhất trong Nginx access.log
LOG_FILE="${1:-/var/log/nginx/access.log}"

grep '" 404 ' "$LOG_FILE" | awk '{print $1}' | sort | uniq -c | sort -nr | head -n 5
