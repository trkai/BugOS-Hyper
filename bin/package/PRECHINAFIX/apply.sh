#!/bin/bash
# SPDX-License-Identifier: GPL-3.0
# ---------------------------------------------------------------------------
# PRECHINAFIX - vá 5 file hệ thống cho OS4/A17 từ bảng patch method.
#
# KHÔNG dùng prebuilt APK/jar (203 MB). Repo lưu bảng patch JSON (1.9 MB) và tự
# vá lúc build, để thấy rõ từng method bị sửa và diff được trong git.
#
# Bảng patch sinh bằng: bin/tools/gen_patches.py <old_tree> <new_tree> <out.json>
# Áp dụng bằng        : bin/tools/apply_patches.py <smali_tree> <patch.json>
# Đóng gói APK        : bin/tools/apk_dex_patch.py unpack/repack
#
# NỘI DUNG VÁ (đối chiếu bằng diff smali giữa bản gốc và bản đã vá trên base
# OS4.0.6.0.XPKCNXM / annibale / SDK 37):
#
#   MiuiSystemUI  classes2 + classes3   15 method
#     NotificationUtil.isEmptySummary              -> luôn false, không gộp summary
#     MiuiBaseNotifUtil.isGlobalInCallNotification -> false
#     MiuiBaseNotifUtil.shouldSuppressFold         -> false
#     NotificationSettingsManager (6 method + ctor + clinit)
#     MiuiNotifCoordinator$notifPromoter$1.shouldPromoteToTopLevel
#     CountLimitCoordinator/AlertCoordinator/FocusCoordinator (lambda)
#     VisualInterruptionDecisionProviderImplInjector.shouldPeek
#     NotificationStatImpl$onAppStateDailyEvent$1.run
#
#   PowerKeeper                          7 method
#     PadSleepModeController.applySleepConfig   -> return-void (tắt sleep mode)
#     PhoneSleepModeController.applySleepConfig -> return-void
#     PadSleepModeController.checkChineseUser   -> stub
#     Utils.isCloudControlAllowed / isDemoBuild /
#     isUserExperienceAndPrivacyAllowed         -> ép false (tắt upload log cloud)
#     CustomerPowerCheck.outputResultPassAndNone
#
#   Settings.apk                         13 method / 10 class mới + 5 class sửa
#     SettingsFeatures.isLocationNeeded / isPrivacyNeeded   -> luôn true
#     MiuiSettings.updateHeaderList                          -> hiện Google Settings
#     AgpsPreferenceController.getAvailabilityStatus         -> luôn AVAILABLE
#       Checkbox "Assisted GPS" của Xiaomi có sẵn trong location_settings.xml
#       (key assisted_gps) nhưng bị ẩn vì config_agps_enabled=false trong base.
#       Trả AVAILABLE để nó hiện lại trên trang Vị trí - đây là công tắc gốc của
#       Xiaomi, đọc/ghi Settings$Global assisted_gps_enabled, không phụ thuộc GMS.
#       Không sửa resource: preference đã có trong XML, chỉ bị controller báo ẩn.
#       ĐÃ KIỂM TRÊN MÁY (annibale, BugOS 1.1 / OS4.0.7.0.XPKCNXM, 2026-12-05):
#       vá classes3.dex của Settings.apk đang chạy rồi cài đè bằng pm install,
#       dòng "Sử dụng GPS được hỗ trợ" hiện ra trên trang Vị trí, gạt tắt/bật
#       ghi đúng 0/1 vào global assisted_gps_enabled, không crash.
#       Lưu ý khi test kiểu này: bản cài vào /data/app sẽ đè bản trong ROM ở mọi
#       lần flash sau, phải pm uninstall com.android.settings trước khi flash.
#     IconDisplayCustomizationSettings.setupShowNotificationIconCount
#                                                            -> thêm 3/4/5 icon
#     DeviceBasicInfoPresenter.initData / updateCameraInfo
#     ParseMiShopDataUtils.getItemTitle(Context,...)         -> THÊM MỚI
#     (ColorOS About phone, classes3 + classes12)
#     DeviceBasicInfoPresenter.getLineNum                    -> luôn 1 dòng
#     MiuiDeviceNameCard/MiuiMemoryCard.initView             -> dùng layout kashi
#     MiuiVersionCard.initView / setLogoBlur                 -> nền card mới
#     10 class mới: com.kashi.settings.view.* + com.android.settings.kashi.Utils
#
#   miui-services.jar                    166 method / 37 file
#     Ép IS_INTERNATIONAL_BUILD = true xuyên suốt ->
#       - NTP/DNS sang máy chủ quốc tế (NetworkTimeUpdateServiceImpl, AddressPool)
#       - tắt upload telemetry GNSS (GnssCollectDataImpl, GnssEventTrackingImpl)
#       - nới auto-start / broadcast / clipboard / jobs cho app nền
#       - GreezeManagerService (21 method), ProcessPolicy, ProcessSceneCleaner
#       - shortcut/phím cứng (MiuiShortcutTriggerHelper, MiuiSingleKeyRule...)
#     PackageManagerServiceImpl: verifyIsolationViolation + canBeUpdate -> return-void
#       (chuyển từ NOTIFICATION_FIX sang khi bỏ module đó).
#
#   miui-framework.jar                   14 method + 9 class mới
#     ActivityThreadImpl (7 method), AppOpsManagerInjector, NearbyUtils,
#     MultiLangHelper, SymlinkUtils, + 9 class eu.xiaomi.util.Translator
#     (bộ dịch máy của Xiaomi, thêm mới chứ không sửa).
#
# RÀNG BUỘC THỨ TỰ (xem build.sh):
#   PRECHINAFIX -> insupdate.sh -> patchpackage.sh
#   COREPATCH trong patchpackage.sh GHI ĐÈ 2 jar, nên nó phải vá TRÊN bản đã áp
#   patch này. Settings phải vá trước Settings_ROMInformation để branding chồng
#   lên sau.
#
# CẢNH BÁO: 5 file sau khi vá SAI CHỮ KÝ. Chỉ nạp được nhờ COREPATCH.
# ---------------------------------------------------------------------------

