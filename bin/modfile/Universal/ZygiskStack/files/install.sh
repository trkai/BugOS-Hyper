#!/system/bin/sh
# ---------------------------------------------------------------------------
# Cài 2 module root đã đóng gói sẵn trong ROM.
#
# Chạy MỘT lần bằng root, sau khi máy đã boot xong:
#     su -c sh /system/etc/bugos/modules/install.sh
#
# Rồi khởi động lại máy. Thứ tự bắt buộc:
#   1. NeoZygisk  -> cung cấp Zygisk (KernelSU/SukiSU không có sẵn)
#   2. Vector     -> framework hook, chạy TRÊN Zygisk
# Thiếu tầng 1 thì Vector cài xong cũng không hoạt động.
# ---------------------------------------------------------------------------
DIR="${0%/*}"
[ -d "$DIR" ] || DIR=/system/etc/bugos/modules

KSUD=/data/adb/ksud
if [ ! -x "$KSUD" ]; then
    for c in /data/adb/ksu/bin/ksud /system/bin/ksud /data/adb/modules/ksud/ksud; do
        [ -x "$c" ] && KSUD="$c" && break
    done
fi

if [ ! -x "$KSUD" ]; then
    echo "[X] Không tìm thấy ksud - máy chưa có KernelSU/SukiSU hoạt động?"
    exit 1
fi
echo "[i] ksud: $KSUD"

install_one() {
    zip="$1"
    [ -f "$zip" ] || { echo "[!] thiếu $(basename "$zip")"; return 1; }
    echo "[i] cài $(basename "$zip") ..."
    "$KSUD" module install "$zip" || { echo "[X] cài thất bại: $zip"; return 1; }
    return 0
}

rc=0
for z in "$DIR"/NeoZygisk-*.zip; do
    [ -f "$z" ] || continue
    install_one "$z" || rc=1
done
for z in "$DIR"/Vector-*.zip; do
    [ -f "$z" ] || continue
    install_one "$z" || rc=1
done

echo ""
if [ "$rc" -eq 0 ]; then
    echo "[OK] Đã cài xong. KHỞI ĐỘNG LẠI MÁY để Zygisk nạp module."
    echo "     Sau khi reboot: mở app Vector để bật HyperIsland, rồi cài HyperIsland APK."
else
    echo "[X] Có module cài lỗi - xem log phía trên."
fi
exit "$rc"
