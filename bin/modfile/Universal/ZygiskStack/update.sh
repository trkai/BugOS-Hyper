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

for f in "$SRC"/NeoZygisk-*.zip "$SRC"/Vector-*.zip "$SRC/install.sh" "$SRC/README.txt"; do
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

mods "ZygiskStack: đã đóng gói NeoZygisk + Vector vào /system/etc/bugos/modules"
mods "ZygiskStack: cài bằng 'su -c sh /system/etc/bugos/modules/install.sh'"