work_dir=$(pwd)
[ -f "$work_dir/functions.sh" ] && source "$work_dir/functions.sh"

MAIN_FOLDER="$work_dir/build/baserom/images"
PDIR="$work_dir/bin/package/PRECHINAFIX/patches"
TOOLS="$work_dir/bin/tools"

# ---------------------------------------------------------------------------
# Thư mục tạm: mỗi APK/jar giải nén ra một .prechina.XXXXXX (~90 MB).
#
# Bản cũ chỉ "rm -rf" trên nhánh lỗi. Build bị ngắt (Ctrl-C, CI timeout, runner
# kill) hoặc exit giữa vòng lặp thì thư mục ở lại vĩnh viễn - đã gặp thật: 5
# thư mục x 90 MB = 450 MB rác nằm trong repo.
#
# Danh sách ghi ra FILE, không dùng biến shell: new_tmpdir được gọi trong
# "$(...)" - một subshell, gán biến ở đó không về được tiến trình cha.
# ---------------------------------------------------------------------------
TMPLIST="$work_dir/.prechina.tmpdirs"

new_tmpdir() {
    local t
    t=$(mktemp -d "$work_dir/.prechina.XXXXXX") || return 1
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

log_msg() {
    if type patch &>/dev/null; then patch "$1"
    elif type mods &>/dev/null; then mods "$1"
    elif type info &>/dev/null; then info "$1"
    else echo "[PRECHINAFIX] $1"; fi
}
warn_msg() {
    if type warn &>/dev/null; then warn "$1"
    else echo "[PRECHINAFIX][WARN] $1"; fi
}

[ -d "$MAIN_FOLDER" ] || { warn_msg "chưa có images - bỏ qua"; exit 0; }
[ -f "$TOOLS/apply_patches.py" ]  || { warn_msg "thiếu $TOOLS/apply_patches.py"; exit 1; }
[ -f "$TOOLS/apk_dex_patch.py" ]  || { warn_msg "thiếu $TOOLS/apk_dex_patch.py"; exit 1; }

BSMALI_JAR="$work_dir/bin/apktool/baksmaliv2.jar"
SMALI_JAR="$work_dir/bin/apktool/smaliv2.jar"
[ -f "$BSMALI_JAR" ] || { warn_msg "thiếu $BSMALI_JAR"; exit 1; }
[ -f "$SMALI_JAR" ]  || { warn_msg "thiếu $SMALI_JAR"; exit 1; }

command -v java >/dev/null || { warn_msg "không có java - bỏ qua"; exit 0; }
command -v python3 >/dev/null || { warn_msg "không có python3 - bỏ qua"; exit 0; }

# Đếm số file THẬT SỰ được ghi đè. Trước đây dòng cuối in cứng "5 file", nên
# khi MiuiSystemUI hỏng (smali lại lỗi trên OS4.0.7.0) log vẫn nói 5 trong khi
# chỉ 4 file được vá - người đọc tưởng mọi thứ đều ổn.
VAFILE=0

# Đếm số mục KHÔNG vá được. build.sh gọi script này mà không xem exit code,
# nên nếu chỉ dựa vào log thì một mục hỏng vẫn ra ROM xanh - chỉ khác ở con số
# VAFILE thấp hơn, rất dễ đọc lướt qua. Dòng cuối vì thế phải nói thẳng.
VAFAIL=0

# Đếm số bảng patch trỏ vào thành viên KHÔNG còn tồn tại trên base đang build.
# Khác hẳn VAFAIL: VAFAIL là "không vá được", còn cái này là "vá được nhưng vá
# SAI" - apply_patches.py thấy đúng tên + chữ ký method nên báo thành công, ghi
# thân hàm của base cũ vào, và chỉ lúc máy chạy mới nổ:
#
#   java.lang.NoSuchMethodError: No direct method
#     <init>(Lcom/miui/server/greeze/GreezeManagerService;ILjava/lang/String;Ljava/lang/String;)V
#     in class Lcom/miui/server/greeze/GreezeManagerService$11;
#       at ...GreezeManagerService.thawUid(GreezeManagerService.java:760)
#
# system_server chết -> máy tự reboot vài phút một lần (build #165, base
# OS4.0.7.0). Loại hỏng này KHÔNG được phép ra ROM, nên nó là lỗi cứng: script
# thoát khác 0 và build.sh dừng.
REFBROKEN=0

# ---------------------------------------------------------------------------
# Chế độ ĐA THIẾT BỊ (prechinafix_prune).
#
# Bảng patch sinh từ MỘT base (OS4.0.6.0 / annibale). Build cho máy khác hoặc
# bản ROM khác thì tên lớp, số hiệu lớp ẩn danh và cả danh sách method đều lệch.
# Bản cũ coi mọi lệch là lỗi cứng -> build đỏ, dù 90% bảng vẫn dùng được.
#
# Nay: thẩm định TỪNG method. Method nào không chứng minh được là an toàn thì
# bị loại khỏi bảng và giữ nguyên code gốc của ROM; phần còn lại vẫn vá. Loại
# một method KHÔNG THỂ gây NoSuchMethodError (vì không thay thân hàm), nên đây
# là thoái hoá an toàn về ROM gốc - khác hẳn "vá nửa vời".
#
# Chốt an toàn thứ hai: nếu một file khớp dưới MINMATCH% thì bỏ TOÀN BỘ file.
# Trộn thân hàm của hai base khác nhau trong cùng một lớp còn khó lần hơn là
# không vá gì - và người dùng vẫn nhận được ROM boot được.
# ---------------------------------------------------------------------------
PRUNE=$(grep -m1 '^prechinafix_prune=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
[ -z "$PRUNE" ] && PRUNE=true
MINMATCH=$(grep -m1 '^prechinafix_min_match=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
case "$MINMATCH" in ''|*[!0-9]*) MINMATCH=85 ;; esac

# Thống kê cho dòng tổng kết: áp được / giữ nguyên bản gốc / bỏ cả file.
VAKEEP=0
VADROP=0
VASKIP=0
VAHEAL=0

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
# ---------------------------------------------------------------------------
# Cổng chặn: bảng patch có trỏ vào thành viên không còn tồn tại không?
#
# VÌ SAO PHẢI KIỂM TRƯỚC KHI VÁ: bảng patch sinh từ base cũ. apply_patches.py
# chỉ so tên + chữ ký method, nên khi base mới đánh số lại lớp ẩn danh
# (GreezeManagerService$11 -> $12) hay đổi accessor -$$Nest$m..., nó vẫn báo
# "vá xong". Thân hàm cũ được ghi vào, build xanh, ROM ra vẫn boot - rồi
# system_server chết ở lần đầu chạm vào đúng method đó. Không có cách nào phát
# hiện sau khi đã smali lại, vì lúc đó cây đã mang thân hàm mới.
#
# verify_refs <cây smali> <bảng json> <nhãn>
#   trả 0 = sạch (hoặc không kết luận được), 1 = có tham chiếu hỏng
# ---------------------------------------------------------------------------
verify_refs() {
    local tree="$1" pj="$2" label="$3" out rc

    [ -f "$TOOLS/verify_patch_refs.py" ] || return 0

    out=$(python3 "$TOOLS/verify_patch_refs.py" "$tree" --patch-file "$pj" 2>&1)
    rc=$?
    case "$rc" in
        0) return 0 ;;
        2)
            # Không phân giải được gì: bảng chỉ trỏ ra ngoài cây, hoặc verifier
            # hỏng. Không đủ căn cứ để chặn build.
            warn_msg "$label: không kiểm được tham chiếu - bỏ qua cổng chặn"
            return 0 ;;
    esac

    # Chỉ in khối THIEU, bỏ dòng tổng kết để log không nhiễu.
    warn_msg "$label: BẢNG PATCH TRỎ VÀO THÀNH VIÊN KHÔNG TỒN TẠI"
    printf '%s\n' "$out" | sed -n '/^THIEU /,/^$/p' | sed '/^$/d' \
        | while IFS= read -r l; do warn_msg "  $l"; done
    return 1
}

