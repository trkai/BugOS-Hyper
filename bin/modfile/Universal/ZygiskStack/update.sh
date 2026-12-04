#!/bin/bash
# SPDX-License-Identifier: GPL-3.0
# ---------------------------------------------------------------------------
# ZygiskStack - đóng gói sẵn ZygiskNext + AlwaysStrong + Vector + HyperIsland, tự cài ở lần
# boot đầu để "flash xong là dùng".
#
# VÌ SAO PHẢI LÀ FILE TRONG ROM + SCRIPT CÀI, KHÔNG PHẢI "NHÚNG THẲNG":
#   Vector là Zygisk module. Zygisk nạp nó bằng cách inject vào zygote lúc
#   boot, dưới sự điều khiển của root manager. Không có cách nào nhét một
#   Zygisk module vào partition để nó tự chạy - thiếu loader thì .so chỉ là mã
#   chết (libzygisk.so xuất zygisk_module_entry, không ai gọi thì vô nghĩa).
#
# VÌ SAO VẪN PHẢI REBOOT MỘT LẦN:
#   KernelSU nạp module ở post-fs-data, TRƯỚC zygote. Module cài lúc máy đã
#   boot xong chỉ có hiệu lực từ lần boot sau. Script tự reboot một lần (có cờ
#   chặn để không thành vòng lặp), trừ khi config.env đặt false.
# ---------------------------------------------------------------------------
work_dir=$(pwd)
source "$work_dir/functions.sh"

MAIN="$work_dir/build/baserom/images"
SYS="$MAIN/system/system"
SRC="$work_dir/bin/modfile/Universal/ZygiskStack/files"
DST="$SYS/etc/bugos/modules"
IMG_CONFIG="$MAIN/config/system_fs_config"

[ -d "$MAIN" ] || { warn "ZygiskStack: chưa có images - bỏ qua"; exit 0; }

for f in "$SRC"/ZygiskNext*.zip "$SRC"/Vector-*.zip "$SRC"/HyperIsland-*.apk \
         "$SRC/install.sh" "$SRC/README.txt" "$SRC/bugos-zygisk.sh" "$SRC/bugos-zygisk.rc"; do
    [ -f "$f" ] || { error "ZygiskStack: thiếu $(basename "$f") - DỪNG"; exit 1; }
done

mkdir -p "$DST" "$SYS/bin" "$SYS/etc/init" || { error "ZygiskStack: không tạo được thư mục đích"; exit 1; }

# 0644 / root:root là mặc định của fspatch.py cho file dưới /system/etc nên
# không cần thêm dòng fs_config. install.sh chạy bằng `sh <path>` (không cần
# bit +x) và quyền đọc là đủ.
install -m 0644 "$SRC"/ZygiskNext*.zip "$DST"/ || { error "ZygiskStack: chép bundle ZygiskNext lỗi"; exit 1; }
install -m 0644 "$SRC"/Vector-*.zip "$DST"/    || { error "ZygiskStack: chép Vector lỗi"; exit 1; }
install -m 0644 "$SRC/install.sh" "$DST"/install.sh || { error "ZygiskStack: chép install.sh lỗi"; exit 1; }
install -m 0644 "$SRC/README.txt" "$DST"/README.txt || { error "ZygiskStack: chép README lỗi"; exit 1; }

# Script chạy lúc boot + init service. fspatch.py ép .sh dưới /system/bin thành
# 0750 (quy ước ROM gốc) nên phải ghi fs_config để giữ 0755, giống FCMFix.
install -m 0755 "$SRC/bugos-zygisk.sh" "$SYS/bin/bugos-zygisk.sh" \
    || { error "ZygiskStack: chép script boot lỗi"; exit 1; }
install -m 0644 "$SRC/bugos-zygisk.rc" "$SYS/etc/init/bugos-zygisk.rc" \
    || { error "ZygiskStack: chép init service lỗi"; exit 1; }

