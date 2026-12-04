#!/bin/bash
# SPDX-License-Identifier: GPL-3.0
# ---------------------------------------------------------------------------
# FEATURE_UNLOCK - mở khoá giới hạn + bỏ chặn trên OS4/A17.
#
# Tách khỏi PRECHINAFIX vì mục đích khác hẳn:
#   PRECHINAFIX  vá BỘ MÁY HỆ THỐNG (thông báo, telemetry, de-China)
#   FEATURE_UNLOCK vá TÍNH NĂNG NGƯỜI DÙNG (chụp màn hình, FPS, cửa sổ nổi,
#                Android/data, mua hàng theme/vault, SetupWizard)
#
# Cùng cơ chế: bảng patch method JSON (92 KB) sinh bằng gen_patches.py, áp lúc
# build bằng apply_patches.py, đóng gói bằng apk_dex_patch.py.
#
# 38 method / 22 file, đối chiếu từ diff smali giữa "chưa vá" và "đã vá" do
# TREE tool sinh trên base OS4 annibale:
#
#   ExternalStorageProvider.apk        3 method  mở Android/data + obb
#     isRestrictedPath                 -> return false
#     shouldBlockDirectoryFromTree     -> return false
#     shouldHideDocument               -> return false
#
#   PowerKeeper.apk                    5 method  bỏ giới hạn FPS/nhiệt
#     DisplayFrameSetting.setScreenEffect(II)V
#     DisplayFrameSetting.setScreenEffect(Ljava/lang/String;II)V
#     DisplayFrameSetting.setScreenEffectInternal  -> return-void
#     ThermalManager.displayControl    -> return-void
#     ThermalManager.getDisplayCtrlCode-> return 0
#
#   services.jar                       8 method  chụp màn hình + hộp thoại lỗi
#     DevicePolicyCacheImpl.isScreenCaptureAllowed     -> true
#     DevicePolicyManagerService.getScreenCaptureDisabled -> false
#     DevicePolicyManagerService.setScreenCaptureDisabled -> return-void
#     ActivityTaskManagerService.register/unregisterScreenCaptureObserver -> void
#     ActivityTaskManagerService$LocalService.showSystemReadyErrorDialogsIfNeeded -> void
#     WindowState.isSecureLocked       -> false
#     WindowState.setSecureLocked      -> return-void
#
#   miui-services.jar                  7 method
#     MiuiRefreshRatePolicy.shouldDisableAospCameraPolicy  -> true (bỏ 60Hz camera)
#     MiuiFreeFormStackDisplayStrategy.getMaxMiuiFreeFormStackCount -> 4 cửa sổ
#     WindowManagerServiceImpl.notAllowCaptureDisplay + lambda$notAllowCaptureDisplay$14
#     ActivityManagerServiceImpl.ensureDeviceProvisioned  -> ép quốc tế (bỏ SetupWizard)
#
#   miui-framework.jar                 4 method
#     ThemeReceiver.validateTheme      -> return-void (bỏ xác thực theme)
#     MiuiMultiWindowAdapter.getFreeformBlackList(+FromCloud) -> rỗng
#
#   MIUISecurityCenter.apk             3 method
#     InterceptPermissionFragment.g0   -> 0 (bỏ chặn 10 giây)
#     DeviceUtil.<clinit>              -> ép IS_INTERNATIONAL_BUILD
#     BatteryData.add
#
#   Provision.apk                      1 method  bật GMS
#     Utils.setGmsAppEnabledStateForCn -> ép IS_INTERNATIONAL_BUILD
#
# THỨ TỰ: chạy NGAY TRƯỚC patchpackage.sh (COREPATCH). COREPATCH ghi đè cả 4
# jar nên patch phải nằm sẵn trong bản nó đọc vào. Cũng phải SAU PRECHINAFIX để
# hai bộ patch cùng tồn tại trong một lần decompile.
#
# CẢNH BÁO CHỮ KÝ: mọi APK/jar sau khi vá đều sai chữ ký. Chỉ nạp được nhờ
# COREPATCH, nên COREPATCH bắt buộc phải chạy sau bước này.
# ---------------------------------------------------------------------------

work_dir=$(pwd)
[ -f "$work_dir/functions.sh" ] && source "$work_dir/functions.sh"

MAIN_FOLDER="$work_dir/build/baserom/images"
PDIR="$work_dir/bin/package/FEATURE_UNLOCK/patches"
TOOLS="$work_dir/bin/tools"