# ---------------------------------------------------------------------------
# Chọn bảng patch để áp cho base ĐANG build.
#
# prepare_table <cây smali> <bảng gốc> <nhãn> <đường dẫn bảng đã lọc>
#   trả 0 -> dùng $TABLE_USE (bảng gốc nếu khớp hết, bảng đã lọc nếu có loại)
#   trả 1 -> bỏ TOÀN BỘ file này (bảng không thuộc base này)
#
# Ba nhánh, theo thứ tự:
#   1. prechinafix_prune=false  -> hành vi cũ: cổng chặn cứng, hỏng là chết.
#   2. prune bật                -> loại method không chứng minh được, vá phần còn.
#   3. verifier không chạy được -> dùng nguyên bảng (không có căn cứ để loại).
# ---------------------------------------------------------------------------
TABLE_USE=""
prepare_table() {
    local tree="$1" pj="$2" label="$3" outp="$4"
    local out rc line total kept dropped pct nheal

    TABLE_USE=""

    if [ "$PRUNE" != "true" ] || [ ! -f "$TOOLS/verify_patch_refs.py" ]; then
        verify_refs "$tree" "$pj" "$label" || { REFBROKEN=$((REFBROKEN + 1)); return 1; }
        TABLE_USE="$pj"
        return 0
    fi

    out=$(python3 "$TOOLS/verify_patch_refs.py" "$tree" --patch-file "$pj" --prune "$outp" 2>&1)
    rc=$?
    if [ "$rc" -ne 0 ] || [ ! -s "$outp" ]; then
        warn_msg "$label: không lọc được bảng patch - dùng nguyên bảng"
        TABLE_USE="$pj"
        return 0
    fi

    line=$(printf '%s\n' "$out" | grep -m1 '^\[prune\]')
    total=$(printf '%s' "$line" | sed -n 's/.*total=\([0-9]*\).*/\1/p')
    kept=$(printf '%s' "$line" | sed -n 's/.*kept=\([0-9]*\).*/\1/p')
    dropped=$(printf '%s' "$line" | sed -n 's/.*dropped=\([0-9]*\).*/\1/p')
    case "$total" in ''|*[!0-9]*) total=0 ;; esac
    case "$kept" in ''|*[!0-9]*) kept=0 ;; esac
    case "$dropped" in ''|*[!0-9]*) dropped=0 ;; esac

    # Không có method nào trong bảng (file chỉ gồm "_newfile") - dùng nguyên.
    if [ "$total" -eq 0 ]; then
        TABLE_USE="$pj"
        return 0
    fi

    if [ "$kept" -eq 0 ]; then
        warn_msg "$label: bảng patch KHÔNG khớp base này (0/$total) - bỏ toàn bộ file"
        VASKIP=$((VASKIP + 1))
        return 1
    fi

    pct=$((kept * 100 / total))
    if [ "$pct" -lt "$MINMATCH" ]; then
        warn_msg "$label: bảng patch chỉ khớp $kept/$total (${pct}% < ${MINMATCH}%) - bỏ toàn bộ file"
        warn_msg "  Thà không vá còn hơn trộn thân hàm của hai base khác nhau trong một lớp."
        VASKIP=$((VASKIP + 1))
        return 1
    fi

    if [ "$dropped" -gt 0 ]; then
        warn_msg "$label: giữ $kept/$total method, bỏ $dropped (giữ nguyên bản gốc của ROM)"
        printf '%s\n' "$out" | grep '^BỎ ' | head -n 25 | while IFS= read -r l; do
            warn_msg "    ${l#BỎ     }"
        done
        [ "$dropped" -gt 25 ] && warn_msg "    ... và $((dropped - 25)) method nữa"
        VADROP=$((VADROP + dropped))
    fi

    # Lớp ẩn danh bị đánh số lại đã được tự sửa theo EnclosingMethod - method
    # vẫn vá được, chỉ là thân hàm trỏ sang đúng số của base này.
    nheal=$(printf '%s\n' "$out" | grep -c '^HEAL ')
    case "$nheal" in ''|*[!0-9]*) nheal=0 ;; esac
    if [ "$nheal" -gt 0 ]; then
        warn_msg "$label: tự sửa $nheal lớp ẩn danh bị đánh số lại (theo EnclosingMethod của dex)"
        printf '%s\n' "$out" | grep '^HEAL ' | head -n 10 | while IFS= read -r l; do
            warn_msg "    ${l#HEAL   }"
        done
        VAHEAL=$((VAHEAL + nheal))
    fi

    VAKEEP=$((VAKEEP + kept))
    TABLE_USE="$outp"
    return 0
}