# ---------------------------------------------------------------------------
# HyperIsland: app thường (io.github.hyperisland v3.3.5), đặt sẵn ở product/app.
#
# VÌ SAO product/app CHỨ KHÔNG PHẢI priv-app:
#   App không xin quyền privileged nào. Đặt vào priv-app thì PackageManager sẽ
#   đòi file privapp-permissions-*.xml cho mọi quyền signature|privileged mà
#   manifest khai; thiếu file đó là app bị chặn ngay lúc boot, không phải lỗi
#   lúc cài. product/app không có ràng buộc đó.
#
# KHÔNG cần ký lại: file giữ nguyên chữ ký của tác giả.
# ---------------------------------------------------------------------------
APP_SRC=$(ls "$SRC"/HyperIsland-*.apk 2>/dev/null | head -n 1)
APP_DIR="$MAIN/product/app/HyperIsland"
mkdir -p "$APP_DIR" || { error "ZygiskStack: không tạo được $APP_DIR"; exit 1; }
install -m 0644 "$APP_SRC" "$APP_DIR/HyperIsland.apk" \
    || { error "ZygiskStack: chép HyperIsland.apk lỗi"; exit 1; }
APP_VER=$(basename "$APP_SRC" .apk)

# ---------------------------------------------------------------------------
# Config Vector dựng sẵn: HyperIsland đã BẬT + đúng scope, để sau khi cài
# module là dùng được luôn, không phải mở app bật tay.
#
# Schema lấy nguyên văn từ chính daemon.apk của Vector v2.2 (chuỗi
# "CREATE TABLE IF NOT EXISTS modules/scope/configs" trong classes.dex).
#
# user_version để 0: SQLiteOpenHelper của Vector sẽ coi đây là DB mới và gọi
# onCreate (toàn CREATE ... IF NOT EXISTS) -> không chạy onUpgrade/onDowngrade,
# mà onDowngrade thì xoá sạch config. Dữ liệu mình chèn vào vẫn nguyên.
#
# apk_path phải khớp đường dẫn thật của app hệ thống, vì Vector so theo
# ApplicationInfo.sourceDir.
#
# DANH SÁCH SCOPE: đọc từ chính META-INF/xposed/scope.list trong APK, KHÔNG
# chép tay. Bản trước hardcode 5 package trong khi comment ghi "lấy đúng danh
# sách trong scope.list" - và nó lệch ngay khi HyperIsland lên 3.3.5: bản mới
# khai 9 package (thêm screenrecorder, screenshot, securitycenter, milink).
# Chép tay thì mỗi lần tác giả thêm scope là ROM lặng lẽ thiếu, và module chỉ
# hook được một nửa mà không ai biết vì sao.
# ---------------------------------------------------------------------------
python3 - "$DST/modules_config.db" "$APP_SRC" <<'PYEOF'
import sqlite3, sys, os, zipfile

db_path, apk = sys.argv[1], sys.argv[2]

# Đường dẫn TUYỆT ĐỐI bên trong máy Android, viết thẳng trong script.
# Không truyền qua argv: Git Bash trên Windows tự đổi "/product/..." thành
# "C:/Program Files/Git/product/..." (MSYS path conversion), và DB sinh ra sẽ
# trỏ sai chỗ. Trên CI Linux thì không bị, nhưng đừng phụ thuộc vào điều đó.
apk_path = "/product/app/HyperIsland/HyperIsland.apk"

if os.path.exists(db_path):
    os.remove(db_path)

con = sqlite3.connect(db_path)
cur = con.cursor()
cur.executescript("""
CREATE TABLE IF NOT EXISTS modules (
    mid integer PRIMARY KEY AUTOINCREMENT,
    module_pkg_name text NOT NULL UNIQUE,
    apk_path text NOT NULL,
    enabled BOOLEAN DEFAULT 0 CHECK (enabled IN (0, 1)),
    auto_include BOOLEAN DEFAULT 0 CHECK (auto_include IN (0, 1))
);
CREATE TABLE IF NOT EXISTS scope (
    mid integer,
    app_pkg_name text NOT NULL,
    user_id integer NOT NULL,
    PRIMARY KEY (mid, app_pkg_name, user_id),
    CONSTRAINT scope_module_constraint FOREIGN KEY (mid) REFERENCES modules (mid) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS configs (
    module_pkg_name text NOT NULL,
    user_id integer NOT NULL,
    `group` text NOT NULL,
    `key` text NOT NULL,
    data blob NOT NULL,
    PRIMARY KEY (module_pkg_name, user_id, `group`, `key`),
    CONSTRAINT config_module_constraint FOREIGN KEY (module_pkg_name) REFERENCES modules (module_pkg_name) ON DELETE CASCADE
);
""")