log_msg() {
    if type patch &>/dev/null; then patch "$1"
    elif type mods &>/dev/null; then mods "$1"
    elif type info &>/dev/null; then info "$1"
    else echo "[FEATURE_UNLOCK] $1"; fi
}
warn_msg() {
    if type warn &>/dev/null; then warn "$1"
    else echo "[FEATURE_UNLOCK][WARN] $1"; fi
}

[ -d "$MAIN_FOLDER" ] || { warn_msg "chưa có images - bỏ qua"; exit 0; }
[ -f "$TOOLS/apply_patches.py" ] || { warn_msg "thiếu apply_patches.py"; exit 1; }
[ -f "$TOOLS/apk_dex_patch.py" ] || { warn_msg "thiếu apk_dex_patch.py"; exit 1; }

BSMALI_JAR="$work_dir/bin/apktool/baksmaliv2.jar"
SMALI_JAR="$work_dir/bin/apktool/smaliv2.jar"
[ -f "$BSMALI_JAR" ] || { warn_msg "thiếu $BSMALI_JAR"; exit 1; }
[ -f "$SMALI_JAR" ]  || { warn_msg "thiếu $SMALI_JAR"; exit 1; }

command -v java >/dev/null || { warn_msg "không có java - bỏ qua"; exit 0; }
command -v python3 >/dev/null || { warn_msg "không có python3 - bỏ qua"; exit 0; }

# ---------------------------------------------------------------------------
# Thư mục tạm: mỗi APK/jar giải nén ra một .featunlock.XXXXXX (~90 MB).
#
# Bản cũ chỉ "rm -rf" trên các nhánh return, nên build bị ngắt (Ctrl-C, CI
# timeout, runner kill) là thư mục ở lại vĩnh viễn - đúng loại rác đã gặp với
# .prechina.* (5 thư mục x 90 MB nằm trong repo).
#
# Danh sách ghi ra FILE, không dùng biến shell: new_tmpdir được gọi trong
# "$(...)" - một subshell, gán biến ở đó không về được tiến trình cha.
# ---------------------------------------------------------------------------
TMPLIST="$work_dir/.featunlock.tmpdirs"

new_tmpdir() {
    local t
    t=$(mktemp -d "$work_dir/.featunlock.XXXXXX") || return 1
    printf '%s\n' "$t" >> "$TMPLIST"
    printf '%s\n' "$t"
}

clean_tmpdirs() {
    local t
    [ -f "$TMPLIST" ] || return 0
    while IFS= read -r t; do
        [ -n "$t" ] && [ -d "$t" ] && rm -rf "$t"
    done < "$TMPLIST"
    rm -f "$TMPLIST"
}

trap clean_tmpdirs EXIT
trap 'clean_tmpdirs; exit 130' INT
trap 'clean_tmpdirs; exit 143' TERM

# ---------------------------------------------------------------------------
# Lắp lại dex, tự xử lý class mà smali không ghi được.
#
# dexlib2 đôi khi không ghi nổi code_item của MỘT class. Đã gặp thật trên
# OS4.0.7.0: MiuiSystemUI/classes3.dex hỏng vì
#   platform/test/motion/compose/values/MotionTestValueKey
# (class test của Compose đi kèm APK). Hỏng một class là hỏng CẢ dex, nên toàn
# bộ patch của file đó mất sạch dù patch áp đúng - và build vẫn xanh.
#
# Cách xử lý: đọc tên class từ log, xoá file smali của nó rồi thử lại MỘT lần.
# Chỉ xoá khi class đó KHÔNG nằm trong bảng patch - mất patch còn tệ hơn hỏng.
# ---------------------------------------------------------------------------
# Xoá sẵn cây test của Compose khỏi cây smali.
#
# platform/test/motion/... là hạ tầng test lọt vào APK production của Xiaomi;
# smali không dựng lại được một số class trong đó nên CẢ dex hỏng, kéo theo
# toàn bộ bản vá của file. Bỏ cả cây một lần: nhanh hơn 6-40 vòng lặp và nhất
# quán hơn - bỏ nửa vời một thư viện test còn tệ hơn bỏ hẳn.
#
# Class nằm trong bảng patch thì giữ lại, đúng chốt an toàn như vòng lặp chính.
drop_test_tree() {
    local src="$1" pj="$2"
    local tree="$src/platform/test"
    local f rel n=0 kept=0

    [ -d "$tree" ] || return 0

    while IFS= read -r f; do
        [ -n "$f" ] || continue
        rel="${f#$src/}"
        if [ -f "$pj" ] && grep -qF "\"$rel\"" "$pj" 2>/dev/null; then
            kept=$((kept + 1))
            warn_msg "  giữ '$rel' - nằm trong bảng patch"
            continue
        fi
        if rm -f "$f"; then
            n=$((n + 1))
        fi
    done < <(find "$tree" -type f -name '*.smali' 2>/dev/null)

    if [ "$n" -gt 0 ]; then
        warn_msg "  xoá cây platform/test/ ($n file) - hạ tầng test, không chạy trên máy thật"
    fi
    # Chỉ dọn thư mục khi không còn file nào phải giữ.
    if [ "$kept" -eq 0 ]; then
        rm -rf "$tree" 2>/dev/null
    fi
    return 0
}