# ---------------------------------------------------------------------------
# Vá một APK: unpack MỘT lần, vá nhiều dex, repack MỘT lần.
#
# Dùng apk_dex_patch.py thay vì tự zip: nó ghi dex ở dạng STORED + canh lề 4
# byte và giữ resources.arsc STORED. Thiếu canh lề thì PackageManager từ chối
# thẳng APK trong priv-app (targetSdk >= 30):
#     "requires the resources.arsc of installed APKs to be stored uncompressed
#      and aligned on a 4-byte boundary"
# Lỗi này từng làm SystemUI biến mất khỏi danh sách package (mất status bar).
#
# Vì sao gộp: Settings.apk là 116 MB; gọi unpack+repack riêng cho từng dex thì
# cả APK bị đọc và ghi lại 3 lần (đo được ~12 phút cho 3 dex). Gộp lại còn 1 lần.
#
# apply_dex_patch <apk> <ten-base> <dex_name> <dex_name> ...
#   bảng patch tương ứng là <ten-base>-<dex_name>.json
# ---------------------------------------------------------------------------
apply_dex_patch() {
    local apk="$1" base="$2"; shift 2
    local apkname="${apk##*/}"

    local tmp; tmp=$(new_tmpdir) || return 1

    if ! python3 "$TOOLS/apk_dex_patch.py" unpack "$apk" "$tmp" >/dev/null 2>&1; then
        warn_msg "$apkname: unpack thất bại - bỏ qua"
        rm -rf "$tmp"; return 1
    fi

    local d dexname pj tbl applied=0
    for d in "$@"; do
        dexname="${d%.dex}"
        pj="$PDIR/${base}-${dexname}.json"
        if [ ! -f "$pj" ]; then
            # Tên bảng phải đúng "<base>-<dex>.json". Từng có bảng đặt tên
            # "PowerKeeper.json" (thiếu "-classes") nên 7 method không bao giờ
            # được áp mà build vẫn xanh - log chỉ WARN rồi đi tiếp.
            warn_msg "$apkname: thiếu bảng patch $pj - bỏ qua $d"
            debug "  bảng có sẵn cho ${base}: $(ls "$PDIR" 2>/dev/null | grep -i "^${base}" | tr '\n' ' ')"
            continue
        fi
        [ -f "$tmp/dex/$d" ] || { warn_msg "$apkname: không có $d - bỏ qua"; continue; }

        java -jar "$BSMALI_JAR" d --api 37 "$tmp/dex/$d" -o "$tmp/sm/$dexname" >"$tmp/java.log" 2>&1 || {
            warn_msg "$apkname/$d: baksmali lỗi"
            _jlog=$(head -n 3 "$tmp/java.log" 2>/dev/null | tr '\n' ' ' | cut -c1-300)
            [ -n "$_jlog" ] && warn_msg "  $_jlog"
            rm -rf "$tmp"; return 1; }

        tbl="$tmp/tbl-$dexname.json"
        prepare_table "$tmp/sm/$dexname" "$pj" "$apkname/$d" "$tbl" || continue
        pj="$TABLE_USE"

        python3 "$TOOLS/apply_patches.py" "$tmp/sm/$dexname" "$pj" || {
            warn_msg "$apkname/$d: patch không áp được đủ - KHÔNG ghi đè APK"
            rm -rf "$tmp"; return 1; }

        smali_with_retry "$tmp/sm/$dexname" "$tmp/dex/$d" "$tmp/java.log" "$pj" || {
            warn_msg "$apkname/$d: smali lại lỗi"
            _jlog=$(head -n 3 "$tmp/java.log" 2>/dev/null | tr '\n' ' ' | cut -c1-300)
            [ -n "$_jlog" ] && warn_msg "  $_jlog"
            rm -rf "$tmp"; return 1; }

        applied=$((applied + 1))
    done

    if [ "$applied" -eq 0 ]; then
        warn_msg "$apkname: không vá được dex nào - giữ nguyên file gốc"
        rm -rf "$tmp"; return 0
    fi

    if ! python3 "$TOOLS/apk_dex_patch.py" repack "$apk" "$tmp" "$tmp/out.apk" >/dev/null 2>&1; then
        warn_msg "$apkname: repack thất bại - giữ APK gốc"
        rm -rf "$tmp"; return 1
    fi
    mv -f "$tmp/out.apk" "$apk"
    VAFILE=$((VAFILE + 1))
    log_msg "$apkname: vá $applied dex"
    rm -rf "$tmp"
    return 0
}

