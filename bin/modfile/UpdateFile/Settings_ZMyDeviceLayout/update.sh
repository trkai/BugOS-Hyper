#!/bin/bash
# ---------------------------------------------------------------------------
# Settings_ZMyDeviceLayout
#
# - Card "Tên thiết bị" + "Bộ nhớ" cao cố định 128dp, tên dài ellipsize 1 dòng.
# - Gap logo -> 2 card = 38px, gap 2 card -> card dưới = 38px (density 3x).
# - Thêm dòng OS version dưới "REDMI K90" trong banner.
# - Merge values-vi từ overlay BugOS.Multi.Settings.apk để không mất tiếng Việt
#   sau khi rebuild Settings.apk.
#
# RÀNG BUỘC THỨ TỰ - tên thư mục có chữ "Z" là CÓ CHỦ Ý.
#   dispatch_mods chạy các mod theo thứ tự đường dẫn (alphabet). Mod này sửa
#   res/layout/device_info_item_kashi.xml và storage_info_item_kashi.xml, mà
#   hai file đó do Settings_ROMInformation CHÉP vào APK từ bundle kashi/ của nó.
#   Nếu mod này chạy trước (tên cũ "Settings_MyDeviceLayout" đứng trước
#   "Settings_ROMInformation"), find_res() không thấy layout kashi -> patch.py
#   thoát -> update.sh chỉ warn rồi giữ APK gốc, và dòng OS version BIẾN MẤT
#   một cách im lặng (đúng lỗi đã gặp trên REDMI K90).
#   Đổi tên thư mục thì phải giữ nó đứng SAU Settings_ROMInformation.
# ---------------------------------------------------------------------------
work_dir=$(pwd)
source "$work_dir/functions.sh"

# Mod này chỉ đúng với HyperOS 4 (asset + anchor dựng cho OS4).
require_os OS4

MAIN="$work_dir/build/baserom/images"
MOD="$work_dir/bin/modfile/UpdateFile/Settings_ZMyDeviceLayout"
APKEDITOR_JAR="$work_dir/bin/apktool/apke.jar"
TMP="$work_dir/.settings_mydevice"

# Ưu tiên Settings chính trên system_ext; tránh chọn nhầm APK stub/overlay.
SETTINGS=$(find "$MAIN" -type f -path '*/system_ext/priv-app/Settings/Settings.apk' 2>/dev/null | head -n 1)
[ -z "$SETTINGS" ] && SETTINGS=$(find "$MAIN" -type f -path '*/product/priv-app/Settings/Settings.apk' 2>/dev/null | head -n 1)
[ -z "$SETTINGS" ] && SETTINGS=$(find "$MAIN" -type f -path '*/system/priv-app/Settings/Settings.apk' 2>/dev/null | head -n 1)
if [ -z "$SETTINGS" ] || [ ! -f "$SETTINGS" ]; then
    warn "Settings_ZMyDeviceLayout: không thấy Settings.apk trong images - bỏ qua"
    exit 0
fi
if [ ! -f "$APKEDITOR_JAR" ]; then
    warn "Settings_ZMyDeviceLayout: thiếu $APKEDITOR_JAR - bỏ qua"
    exit 0
fi
if ! command -v java >/dev/null 2>&1; then
    warn "Settings_ZMyDeviceLayout: thiếu java - bỏ qua"
    exit 0
fi
# Bắt lỗi "đổi tên thư mục mà quên sửa biến MOD": nếu thiếu, python3 sẽ chỉ in
# "can't open file ..." rồi script rơi vào nhánh warn chung, rất khó lần.
if [ ! -f "$MOD/patch.py" ]; then
    warn "Settings_ZMyDeviceLayout: không thấy $MOD/patch.py - kiểm tra biến MOD ở đầu file - giữ nguyên APK gốc"
    exit 0
fi

mods "Settings_ZMyDeviceLayout: patch ${SETTINGS#"$MAIN"/}"
rm -rf "$TMP"
mkdir -p "$TMP"

# Dùng decode mặc định giống Settings_ROMInformation. Trên CI, -t xml có thể
# chỉ trả root/ mà không có resources/ tùy APK/OS.
if ! java -jar "$APKEDITOR_JAR" d -f -i "$SETTINGS" -o "$TMP/settings" >/dev/null 2>&1; then
    warn "Settings_ZMyDeviceLayout: decode Settings.apk thất bại - giữ nguyên APK gốc"
    rm -rf "$TMP"
    exit 0
fi

# Layout kashi do Settings_ROMInformation chép vào. Thiếu nó thì patch.py thoát
# ngay từ find_res() và dòng OS version mất trong im lặng - nên chặn sớm và nói
# rõ nguyên nhân thay vì để rơi vào nhánh warn chung chung bên dưới.
if ! find "$TMP/settings" -type f -name 'device_info_item_kashi.xml' 2>/dev/null | grep -q .; then
    warn "Settings_ZMyDeviceLayout: chưa có device_info_item_kashi.xml -> Settings_ROMInformation phải chạy TRƯỚC (kiểm tra thứ tự thư mục và settings_coloros) - giữ nguyên APK gốc"
    rm -rf "$TMP"
    exit 0
fi

if ! python3 "$MOD/patch.py" "$TMP/settings"; then
    warn "Settings_ZMyDeviceLayout: patch layout/smali thất bại - giữ nguyên APK gốc"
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
            warn "Settings_ZMyDeviceLayout: merge tiếng Việt thất bại - tiếp tục"
    else
        warn "Settings_ZMyDeviceLayout: decode overlay tiếng Việt thất bại - tiếp tục"
    fi
else
    warn "Settings_ZMyDeviceLayout: không thấy BugOS.Multi.Settings.apk - bỏ qua merge tiếng Việt"
fi

if ! java -jar "$APKEDITOR_JAR" b -f -i "$TMP/settings" -o "$TMP/Settings.apk" >/dev/null 2>&1 || [ ! -s "$TMP/Settings.apk" ]; then
    warn "Settings_ZMyDeviceLayout: build Settings.apk thất bại - giữ nguyên APK gốc"
    rm -rf "$TMP"
    exit 0
fi

cp -f "$TMP/Settings.apk" "$SETTINGS"
chmod 0644 "$SETTINGS" 2>/dev/null || true
rm -rf "$TMP"
mods "Settings_ZMyDeviceLayout: DONE - card 128dp, gap 38/38px, OS dưới banner"