smali_with_retry() {
    local src="$1" out="$2" log="$3" pj="$4"
    # Trần 40, không phải 12: build 04/12/2026 bỏ 6 class trong 60 giây và vẫn
    # chưa hết họ platform/test/motion/... Mỗi vòng ~10 giây nên 40 vòng vẫn
    # rẻ hơn nhiều so với một build 40 phút chết ở vòng 13.
    local attempt=0 max=40 cls f bak stem inner ibase prev=""

    # Dọn cây test trước khi lắp lần đầu: nếu để vòng lặp tự nhặt thì mỗi class
    # tốn ~8 giây và có nguy cơ chạm trần.
    drop_test_tree "$src" "$pj"

    # VÒNG LẶP, không phải một lần thử.
    #
    # Trên OS4.0.7.0 không chỉ một class hỏng: platform/test/motion/... có cả
    # MotionTestValueKey, MotionTestValueKt, có thể còn nữa. Bản trước sửa một
    # class rồi lắp lại một lần, nên mỗi lần build chỉ đẩy được thêm một class
    # và lại hỏng - mỗi vòng tốn 40 phút.
    #
    # Mỗi vòng: đọc class trong thông điệp lỗi, xử lý, lắp lại. Tối đa 12 vòng
    # để không treo build nếu dex hỏng vì lý do khác.
    while :; do
        if java -jar "$SMALI_JAR" a --api 37 "$src" -o "$out" >"$log" 2>&1; then
            return 0
        fi

        attempt=$((attempt + 1))
        [ "$attempt" -le "$max" ] || {
            warn_msg "  đã thử $max lần vẫn hỏng - dừng"
            return 1
        }

        # Lỗi thường in descriptor "... method Lcom/foo/Bar; ...", nhưng có bản
        # in thẳng đường dẫn ".../com/foo/Bar.smali[12,4]". Đọc cả hai dạng.
        cls=$(grep -o 'method L[^;]*;' "$log" 2>/dev/null | head -n 1 | sed 's/^method L//; s/;$//')
        if [ -z "$cls" ]; then
            cls=$(grep -oE '[A-Za-z0-9_$@./:+-]+\.smali' "$log" 2>/dev/null | head -n 1 \
                | sed 's/\.smali$//' | sed "s#^$src/##")
        fi

        # Không đọc được tên class thì PHẢI nói ra. Trước đây chỗ này return 1
        # im lặng: build đỏ mà log không có một dòng nào giải thích vì sao.
        if [ -z "$cls" ]; then
            warn_msg "  không đọc được tên class từ lỗi smali - dừng"
            tail -n 5 "$log" 2>/dev/null | while IFS= read -r ln; do
                [ -n "$ln" ] && warn_msg "    $ln"
            done
            return 1
        fi

        f="$src/$cls.smali"
        [ -f "$f" ] || {
            warn_msg "  không thấy file smali của class lỗi: $cls"
            return 1
        }

        # Cùng một class lỗi lại ngay sau khi đã bỏ nó = file không xoá được
        # (read-only, hoặc rm hỏng). Không có chốt này thì vòng lặp quay đủ 12
        # lần, in 12 dòng giống nhau rồi mới bỏ cuộc.
        if [ "$cls" = "$prev" ]; then
            warn_msg "  không xoá được $cls - dừng"
            return 1
        fi
        prev="$cls"

        # Vòng đầu: thử bỏ DEBUG INFO (rẻ hơn về thiệt hại - giữ được class).
        # Lỗi ghi ở DexWriter.writeDebugAndCodeItems nên có lúc chỉ cần thế.
        # Không thử lại cách này ở các vòng sau: đã chứng minh không đủ, thử
        # nữa chỉ tốn 6 giây mỗi vòng.
        if [ "$attempt" -eq 1 ]; then
            # Backup ra NGOÀI cây smali: để trong cây thì file .dbg nằm cùng
            # thư mục, dễ bị công cụ khác quét nhầm và làm bẩn cây smali.
            bak="$log.dbg"
            cp -f "$f" "$bak" 2>/dev/null
            sed -i -E '/^[[:space:]]*\.(line|local|end local|restart local|param|end param|prologue|epilogue|source)([[:space:]]|$)/d' "$f"
            if java -jar "$SMALI_JAR" a --api 37 "$src" -o "$out" >"$log" 2>&1; then
                warn_msg "  bỏ debug info của $cls - lắp lại được, class vẫn giữ"
                rm -f "$bak"
                return 0
            fi
            [ -f "$bak" ] && mv -f "$bak" "$f" 2>/dev/null
        fi

        # Không bỏ class nằm trong bảng patch - mất patch còn tệ hơn hỏng dex.
        # grep -F: tên class có '$' (inner class) và '.' nên phải khớp nguyên văn,
        # không để grep hiểu là regex.
        if [ -f "$pj" ] && grep -qF "\"${cls}.smali\"" "$pj" 2>/dev/null; then
            warn_msg "  class lỗi '$cls' nằm trong bảng patch - không xoá, dừng"
            return 1
        fi

        # Inner class cũng phải kiểm tra: xoá class cha mà giữ Foo$Bar.smali thì
        # vòng sau assembler lại chết, còn nếu Foo$Bar có trong bảng patch thì
        # xoá nó là mất patch trong im lặng.
        stem="${f%.smali}"
        for inner in "$stem"\$*.smali; do
            [ -e "$inner" ] || continue
            ibase="${inner#$src/}"
            if [ -f "$pj" ] && grep -qF "\"$ibase\"" "$pj" 2>/dev/null; then
                warn_msg "  inner class '${ibase%.smali}' nằm trong bảng patch - không xoá, dừng"
                return 1
            fi
        done

        warn_msg "  bỏ class smali không ghi được: $cls"
        rm -f "$f"
        for inner in "$stem"\$*.smali; do
            [ -e "$inner" ] && rm -f "$inner"
        done
    done
}

