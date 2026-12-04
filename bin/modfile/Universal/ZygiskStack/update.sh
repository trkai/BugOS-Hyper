#!/bin/bash
# SPDX-License-Identifier: GPL-3.0
# ---------------------------------------------------------------------------
# ZygiskStack - đóng gói sẵn 2 module root vào /system/etc/bugos/modules/
#
# VÌ SAO PHẢI LÀ "FILE TRONG ROM" CHỨ KHÔNG CÀI SẴN:
#   Vector là Zygisk module. Zygisk nạp nó bằng cách inject vào zygote lúc
#   boot, dưới sự điều khiển của root manager. Không có cách nào "nhét" một
#   Zygisk module vào partition để nó tự chạy - thiếu loader thì .so chỉ là
#   mã chết (xem báo cáo: zygisk_module_entry không bao giờ được gọi).
#
#   Nên ở đây chỉ chép FILE cài đặt vào ROM, kèm script cài 1 lần. Người dùng
#   chạy:
#       su -c sh /system/etc/bugos/modules/install.sh
#   rồi reboot. KernelSU sẽ mount module vào zygote ở lần boot sau.
#
# VÌ SAO KHÔNG TỰ CHẠY LÚC BOOT:
#   Cần ghi vào /data/adb/modules từ tiến trình do init spawn. FCMFix chạy
#   được vì chỉ setprop + cmd; ghi /data/adb cần domain khác (u:r:su:s0) và
#   sepolicy tương ứng. Chưa kiểm chứng trên máy thật nên KHÔNG đưa vào boot
#   script - thà bắt người dùng chạy 1 lệnh còn hơn treo máy.
# ---------------------------------------------------------------------------
work_dir=$(pwd)
source "$work_dir/functions.sh"

MAIN="$work_dir/build/baserom/images"
SRC="$work_dir/bin/modfile/Universal/ZygiskStack/files"
DST="$MAIN/system/system/etc/bugos/modules"

[ -d "$MAIN" ] || { warn "ZygiskStack: chưa có images - bỏ qua"; exit 0; }

for f in "$SRC"/NeoZygisk-*.zip "$SRC"/Vector-*.zip "$SRC"/HyperIsland-*.apk \
         "$SRC/install.sh" "$SRC/README.txt"; do
    [ -f "$f" ] || { error "ZygiskStack: thiếu $(basename "$f") - DỪNG"; exit 1; }
done

mkdir -p "$DST" || { error "ZygiskStack: không tạo được $DST"; exit 1; }

# 0644 / root:root là mặc định của fspatch.py cho file dưới /system/etc nên
# không cần thêm dòng fs_config. install.sh chạy bằng `sh <path>` (không cần
# bit +x) và quyền đọc là đủ.
install -m 0644 "$SRC"/NeoZygisk-*.zip "$DST"/ || { error "ZygiskStack: chép NeoZygisk lỗi"; exit 1; }
install -m 0644 "$SRC"/Vector-*.zip "$DST"/    || { error "ZygiskStack: chép Vector lỗi"; exit 1; }
install -m 0644 "$SRC/install.sh" "$DST"/install.sh || { error "ZygiskStack: chép install.sh lỗi"; exit 1; }
install -m 0644 "$SRC/README.txt" "$DST"/README.txt || { error "ZygiskStack: chép README lỗi"; exit 1; }

# Đếm lại cho chắc - thiếu file thì ROM vẫn boot nhưng người dùng mở README
# ra thấy trống, rất khó hiểu.
n_zip=$(find "$DST" -maxdepth 1 -name '*.zip' | wc -l | tr -d ' ')
[ "$n_zip" -eq 2 ] || { error "ZygiskStack: chỉ có $n_zip/2 zip trong $DST"; exit 1; }

# ---------------------------------------------------------------------------
# HyperIsland: app thường (io.github.hyperisland v2.5.2), đặt sẵn ở product/app
# để người dùng không phải cài tay.
#
# VÌ SAO product/app CHỨ KHÔNG PHẢI priv-app:
#   App không xin quyền privileged nào. Đặt vào priv-app thì PackageManager sẽ
#   đòi file privapp-permissions-*.xml cho mọi quyền signature|privileged mà
#   manifest khai; thiếu file đó là app bị chặn ngay lúc boot, không phải lỗi
#   lúc cài. product/app không có ràng buộc đó.
#
# KHÔNG cần ký lại: file giữ nguyên chữ ký của tác giả. Sửa APK là mất chữ ký
# và với app hệ thống thì nó vẫn nạp được, nhưng không có lý do gì phải sửa.
# ---------------------------------------------------------------------------
APP_SRC=$(ls "$SRC"/HyperIsland-*.apk 2>/dev/null | head -n 1)
APP_DIR="$MAIN/product/app/HyperIsland"
mkdir -p "$APP_DIR" || { error "ZygiskStack: không tạo được $APP_DIR"; exit 1; }
install -m 0644 "$APP_SRC" "$APP_DIR/HyperIsland.apk" \
    || { error "ZygiskStack: chép HyperIsland.apk lỗi"; exit 1; }

# Tên file phải khớp nội dung thật, nếu không lần sau đọc log sẽ tưởng nhầm
# bản cũ. Lấy tên từ chính file nguồn.
APP_VER=$(basename "$APP_SRC" .apk)

mods "ZygiskStack: đã đóng gói NeoZygisk + Vector vào /system/etc/bugos/modules"
mods "ZygiskStack: HyperIsland -> product/app/HyperIsland/HyperIsland.apk ($APP_VER)"
mods "ZygiskStack: cài bằng 'su -c sh /system/etc/bugos/modules/install.sh'"
