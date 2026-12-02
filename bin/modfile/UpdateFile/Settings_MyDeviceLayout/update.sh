#!/bin/bash
# ---------------------------------------------------------------------------
# Settings_MyDeviceLayout
#
# - Card "Tên thiết bị" + "Bộ nhớ" cao cố định 128dp, tên dài ellipsize 1 dòng.
# - Gap logo -> 2 card = 38px, gap 2 card -> card dưới = 38px (density 3x).
# - Thêm dòng OS version dưới "REDMI K90" trong banner.
# - Merge values-vi từ overlay BugOS.Multi.Settings.apk để không mất tiếng Việt
#   sau khi rebuild Settings.apk.
# ---------------------------------------------------------------------------
work_dir=$(pwd)
source "$work_dir/functions.sh"

MAIN="$work_dir/build/baserom/images"
MOD="$work_dir/bin/modfile/UpdateFile/Settings_MyDeviceLayout"
APKEDITOR_JAR="$work_dir/bin/apktool/apke.jar"
TMP="$work_dir/.settings_mydevice"

# Ưu tiên Settings chính trên system_ext; tránh chọn nhầm APK stub/overlay.
SETTINGS=$(find "$MAIN" -type f -path '*/system_ext/priv-app/Settings/Settings.apk' 2>/dev/null | head -n 1)
[ -z "$SETTINGS" ] && SETTINGS=$(find "$MAIN" -type f -path '*/product/priv-app/Settings/Settings.apk' 2>/dev/null | head -n 1)
[ -z "$SETTINGS" ] && SETTINGS=$(find "$MAIN" -type f -path '*/system/priv-app/Settings/Settings.apk' 2>/dev/null | head -n 1)
if [ -z "$SETTINGS" ] || [ ! -f "$SETTINGS" ]; then
    warn "Settings_MyDeviceLayout: không thấy Settings.apk trong images - bỏ qua"
    exit 0
fi
if [ ! -f "$APKEDITOR_JAR" ]; then
    warn "Settings_MyDeviceLayout: thiếu $APKEDITOR_JAR - bỏ qua"
    exit 0
fi
if ! command -v java >/dev/null 2>&1; then
    warn "Settings_MyDeviceLayout: thiếu java - bỏ qua"
    exit 0
fi

mods "Settings_MyDeviceLayout: patch ${SETTINGS#"$MAIN"/}"
rm -rf "$TMP"
mkdir -p "$TMP"

# Dùng decode mặc định giống Settings_ROMInformation. Trên CI, -t xml có thể
# chỉ trả root/ mà không có resources/ tùy APK/OS.
if ! java -jar "$APKEDITOR_JAR" d -f -i "$SETTINGS" -o "$TMP/settings" >/dev/null 2>&1; then
    warn "Settings_MyDeviceLayout: decode Settings.apk thất bại - giữ nguyên APK gốc"
    rm -rf "$TMP"
    exit 0
fi

if ! python3 "$MOD/patch.py" "$TMP/settings"; then
    warn "Settings_MyDeviceLayout: patch layout/smali thất bại - giữ nguyên APK gốc"
    debug "Cây decode:"
    find "$TMP/settings" -maxdepth 4 -type d 2>/dev/null | head -40
    debug "Layout tìm thấy:"
    find "$TMP/settings" -type f -name 'device_info_item_kashi.xml' 2>/dev/null | head -10
    rm -rf "$TMP"
    exit 0
fi

# Merge tiếng Việt từ overlay multi-language (nếu có). Overlay này do MultiLang
# tạo trong images/product/overlay; thiếu thì vẫn build nhưng UI có thể English.
OVERLAY=$(find "$MAIN/product/overlay" -maxdepth 1 -type f -name 'BugOS.Multi.Settings.apk' 2>/dev/null | head -n 1)
if [ -n "$OVERLAY" ] && [ -f "$OVERLAY" ]; then
    if java -jar "$APKEDITOR_JAR" d -f -i "$OVERLAY" -o "$TMP/overlay" >/dev/null 2>&1; then
        python3 "$MOD/patch.py" --merge-vi "$TMP/settings" "$TMP/overlay" || \
            warn "Settings_MyDeviceLayout: merge tiếng Việt thất bại - tiếp tục"
    else
        warn "Settings_MyDeviceLayout: decode overlay tiếng Việt thất bại - tiếp tục"
    fi
else
    warn "Settings_MyDeviceLayout: không thấy BugOS.Multi.Settings.apk - bỏ qua merge tiếng Việt"
fi

if ! java -jar "$APKEDITOR_JAR" b -f -i "$TMP/settings" -o "$TMP/Settings.apk" >/dev/null 2>&1 || [ ! -s "$TMP/Settings.apk" ]; then
    warn "Settings_MyDeviceLayout: build Settings.apk thất bại - giữ nguyên APK gốc"
    rm -rf "$TMP"
    exit 0
fi

cp -f "$TMP/Settings.apk" "$SETTINGS"
chmod 0644 "$SETTINGS" 2>/dev/null || true
rm -rf "$TMP"
mods "Settings_MyDeviceLayout: DONE - card 128dp, gap 38/38px, OS dưới banner"
