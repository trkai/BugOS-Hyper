#!/system/bin/sh
# ---------------------------------------------------------------------------
# Cài ZygiskNext + AlwaysStrong + Vector ở lần boot đầu, đặt sẵn config
# Vector, rồi reboot MỘT
# lần để Zygisk nạp module.
#
# VÌ SAO PHẢI REBOOT: KernelSU nạp module ở post-fs-data, TRƯỚC khi zygote
# chạy. Module cài lúc máy đã boot xong thì chưa thể hoạt động - phải khởi
# động lại một lần. Không có cách nào tránh, trừ khi nhúng loader vào zygote
# (đã phân tích: vài tuần, rủi ro brick).
#
# VÌ SAO PHẢI QUA `su`: script này chạy ở domain u:r:shell:s0 (giống fcm-fix.sh,
# pattern đã kiểm chứng trên ROM này). shell KHÔNG ghi được /data/adb - cả
# /data/adb/modules lẫn /data/adb/lspd. Nên mọi thao tác ghi đều đi qua su.
#
# Mọi thứ ghi vào /data/local/tmp/bugos-zygisk.log để còn chẩn đoán được.
# ---------------------------------------------------------------------------
LOG=/data/local/tmp/bugos-zygisk.log
exec >>"$LOG" 2>&1
echo "=== $(date '+%F %T') bugos-zygisk ==="

MODDIR=/data/adb/modules
SRC=/system/etc/bugos/modules

# Đã cài đủ thì thôi. Chạy lại mỗi lần boot cũng không sao.
if [ -f "$MODDIR/zygisksu/module.prop" ] && [ -f "$MODDIR/tricky_store/module.prop" ] \
   && [ -f "$MODDIR/zygisk_vector/module.prop" ]; then
    echo "đã cài đủ 3 module, bỏ qua"
    exit 0
fi

# Chờ boot xong. KHÔNG dùng trigger `on property:sys.boot_completed=1` trong
# file .rc: trên ROM này trigger đó không chạy (xem ghi chú ở bugos-fcm.rc).
#
# 600 x 2s = 20 phút: lần boot đầu sau khi flash có thể rất lâu (dex2oat toàn
# bộ app). Bản trước để 150 (5 phút) - máy chậm là script bỏ cuộc, không cài
# gì, và người dùng phải chờ thêm một vòng boot nữa mới có tác dụng.
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 600 ]; do
    sleep 2
    i=$((i + 1))
done

SU=/system/bin/su
if [ ! -x "$SU" ]; then
    echo "không thấy $SU - máy chưa có root? dừng"
    exit 0
fi

KSUD=/data/adb/ksud
if [ ! -x "$KSUD" ]; then
    for c in /data/adb/ksu/bin/ksud /system/bin/ksud; do
        [ -x "$c" ] && KSUD="$c" && break
    done
fi
if [ ! -x "$KSUD" ]; then
    echo "không thấy ksud - dừng"
    exit 0
fi
echo "ksud: $KSUD"

# Thứ tự: bundle ZygiskNext+AlwaysStrong trước (nó cài 2 module con trong một
# lần gọi), rồi Vector. Vector là module tiêu thụ Zygisk nên phải đứng sau.
#
# Dùng bundle chứ KHÔNG dùng 2 zip con rời: alwaysstrong.zip abort ngay dòng 7
# nếu BOOTMODE != true, mà ksud không export biến đó. customize.sh của bundle
# tự set BOOTMODE/KSU/ARCH/API rồi mới gọi customize.sh của từng payload.
for z in "$SRC"/ZygiskNext*.zip "$SRC"/Vector-*.zip; do
    [ -f "$z" ] || continue
    echo "cài $(basename "$z")"
    "$SU" -c "$KSUD module install '$z'" || echo "  -> LỖI khi cài"
done

# Config Vector: để HyperIsland bật sẵn và đúng scope, khỏi phải mở app bật tay.
# Chép vào cả hai vị trí vì không chắc bản Vector này dùng /lspd hay /lspd/config.
if [ -f "$SRC/modules_config.db" ]; then
    "$SU" -c "mkdir -p /data/adb/lspd/config; cp -f '$SRC/modules_config.db' /data/adb/lspd/config/modules_config.db; cp -f '$SRC/modules_config.db' /data/adb/lspd/modules_config.db"
    echo "đã đặt config Vector (HyperIsland bật sẵn)"
fi

# Chỉ reboot khi đã cài ĐỦ. Thiếu thì để máy chạy, log nói rõ, người dùng cài tay.
ok=1
[ -f "$MODDIR/zygisksu/module.prop" ] || ok=0
[ -f "$MODDIR/tricky_store/module.prop" ] || ok=0
[ -f "$MODDIR/zygisk_vector/module.prop" ] || ok=0
if [ "$ok" -ne 1 ]; then
    echo "cài KHÔNG đủ - không reboot."
    echo "  thiếu: $(ls -d $MODDIR/zygisksu $MODDIR/tricky_store $MODDIR/zygisk_vector 2>/dev/null | wc -l)/3 module"
    echo "  cài tay: su -c sh $SRC/install.sh"
    exit 0
fi

# Auto-reboot: bật/tắt bằng file auto_reboot trong $SRC (sinh từ config.env).
if [ -f "$SRC/auto_reboot" ] && [ "$(cat "$SRC/auto_reboot" 2>/dev/null)" != "1" ]; then
    echo "auto_reboot=0 - người dùng tự khởi động lại"
    exit 0
fi

# Cờ chặn: chỉ reboot đúng một lần, không bao giờ thành vòng lặp.
if [ "$(getprop persist.sys.bugos.zygisk_reboot 2>/dev/null)" = "1" ]; then
    echo "đã reboot một lần rồi - không reboot nữa"
    exit 0
fi

echo "xong - reboot sau 5 giây để Zygisk nạp module"
setprop persist.sys.bugos.zygisk_reboot 1 2>/dev/null
sleep 5
"$SU" -c reboot