# ---------------------------------------------------------------------------
# vá một APK/jar: unpack 1 lần, vá nhiều dex, repack 1 lần.
#
# apply_target <file> <ten-base> <dex_name> [...]
#   bảng patch tương ứng: patches/<ten-base>-<dex_name>.json
#
# Bỏ qua an toàn nếu ROM không có file đó (ví dụ bản Global không có Joyose).
# ---------------------------------------------------------------------------
apply_target() {
    local target="$1" base="$2"; shift 2
    local tname="${target##*/}"

    # Kiểm tra có ít nhất một bảng patch tồn tại, tránh unpack vô ích
    local d dexname pj any=0
    for d in "$@"; do
        dexname="${d%.dex}"
        [ -f "$PDIR/${base}-${dexname}.json" ] && any=1
    done
    [ "$any" -eq 1 ] || { warn_msg "$tname: không có bảng patch - bỏ qua"; return 0; }

    local tmp; tmp=$(new_tmpdir) || return 1

    if ! python3 "$TOOLS/apk_dex_patch.py" unpack "$target" "$tmp" >/dev/null 2>&1; then
        warn_msg "$tname: unpack thất bại - bỏ qua"
        rm -rf "$tmp"; return 1
    fi

    local applied=0
    for d in "$@"; do
        dexname="${d%.dex}"
        pj="$PDIR/${base}-${dexname}.json"
        [ -f "$pj" ] || continue
        [ -f "$tmp/dex/$d" ] || { warn_msg "$tname: không có $d"; continue; }

        java -jar "$BSMALI_JAR" d --api 37 "$tmp/dex/$d" -o "$tmp/sm/$dexname" >"$tmp/java.log" 2>&1 || {
            warn_msg "$tname/$d: baksmali lỗi"
            _jlog=$(head -n 3 "$tmp/java.log" 2>/dev/null | tr '\n' ' ' | cut -c1-300)
            [ -n "$_jlog" ] && warn_msg "  $_jlog"
            rm -rf "$tmp"; return 1; }

        python3 "$TOOLS/apply_patches.py" "$tmp/sm/$dexname" "$pj" || {
            warn_msg "$tname/$d: patch không áp được đủ - KHÔNG ghi đè"
            rm -rf "$tmp"; return 1; }

        smali_with_retry "$tmp/sm/$dexname" "$tmp/dex/$d" "$tmp/java.log" "$pj" || {
            warn_msg "$tname/$d: smali lại lỗi"
            _jlog=$(head -n 3 "$tmp/java.log" 2>/dev/null | tr '\n' ' ' | cut -c1-300)
            [ -n "$_jlog" ] && warn_msg "  $_jlog"
            rm -rf "$tmp"; return 1; }

        applied=$((applied + 1))
    done

    if [ "$applied" -eq 0 ]; then
        warn_msg "$tname: không vá được dex nào"
        rm -rf "$tmp"; return 0
    fi

    # đuôi giữ nguyên để apk_dex_patch ghi đúng tên entry
    local out="$tmp/out.${target##*.}"
    if ! python3 "$TOOLS/apk_dex_patch.py" repack "$target" "$tmp" "$out" >/dev/null 2>&1; then
        warn_msg "$tname: repack thất bại - giữ bản gốc"
        rm -rf "$tmp"; return 1
    fi
    mv -f "$out" "$target"
    log_msg "$tname: vá $applied dex"
    rm -rf "$tmp"
    return 0
}

