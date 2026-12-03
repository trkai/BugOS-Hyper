#!/bin/bash
# ---------------------------------------------------------------------------
# Cổng chặn version: chạy ngay sau khi bung ROM, TRƯỚC mọi bước mod.
#
# Mục đích: không bao giờ build ra một ROM "nửa vời" cho phiên bản Android mà
# mình chưa có đủ bộ patch. Ví dụ Android 17 khi chưa có A17/patch.sh thì
# framework.jar sẽ không được bypass verify chữ ký APK -> mọi APK mod bị từ chối
# nạp -> treo logo. Thà dừng sớm với thông báo rõ ràng.
#
# Đọc: bin/ddevice/{androidver,sdkLevel,rom_os}.txt
# Đọc: bin/ddevice/targets/android<VER>.env
# ---------------------------------------------------------------------------
work_dir=$(pwd)
source "$work_dir/functions.sh"

ANDROID_VER=$(cat "$work_dir/bin/ddevice/androidver.txt" 2>/dev/null | tr -d '\r\n ')
SDK_LEVEL=$(cat "$work_dir/bin/ddevice/sdkLevel.txt" 2>/dev/null | tr -d '\r\n ')
ROM_OS=$(cat "$work_dir/bin/ddevice/rom_os.txt" 2>/dev/null | tr -d '\r\n ')
REGION=$(cat "$work_dir/bin/ddevice/device_type.txt" 2>/dev/null | tr -d '\r\n ')

if [ -z "$ANDROID_VER" ]; then
    error "Không đọc được androidver.txt - không xác định được phiên bản Android. Dừng."
    exit 1
fi

# Chuẩn hoá "16.0" -> "16"
ANDROID_MAJOR="${ANDROID_VER%%.*}"

TARGET_ENV="$work_dir/bin/ddevice/targets/android${ANDROID_MAJOR}.env"

mods "Android $ANDROID_VER (SDK ${SDK_LEVEL:-?}) / $ROM_OS / ${REGION:-?}"

# ---------------------------------------------------------------------------
# CHỈ NHẬN ROM CHINA - lớp 2, đọc từ build.prop THẬT.
#
# Lớp 1 (getROM.sh) đoán region từ tên file; cách đó bị qua mặt nếu ai đổi tên
# zip. Ở đây đọc ro.miui.build.region trong build.prop của ROM đã bung - đó là
# sự thật, không phải suy đoán.
#
# Vì sao chặn Global: toàn bộ bộ mod de-China (gmsservices, MultiLang,
# Settings_GoogleShowUpCN, enhanchedkeyboard, Fonts, Framework_FixDelayPowerMenu,
# PRECHINAFIX, FEATURE_UNLOCK) giả định base là ROM China. Chạy trên base Global
# sẽ chép chồng GMS, sai vùng ngôn ngữ, và patch vào những anchor không tồn tại.
#
# Giá trị thường gặp: CN (China), GL (Global), EE (EEA), RU, IN, ID, TR, TW, JP.
# ---------------------------------------------------------------------------
# Region có thể nằm ở nhiều partition tuỳ ROM. Bản cũ CHỈ đọc
# system/system/build.prop, nên trên OS4 (prop nằm chỗ khác) nó luôn rơi vào
# nhánh "không có prop -> bỏ qua kiểm tra vùng": cổng chặn ROM Global thành vô
# dụng mà log chỉ WARN nhẹ. Log build thật 19/11 xác nhận đúng như vậy.
# Dùng mảng, không dùng chuỗi: đường dẫn build có thể chứa dấu cách.
REGION_PROPS=(
    "$work_dir/build/baserom/images/system/system/build.prop"
    "$work_dir/build/baserom/images/system_ext/etc/build.prop"
    "$work_dir/build/baserom/images/vendor/build.prop"
    "$work_dir/build/baserom/images/product/etc/build.prop"
    "$work_dir/build/baserom/images/odm/etc/build.prop"
)
ROM_REGION_REAL=""
REGION_SRC=""
for p in "${REGION_PROPS[@]}"; do
    [ -f "$p" ] || continue
    v=$(grep -m1 '^ro\.miui\.build\.region=' "$p" 2>/dev/null | cut -d= -f2 | tr -d '\r\n ')
    [ -z "$v" ] && v=$(grep -m1 '^ro\.miui\.region=' "$p" 2>/dev/null | cut -d= -f2 | tr -d '\r\n ')
    if [ -n "$v" ]; then
        ROM_REGION_REAL="$v"
        REGION_SRC="${p#$work_dir/build/baserom/images/}"
        break
    fi
done

# So sánh KHÔNG phân biệt hoa/thường: ROM China có bản ghi "CN", có bản ghi
# "cn" (MIUI 14 V14.0.27.0.TMRCNXM ghi 'cn' trong product/etc/build.prop).
# Trước đây so sánh thẳng với "CN" nên ROM China thật bị chặn.
if [ -n "$ROM_REGION_REAL" ]; then
    ROM_REGION_UC=$(printf '%s' "$ROM_REGION_REAL" | tr '[:lower:]' '[:upper:]')
    mods "Vùng ROM thực tế: $ROM_REGION_REAL ($REGION_SRC)"
    if [ "$ROM_REGION_UC" != "CN" ]; then
        error "ROM này là vùng '$ROM_REGION_REAL', KHÔNG phải China (CN)."
        error "Repo chỉ build ROM CHINA. Bộ mod de-China sẽ chạy sai trên base Global."
        error "Dừng build - không tạo ra ROM hỏng."
        exit 1
    fi
