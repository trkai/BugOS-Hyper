#!/bin/bash
# ---------------------------------------------------------------------------
# gpsfix - ghi SUPL server vào /vendor/etc/gps.conf.
#
# Vì sao: base ROM không khai báo SUPL server. Trong gps.conf của annibale hai
# dòng SUPL_HOST / SUPL_PORT nằm trong phần comment ("# SUPL_HOST=supl.host.com
# or IP"), và Settings.Global assisted_gps_supl_host/port = null. Không có SUPL
# thì không có assistance data (A-GPS): máy chỉ bắt được vệ tinh thô, cold-start
# rất chậm và trong nhà gần như không có fix.
#
# Vì sao sửa ở vendor/etc/gps.conf mà không đặt Settings.Global:
#   - Settings.Global chỉ là giá trị runtime, mất khi wipe data và phải có script
#     chạy sau boot mới đặt lại.
#   - gps.conf nằm sẵn trong cây images/vendor/etc nên sửa lúc build là xong,
#     áp dụng cho mọi lần flash, không cần root/script thường trú.
#
# Bật/tắt và đổi server: config.env -> gps_supl_fix / gps_supl_host /
# gps_supl_port.
# ---------------------------------------------------------------------------
work_dir=$(pwd)
source "$work_dir/functions.sh"

MAIN="$work_dir/build/baserom/images"
GPS="$MAIN/vendor/etc/gps.conf"

ENABLE=$(grep -m1 '^gps_supl_fix=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
if [ "$ENABLE" = "false" ]; then
    mods "gpsfix: tắt bởi gps_supl_fix=false"
    exit 0
fi

HOST=$(grep -m1 '^gps_supl_host=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
PORT=$(grep -m1 '^gps_supl_port=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')

# Giá trị mặc định: chỉ dùng khi config.env thiếu hẳn key (ví dụ config cũ).
[ -n "$HOST" ] || HOST="supl.google.com"
[ -n "$PORT" ] || PORT="7276"

# Cổng phải là số hợp lệ. Sai kiểu này mà vẫn ghi thì modem nhận cấu hình rác,
# và triệu chứng sẽ là "GPS vẫn chậm" - rất khó lần ra nguyên nhân.
case "$PORT" in
    ''|*[!0-9]*)
        warn "gpsfix: gps_supl_port='$PORT' không phải số - bỏ qua"
        exit 0
        ;;
esac
if [ "$PORT" -lt 1 ] || [ "$PORT" -gt 65535 ]; then
    warn "gpsfix: gps_supl_port=$PORT ngoài khoảng 1..65535 - bỏ qua"
    exit 0
fi

if [ ! -d "$MAIN" ]; then
    warn "gpsfix: không thấy build/baserom/images - bỏ qua"
    exit 0
fi
if [ ! -s "$GPS" ]; then
    warn "gpsfix: không thấy vendor/etc/gps.conf - bỏ qua"
    exit 0
fi

TMP="$GPS.bugos.$$"
trap 'rm -f "$TMP"' EXIT

# Bỏ mọi dòng SUPL_HOST / SUPL_PORT đang hoạt động (kể cả MO_SUPL_*) và dòng
# marker của chính mod này, rồi mới ghi lại. Nhờ vậy chạy 2 lần vẫn ra 1 block:
# lần đầu ghi, lần sau xoá rồi ghi đè đúng chỗ.
#
# Dòng bắt đầu bằng '#' được in nguyên, chỉ trừ marker của mình - nếu không thì
# phần hướng dẫn "# SUPL_HOST=supl.host.com or IP" của Qualcomm cũng bị xoá.
#
# flush() giữ lại các dòng trống nằm GIỮA file nhưng bỏ hết dòng trống ở CUỐI.
# Không có nó thì mỗi lần build lại tích thêm một dòng trống trước block mới.
awk '
    function flush() { while (blank > 0) { print ""; blank-- } }

    /^[[:space:]]*#/ {
        if ($0 ~ /BugOS gpsfix/) next
        flush()
        print
        next
    }
    /^[[:space:]]*(MO_)?SUPL_(HOST|PORT)[[:space:]]*=/ { next }
    /^[[:space:]]*$/ { blank++; next }
    { flush(); print }
' "$GPS" > "$TMP" || { warn "gpsfix: lọc gps.conf thất bại - bỏ qua"; exit 0; }

{
    echo ""
    echo "# --- BugOS gpsfix: SUPL server (bin/modfile/Universal/gpsfix) ---"
    echo "SUPL_HOST=$HOST"
    echo "SUPL_PORT=$PORT"
} >> "$TMP"

# Ghi đè tại chỗ để giữ nguyên đường dẫn/inode quen thuộc của file hệ thống.
cat "$TMP" > "$GPS" || { warn "gpsfix: ghi gps.conf thất bại"; exit 0; }
chmod 0644 "$GPS"

mods "gpsfix: SUPL_HOST=$HOST SUPL_PORT=$PORT -> vendor/etc/gps.conf"