# ---------------------------------------------------------------------------
# Vá một jar theo TỪNG dex. Mỗi dex có bảng patch riêng:
#   <base>-classes.json   -> classes.dex
#   <base>-classes2.json  -> classes2.dex ...
#
# Không gộp mọi dex vào một cây smali chung: bản trước gộp rồi patch, nhưng lúc
# smali lại thì mỗi dex build từ cây riêng của nó -> patch bị bỏ hoàn toàn mà
# script vẫn báo thành công. Patch theo từng dex thì cây nào được patch cũng
# chính là cây được build.
# ---------------------------------------------------------------------------
apply_jar_patch() {
    local jar="$1" base="$2"
    local name="${jar##*/}"

    local tmp; tmp=$(new_tmpdir) || return 1
    if ! python3 "$TOOLS/apk_dex_patch.py" unpack "$jar" "$tmp" >/dev/null 2>&1; then
        warn_msg "$name: unpack thất bại - bỏ qua"
        rm -rf "$tmp"; return 1
    fi

    local d dexname pj tbl applied=0
    for d in "$tmp"/dex/*.dex; do
        [ -f "$d" ] || continue
        dexname="${d##*/}"; dexname="${dexname%.dex}"
        pj="$PDIR/${base}-${dexname}.json"
        [ -f "$pj" ] || continue

        java -jar "$BSMALI_JAR" d --api 37 "$d" -o "$tmp/sm/$dexname" >"$tmp/java.log" 2>&1 || {
            warn_msg "$name/$dexname: baksmali lỗi"
            _jlog=$(head -n 3 "$tmp/java.log" 2>/dev/null | tr '\n' ' ' | cut -c1-300)
            [ -n "$_jlog" ] && warn_msg "  $_jlog"
            rm -rf "$tmp"; return 1; }

        tbl="$tmp/tbl-$dexname.json"
        prepare_table "$tmp/sm/$dexname" "$pj" "$name/$dexname" "$tbl" || continue
        pj="$TABLE_USE"

        python3 "$TOOLS/apply_patches.py" "$tmp/sm/$dexname" "$pj" || {
            warn_msg "$name/$dexname: patch không áp được đủ - KHÔNG ghi đè jar"
            rm -rf "$tmp"; return 1; }
        smali_with_retry "$tmp/sm/$dexname" "$d" "$tmp/java.log" "$pj" || {
            warn_msg "$name/$dexname: smali lại lỗi"
            _jlog=$(head -n 3 "$tmp/java.log" 2>/dev/null | tr '\n' ' ' | cut -c1-300)
            [ -n "$_jlog" ] && warn_msg "  $_jlog"
            rm -rf "$tmp"; return 1; }
        applied=$((applied + 1))
    done

    if [ "$applied" -eq 0 ]; then
        warn_msg "$name: không vá được dex nào - giữ nguyên file gốc"
        rm -rf "$tmp"; return 0
    fi

    if ! python3 "$TOOLS/apk_dex_patch.py" repack "$jar" "$tmp" "$tmp/out.jar" >/dev/null 2>&1; then
        warn_msg "$name: repack thất bại - giữ jar gốc"
        rm -rf "$tmp"; return 1
    fi
    mv -f "$tmp/out.jar" "$jar"
    VAFILE=$((VAFILE + 1))
    log_msg "$name: vá $applied dex"
    rm -rf "$tmp"
    return 0
}