log_msg "FEATURE_UNLOCK: bắt đầu (38 method / 22 file)"

find_first() { find "$MAIN_FOLDER" -type f -name "$1" 2>/dev/null | head -n1; }

# ==================== APK ====================
T=$(find_first "ExternalStorageProvider.apk")
# KHÔNG dùng `[ -n "$T" ] && apply_target ... || warn_msg`: nếu
# apply_target trả 1 (patch không đủ) thì nhánh || cũng chạy và in
# "ROM không có ExternalStorageProvider.apk" - sai hoàn toàn, file CÓ và đã được vá dở.
if [ -n "$T" ]; then
    apply_target "$T" ExternalStorageProvider classes.dex \
        || warn_msg "ExternalStorageProvider: patch không hoàn tất - giữ file gốc"
else
    warn_msg "ROM không có ExternalStorageProvider.apk"
fi

T=$(find_first "PowerKeeper.apk")
# KHÔNG dùng `[ -n "$T" ] && apply_target ... || warn_msg`: nếu
# apply_target trả 1 (patch không đủ) thì nhánh || cũng chạy và in
# "ROM không có PowerKeeper.apk" - sai hoàn toàn, file CÓ và đã được vá dở.
if [ -n "$T" ]; then
    apply_target "$T" PowerKeeper classes.dex \
        || warn_msg "PowerKeeper: patch không hoàn tất - giữ file gốc"
else
    warn_msg "ROM không có PowerKeeper.apk"
fi

T=$(find_first "MIUISecurityCenter.apk")
# KHÔNG dùng `[ -n "$T" ] && apply_target ... || warn_msg`: nếu
# apply_target trả 1 (patch không đủ) thì nhánh || cũng chạy và in
# "ROM không có MIUISecurityCenter.apk" - sai hoàn toàn, file CÓ và đã được vá dở.
if [ -n "$T" ]; then
    apply_target "$T" MIUISecurityCenter classes3.dex \
        || warn_msg "MIUISecurityCenter: patch không hoàn tất - giữ file gốc"
else
    warn_msg "ROM không có MIUISecurityCenter.apk"
fi

T=$(find_first "Provision.apk")
# KHÔNG dùng `[ -n "$T" ] && apply_target ... || warn_msg`: nếu
# apply_target trả 1 (patch không đủ) thì nhánh || cũng chạy và in
# "ROM không có Provision.apk" - sai hoàn toàn, file CÓ và đã được vá dở.
if [ -n "$T" ]; then
    apply_target "$T" Provision classes.dex \
        || warn_msg "Provision: patch không hoàn tất - giữ file gốc"
else
    warn_msg "ROM không có Provision.apk"
fi

# ==================== JAR ====================
T=$(find_first "miui-framework.jar")
if [ -n "$T" ]; then
    apply_target "$T" miui-framework classes.dex \
        || warn_msg "miui-framework: patch không hoàn tất - giữ file gốc"
else
    warn_msg "ROM không có miui-framework.jar"
fi

T=$(find_first "miui-services.jar")
if [ -n "$T" ]; then
    apply_target "$T" miui-services classes.dex \
        || warn_msg "miui-services: patch không hoàn tất - giữ file gốc"
else
    warn_msg "ROM không có miui-services.jar"
fi

T=$(find_first "services.jar")
# KHÔNG dùng `[ -n "$T" ] && apply_target ... || warn_msg`: nếu
# apply_target trả 1 (patch không đủ) thì nhánh || cũng chạy và in
# "ROM không có services.jar" - sai hoàn toàn, file CÓ và đã được vá dở.
if [ -n "$T" ]; then
    apply_target "$T" services classes2.dex classes4.dex \
        || warn_msg "services: patch không hoàn tất - giữ file gốc"
else
    warn_msg "ROM không có services.jar"
fi

log_msg "FEATURE_UNLOCK: xong (nhắc: file đã vá bị sai chữ ký, COREPATCH phải chạy sau)"
