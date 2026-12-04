#!/bin/bash
# ---------------------------------------------------------------------------
# LunarisDolby - Dolby Atmos port cho ROM OEM, đóng gói dạng system priv-app.
#
# Nguồn: Magisk module LunarisDolby v2.0 (@montfort_1607), payload:
#   /product/priv-app/LunarisDolby/LunarisDolby.apk
#   /product/etc/permissions/privapp-permissions-dolby.xml
#   /product/etc/sysconfig/hiddenapi-whitelist-dolby.xml
#   /vendor/etc/dolby/dax-default.xml
#
# Chỉ chép payload; KHÔNG chạy customize.sh/action.sh của Magisk (các hàm
# set_perm/ui_print không tồn tại trong build ROM).
# ---------------------------------------------------------------------------
work_dir=$(pwd)
source "$work_dir/functions.sh"

MAIN="$work_dir/build/baserom/images"
SRC="$work_dir/bin/modfile/Universal/LunarisDolby/payload"
APK="$SRC/system/product/priv-app/LunarisDolby/LunarisDolby.apk"

ENABLE=$(grep -m1 '^lunaris_dolby=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
if [ "$ENABLE" = "false" ]; then
    mods "LunarisDolby: tắt bởi lunaris_dolby=false"
    exit 0
fi

if [ ! -d "$MAIN" ]; then
    warn "LunarisDolby: không thấy build/baserom/images - bỏ qua"
    exit 0
fi
if [ ! -s "$APK" ]; then
    warn "LunarisDolby: thiếu payload APK - bỏ qua"
    exit 0
fi

mkdir -p "$MAIN/product/priv-app/LunarisDolby" \
         "$MAIN/product/etc/permissions" \
         "$MAIN/product/etc/sysconfig" \
         "$MAIN/vendor/etc/dolby"

cp -f "$APK" "$MAIN/product/priv-app/LunarisDolby/LunarisDolby.apk"
cp -f "$SRC/system/product/etc/permissions/privapp-permissions-dolby.xml" \
      "$MAIN/product/etc/permissions/"
cp -f "$SRC/system/product/etc/sysconfig/hiddenapi-whitelist-dolby.xml" \
      "$MAIN/product/etc/sysconfig/"
cp -f "$SRC/system/vendor/etc/dolby/dax-default.xml" \
      "$MAIN/vendor/etc/dolby/"

chmod 0755 "$MAIN/product/priv-app/LunarisDolby" \
           "$MAIN/product/etc/permissions" \
           "$MAIN/product/etc/sysconfig" \
           "$MAIN/vendor/etc/dolby"
chmod 0644 "$MAIN/product/priv-app/LunarisDolby/LunarisDolby.apk" \
           "$MAIN/product/etc/permissions/privapp-permissions-dolby.xml" \
           "$MAIN/product/etc/sysconfig/hiddenapi-whitelist-dolby.xml" \
           "$MAIN/vendor/etc/dolby/dax-default.xml"

mods "LunarisDolby: đã chèn Dolby Atmos vào product/priv-app + vendor/etc/dolby"