# Đếm THẬT từ bảng patch. Con số cũ "69 file / 209 method" là nhãn viết tay đã
# lạc hậu: đo lại được 107 class / 226 method, và nó còn đổi mỗi lần thêm bảng.
COUNTS=$(python3 - "$PDIR" <<'PYEOF'
import json, glob, os, sys
d = sys.argv[1]
files = methods = 0
for p in glob.glob(os.path.join(d, "*.json")):
    try:
        data = json.load(open(p, encoding="utf-8"))
    except Exception:
        continue
    for _cls, body in data.items():
        files += 1
        methods += len(body.get("methods", {}))
print("%d class / %d method" % (files, methods))
PYEOF
)
log_msg "PRECHINAFIX: bắt đầu vá bản de-China (${COUNTS:-?})"

# ==================== APK ====================
SYSAPK=$(find "$MAIN_FOLDER" -type f -name "MiuiSystemUI.apk" 2>/dev/null | head -n1)
if [ -n "$SYSAPK" ]; then
    apply_dex_patch "$SYSAPK" MiuiSystemUI classes2.dex classes3.dex || VAFAIL=$((VAFAIL + 1))
else
    warn_msg "ROM không có MiuiSystemUI.apk - bỏ qua"
fi

PKAPK=$(find "$MAIN_FOLDER" -type f -name "PowerKeeper.apk" 2>/dev/null | head -n1)
if [ -n "$PKAPK" ]; then
    apply_dex_patch "$PKAPK" PowerKeeper classes.dex || VAFAIL=$((VAFAIL + 1))