else
    # Base XPKCNXM KHÔNG khai báo ro.miui.region / ro.miui.build.region ở bất kỳ
    # build.prop nào (MultiLang/update.sh cũng ghi chú đúng như vậy). Đây là bình
    # thường, không phải lỗi - vùng thật được xác định từ tên ROM ngay dưới
    # (REGION=China -> MODS "Android 17 (SDK 37) / OS4 / China") và cổng chặn
    # Global nằm ở đó. Vì vậy chỉ log debug, không WARN, để không tạo cảnh báo
    # giả mỗi lần build.
    debug "ROM: không khai báo ro.miui.region trong build.prop - dùng vùng từ tên ROM (${REGION:-?})"
fi

# DEVICE_TYPE đoán từ tên file: nếu nó nói Global thì cũng dừng, vì hai lớp
# phải đồng ý với nhau.
if echo "$REGION" | grep -qiv '^china$' && [ -n "$REGION" ]; then
    error "Region nhận từ tên file là '$REGION' - chỉ nhận China. Dừng."
    exit 1
fi

if [ ! -f "$TARGET_ENV" ]; then
    error "Chưa hỗ trợ Android $ANDROID_VER."
    error "Không có file cấu hình: bin/ddevice/targets/android${ANDROID_MAJOR}.env"
    echo ""
    echo "  Các target đang có:"
    for f in "$work_dir"/bin/ddevice/targets/*.env; do
        [ -f "$f" ] || continue
        echo "    - $(basename "$f" .env)"
    done
    echo ""
    echo "  Muốn thêm Android $ANDROID_VER: tạo targets/android${ANDROID_MAJOR}.env,"
    echo "  bổ sung COREPATCH/A${ANDROID_MAJOR}/patch.sh"
    echo "  rồi build lại. Xem documentation/ANDROID17.md."
    exit 1
fi

# shellcheck disable=SC1090
source "$TARGET_ENV"

# TARGET_SDK có thể là MỘT giá trị hoặc danh sách cách nhau bằng dấu cách.
# Giữ dạng danh sách để sau này có nhánh chạy trên nhiều SDK (Android 12/12L từng
# là một ví dụ: 31 và 32). Hiện mỗi target chỉ dùng một giá trị.
if [ -n "$TARGET_SDK" ] && [ -n "$SDK_LEVEL" ]; then
    sdk_ok=0
    for _s in $TARGET_SDK; do
        [ "$_s" = "$SDK_LEVEL" ] && sdk_ok=1
    done
    if [ "$sdk_ok" -eq 0 ]; then
        error "SDK thực tế ($SDK_LEVEL) không nằm trong target cho phép ($TARGET_SDK)."
        error "Bộ patch (smali anchor) được viết cho SDK $TARGET_SDK; chạy trên SDK khác"
        error "sẽ trượt anchor hoặc tạo ROM không boot. Dừng."
        exit 1
    fi
fi

# TARGET_HYPEROS phải được kiểm tra thật, không chỉ khai báo trong .env.
# Trước đây biến này có trong targets/android17.env ("OS4 OS5 OS6") nhưng KHÔNG
# chỗ nào đọc -> OS5/OS6 lọt qua bước này và chỉ bị chặn muộn ở getROM.sh.
if [ -n "$TARGET_HYPEROS" ] && [ -n "$ROM_OS" ]; then
    hyper_ok=0
    for h in $TARGET_HYPEROS; do
        [ "$h" = "$ROM_OS" ] && hyper_ok=1
    done
    if [ "$hyper_ok" -eq 0 ]; then
        error "HyperOS '$ROM_OS' không nằm trong target hỗ trợ của Android $ANDROID_MAJOR."
        error "Target cho phép: $TARGET_HYPEROS"
        error "Dừng build."
        exit 1
    fi
fi

# Mọi file bắt buộc phải có
MISSING=""
for f in $REQUIRED_FILES; do
    [ -f "$work_dir/$f" ] || MISSING="$MISSING\n    - $f"
done

if [ -n "$MISSING" ]; then
    error "Thiếu file bắt buộc cho Android $ANDROID_VER:$MISSING"
    error "Dừng build để tránh tạo ra ROM không boot được."
    exit 1
fi

case "$TARGET_STATUS" in
    stable)
        mods "Target Android $ANDROID_VER: STABLE"
        ;;
    experimental)
        # Một dòng thay vì 5 dòng khung: cùng nội dung, log gọn hơn, và không
        # còn 4 dòng WARN trông như 4 lỗi khác nhau.
        warn "Target Android $ANDROID_VER: EXPERIMENTAL - nhánh CHƯA kiểm chứng trên ROM thật; test kỹ boot / Settings / thông báo"
        ;;
    *)
        warn "Target Android $ANDROID_VER: trạng thái '$TARGET_STATUS' (không rõ) - vẫn tiếp tục"
        ;;
esac

exit 0