MOD_PKG = "io.github.hyperisland"
cur.execute(
    "INSERT OR REPLACE INTO modules (mid, module_pkg_name, apk_path, enabled, auto_include) "
    "VALUES (1, ?, ?, 1, 0)", (MOD_PKG, apk_path))

# Lấy đúng danh sách trong META-INF/xposed/scope.list của APK. Không có file
# đó thì dừng hẳn: thà build đỏ còn hơn ra ROM mà module chỉ hook được một nửa.
try:
    with zipfile.ZipFile(apk) as z:
        raw = z.read("META-INF/xposed/scope.list").decode("utf-8", "replace")
except (OSError, KeyError) as e:
    sys.exit("ZygiskStack: khong doc duoc scope.list trong %s (%s)" % (apk, e))

scopes = [ln.strip() for ln in raw.splitlines() if ln.strip() and not ln.startswith("#")]
if MOD_PKG not in scopes:
    scopes.append(MOD_PKG)
if "com.android.systemui" not in scopes:
    sys.exit("ZygiskStack: scope.list thieu com.android.systemui - HyperIsland khong hook duoc SystemUI")

for pkg in scopes:
    cur.execute("INSERT OR IGNORE INTO scope (mid, app_pkg_name, user_id) VALUES (1, ?, 0)", (pkg,))

con.commit()
con.close()
print("modules_config.db: 1 module enabled, %d scope (%s)" % (len(scopes), ", ".join(scopes)))
PYEOF

[ -s "$DST/modules_config.db" ] || { error "ZygiskStack: không tạo được modules_config.db"; exit 1; }

# Cờ auto-reboot, đọc bởi bugos-zygisk.sh lúc boot.
AR=$(grep -m1 '^zygisk_auto_reboot=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
[ "$AR" = "false" ] && AR=0 || AR=1
printf '%s\n' "$AR" > "$DST/auto_reboot"

# Cờ giữ bật "Độ chính xác của vị trí" sau mỗi lần boot.
LF=$(grep -m1 '^location_accuracy_force=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
[ "$LF" = "false" ] && LF=0 || LF=1
printf '%s\n' "$LF" > "$DST/location_force"

# ---------------------------------------------------------------------------
# fs_config: giữ 0755 cho script dưới /system/bin (fspatch.py mặc định ép 0750)
# ---------------------------------------------------------------------------
python3 - "$IMG_CONFIG" <<'PYEOF'
import sys, os
p = sys.argv[1]
rows = {
    "system/bin/bugos-zygisk.sh": "system/bin/bugos-zygisk.sh 0 2000 0755",
    "system/etc/init/bugos-zygisk.rc": "system/etc/init/bugos-zygisk.rc 0 0 0644",
}
out, seen = [], set()
if os.path.exists(p):
    with open(p, encoding="utf-8", errors="replace") as f:
        for line in f.read().splitlines():
            if not line.strip():
                continue
            key = line.split(" ")[0]
            if key in rows:
                if key in seen:
                    continue
                out.append(rows[key]); seen.add(key)
            else:
                out.append(line.rstrip())
for k, v in rows.items():
    if k not in seen:
        out.append(v)
tmp = p + ".bugos_tmp"
with open(tmp, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(out) + "\n")
os.replace(tmp, p)
PYEOF

n_zip=$(find "$DST" -maxdepth 1 -name '*.zip' | wc -l | tr -d ' ')
[ "$n_zip" -eq 2 ] || { error "ZygiskStack: chỉ có $n_zip/2 zip trong $DST"; exit 1; }

mods "ZygiskStack: ZygiskNext + AlwaysStrong + Vector -> /system/etc/bugos/modules"
mods "ZygiskStack: HyperIsland -> product/app/HyperIsland/HyperIsland.apk ($APP_VER)"
mods "ZygiskStack: tự cài ở lần boot đầu, auto_reboot=$AR, location_force=$LF"