else
    warn_msg "ROM không có PowerKeeper.apk - bỏ qua"
fi

# Settings: vá TRƯỚC Settings_ROMInformation (chạy trong insupdate.sh). Bước đó
# decode lại chính file này rồi rebuild với branding BugOS, nên 7 method vẫn
# còn. Nếu bước branding fail và giữ APK gốc, patch vẫn không mất.
SETAPK=$(find "$MAIN_FOLDER" -type f -name "Settings.apk" 2>/dev/null | head -n1)
if [ -n "$SETAPK" ]; then
    apply_dex_patch "$SETAPK" Settings classes2.dex classes3.dex classes4.dex || VAFAIL=$((VAFAIL + 1))

    # Bản vá "About phone kiểu ColorOS" tách riêng và có cờ riêng, vì nó KHÔNG
    # tự đứng một mình: 5 method ở classes3 gọi 10 class mới ở classes12, và
    # các class đó lại inflate 2 layout + 4 drawable do update.sh thêm vào
    # Settings.apk ở bước sau. Thiếu một trong hai nửa là Settings crash khi mở
    # "Thiết bị của tôi" (getIdentifier trả 0 -> inflate 0). Vì vậy phải bật/tắt
    # CẢ HAI cùng lúc bằng settings_coloros.
    COLOROS=$(grep -m1 '^settings_coloros=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
    if [ "$COLOROS" = "true" ]; then
        apply_dex_patch "$SETAPK" Settings-coloros classes3.dex classes12.dex || VAFAIL=$((VAFAIL + 1))
    else
        log_msg "Settings: settings_coloros != true - bỏ qua bản vá ColorOS (classes3 + classes12)"
    fi
else
    warn_msg "ROM không có Settings.apk - bỏ qua"
fi

# ==================== JAR ====================
FWPATH=$(find "$MAIN_FOLDER" -type f -name "miui-framework.jar" 2>/dev/null | head -n1)
if [ -n "$FWPATH" ]; then
    apply_jar_patch "$FWPATH" miui-framework || VAFAIL=$((VAFAIL + 1))
else
    warn_msg "ROM không có miui-framework.jar - bỏ qua"
fi

SVCPATH=$(find "$MAIN_FOLDER" -type f -name "miui-services.jar" 2>/dev/null | head -n1)
if [ -n "$SVCPATH" ]; then
    apply_jar_patch "$SVCPATH" miui-services || VAFAIL=$((VAFAIL + 1))
else
    warn_msg "ROM không có miui-services.jar - bỏ qua"
fi

# Dòng cuối là thứ duy nhất người đọc log chắc chắn nhìn thấy, nên nó phải
# nói cả phần hỏng. build.sh không kiểm tra exit code của script này, nên một
# mục vá hỏng mà log vẫn một dòng xanh là kiểu hỏng tệ nhất: ROM ra vẫn boot,
# chỉ thiếu bản vá, và không ai biết.
if [ "$VAFAIL" -gt 0 ]; then
    warn_msg "PRECHINAFIX: xong - $VAFILE file đã vá, $VAFAIL MỤC KHÔNG VÁ ĐƯỢC (xem cảnh báo phía trên; sai chữ ký, COREPATCH phải chạy sau)"
else
    log_msg "PRECHINAFIX: xong - $VAFILE file đã vá (sai chữ ký, COREPATCH phải chạy sau)"
fi

# Dòng "base khác" phải in kể cả khi mọi thứ xanh: người build cần biết ROM
# này thiếu bao nhiêu phần so với bản build trên base gốc. Không có dòng này
# thì một bản cho máy khác trông y hệt bản đầy đủ.
if [ "$VADROP" -gt 0 ] || [ "$VASKIP" -gt 0 ] || [ "$VAHEAL" -gt 0 ]; then
    warn_msg "PRECHINAFIX: base này khác base sinh bảng patch - $VAKEEP method áp được, $VADROP method giữ nguyên bản gốc, $VASKIP file bị bỏ, $VAHEAL lớp ẩn danh tự sửa số"
    warn_msg "  Chế độ đa thiết bị (prechinafix_prune=true). Không method nào bị thay bằng thân hàm của base khác,"
    warn_msg "  nên không thể có NoSuchMethodError. Muốn đầy đủ cho máy này: sinh lại bảng patch từ base của nó."
fi

# Bảng patch trỏ vào thành viên đã biến mất là lỗi cứng, khác mọi loại hỏng
# khác ở trên: ROM vẫn ra, vẫn boot, rồi system_server chết khi chạm đúng
# method đó. Không được phép đi tiếp.
if [ "$REFBROKEN" -gt 0 ]; then
    warn_msg "PRECHINAFIX: DỪNG - $REFBROKEN bảng patch trỏ vào thành viên không còn tồn tại trên base này"
    warn_msg "  Đây là lỗi làm máy tự reboot (NoSuchMethodError trong system_server)."
    warn_msg "  Sửa bảng patch rồi build lại; xem hướng dẫn đầu bin/tools/verify_patch_refs.py."
    exit 3
fi

exit 0
