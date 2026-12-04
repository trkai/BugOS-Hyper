#!/usr/bin/env bash
# Classic ROM Installer - macOS
# Giữ nguyên luồng gốc, chỉ gọn lại giao diện và sửa đường dẫn fastboot.

cd "$(dirname "$0")" || exit 1

# Do rong duong ke lay tu cua so THAT, khong hardcode: tren cua so rong 128
# cot thi mot duong ke 72 ky tu trong nhu bi cat cut. Khong doc duoc (khong phai
# terminal, hoac COLUMNS rac) thi lui ve 72.
COLS=$(tput cols 2>/dev/null)
case "$COLS" in
    ''|*[!0-9]*) COLS=72 ;;
esac
[ "$COLS" -lt 40 ] && COLS=40
[ "$COLS" -gt 160 ] && COLS=160
BAR=$(printf '═%.0s' $(seq 1 $((COLS - 2))))
RULE=$(printf '─%.0s' $(seq 1 $((COLS - 2))))
if [ -t 1 ]; then
    C_CYAN=$'\033[96m'; C_GREEN=$'\033[92m'; C_YELLOW=$'\033[93m'; C_RED=$'\033[91m'
    C_DIM=$'\033[90m'; C_OFF=$'\033[0m'
else
    C_CYAN=''; C_GREEN=''; C_YELLOW=''; C_RED=''; C_DIM=''; C_OFF=''
fi

# 72 cot: duoi 80 nen khong bi xuong dong tren terminal mac dinh. Ban cu dung
# 90 nen tran ra ngoai man hinh 80 cot.
hr()      { printf '  %s%s%s\n' "$C_DIM" "$RULE" "$C_OFF"; }
say()     { printf '  %s\n' "$*"; }
ok()      { printf '  %s✓%s  %s\n' "$C_GREEN" "$C_OFF" "$*"; }
warn()    { printf '  %s!%s  %s\n' "$C_YELLOW" "$C_OFF" "$*"; }
err()     { printf '  %s✗%s  %s\n' "$C_RED" "$C_OFF" "$*"; }
section() { printf '\n  %s▸ %s%s\n  %s%s%s\n\n' "$C_CYAN" "$*" "$C_OFF" "$C_DIM" "$RULE" "$C_OFF"; }

FASTBOOT=""
ZSTD=""
DEVICE_ROM=""
DEVICE_REAL=""
SLOTS=""
CHOICE="n"
ACT_REQ="META-INF/Data/ActivationRequired"
ACT_URL_FILE="META-INF/Data/ActivationURL"
ACT_KEY_FILE="META-INF/Data/ActivationKey"
ACT_CLIENT="META-INF/bin/activation-client-mac"
[ "$(uname -m)" = "arm64" ] && ACT_CLIENT="META-INF/bin/activation-client-mac-arm64"
ACT_TICKET="${XDG_CACHE_HOME:-$HOME/.cache}/bugos/flash.ticket"
ACT_IMG_KEY="${XDG_CACHE_HOME:-$HOME/.cache}/bugos/image.key"
IMG_DECRYPTED=0
cleanup_images() {
    if [ "$IMG_DECRYPTED" = "1" ]; then
        rm -f images/*.img super.img *.img.zst 2>/dev/null
    fi
}
# Don o TIEN TRINH NEN. Ban cu goi dong bo qua trap EXIT nen sau khi bam Enter
# van phai ngoi doi vai phut xoa vai GB - trong khi may con dang boot 10-15 phut.
# "&" tao mot fork (van giu duoc ham nay) roi tra quyen dieu khien ngay; shell
# khong tu gui SIGHUP cho job nen khi thoat, nen no chay tiep sau khi script xong.
trap 'cleanup_images >/dev/null 2>&1 &' EXIT

ensure_fastboot() {
    if command -v fastboot >/dev/null 2>&1; then
        FASTBOOT="fastboot"
        return 0
    fi
    if [ -x "META-INF/fastboot_mac" ]; then
        FASTBOOT="META-INF/fastboot_mac"
        return 0
    fi
    if [ -x "META-INF/bin/fastboot_mac" ]; then
        FASTBOOT="META-INF/bin/fastboot_mac"
        return 0
    fi
    if [ -x "META-INF/fastboot" ]; then
        FASTBOOT="META-INF/fastboot"
        return 0
    fi

    warn "Không tìm thấy fastboot, thử cài qua brew..."
    if command -v brew >/dev/null 2>&1; then
        brew install android-platform-tools >/dev/null 2>&1
        if command -v fastboot >/dev/null 2>&1; then
            FASTBOOT="fastboot"
            return 0
        fi
    fi

    err "Không cài được fastboot. Hãy cài Homebrew rồi chạy lại."
    read -r -p "Nhấn Enter để thoát... " _
    exit 1
}

ensure_zstd() {
    if command -v zstd >/dev/null 2>&1; then
        ZSTD="zstd"
        return 0
    fi

    warn "Không tìm thấy zstd, thử cài qua brew..."
    if command -v brew >/dev/null 2>&1; then
        brew install zstd >/dev/null 2>&1
        if command -v zstd >/dev/null 2>&1; then
            ZSTD="zstd"
            return 0
        fi
    fi

    err "Không cài được zstd. Hãy cài Homebrew rồi chạy lại."
    read -r -p "Nhấn Enter để thoát... " _
    exit 1
}

printf '\n  %s%s%s\n' "$C_DIM" "$BAR" "$C_OFF"
printf '  %sBugOS ROM Installer%s   %s·  macOS%s\n' "$C_CYAN" "$C_OFF" "$C_DIM" "$C_OFF"
printf '  %s%s%s\n\n' "$C_DIM" "$BAR" "$C_OFF"
say "[i] Đọc kỹ trước khi flash  /  Read before flashing"
say ""
say "  1. Cần bootloader ĐÃ MỞ KHÓA. Nếu chưa, đóng terminal này ngay."
say "  2. Chọn sai sẽ MẤT TOÀN BỘ DỮ LIỆU. Hãy chắc chắn."
say "  3. ROM MIỄN PHÍ. Nếu thấy ai bán / thu tiền cài, liên hệ Admin."
say "  4. Không chịu trách nhiệm nếu máy brick hoặc mất dữ liệu."
say "  5. Kiểm tra kỹ bản ROM phải đúng model thiết bị."
say ""
say "Đã đọc và đồng ý? Nhấn Enter để tiếp tục (đóng terminal nếu chưa)."
read -r -p "" _
# Xoa man hinh sau khi da doc canh bao: danh sach 5 dong khong con dung
# nua, va buoc tiep theo bat dau tren man hinh sach. Chi clear khi stdout
# la terminal - neu dang pipe ra file thi clear chi ghi escape code rac.
[ -t 1 ] && clear

section "CHỌN CHẾ ĐỘ FLASH  /  FLASH MODE"
say "  [Y] Xóa sạch dữ liệu  - Clean flash  (format userdata)"
say "  [N] Giữ lại dữ liệu   - Dirty flash  (keep data)"
read -r -p "  Nhập lựa chọn [Y/N]: " CHOICE
case "$CHOICE" in
    [yY]) CHOICE="y" ;;
    *)    CHOICE="n" ;;
esac
say "  -> Chế độ đã chọn: $CHOICE"

section "KIỂM TRA THIẾT BỊ  /  DEVICE CHECK"
say "Đưa thiết bị vào FASTBOOT MODE."
say "Nếu không nhận, cài driver rồi chạy lại."
hr

ensure_fastboot
ensure_zstd

if [ ! -f "META-INF/Data/DeviceCode" ]; then
    err "Thiếu file: META-INF/Data/DeviceCode"
    read -r -p "Nhấn Enter để thoát... " _
    exit 1
fi
DEVICE_ROM=$(tr -d '\r\n' < "META-INF/Data/DeviceCode")
if [ -z "$DEVICE_ROM" ]; then
    err "File DeviceCode rỗng. Hãy kiểm tra package ROM."
    read -r -p "Nhấn Enter để thoát... " _
    exit 1
fi

DEVICE_REAL=$($FASTBOOT getvar product 2>&1 | grep -i '^product:' | awk '{print $2}' | tr -d '\r\n')
SLOTS=$($FASTBOOT getvar slot-count 2>&1 | grep -i '^slot-count:' | awk '{print $2}' | tr -d '\r\n')

if [ "$SLOTS" = "2" ]; then
    FLASH_MODE="AB"
else
    FLASH_MODE="A"
fi
if [ "$DEVICE_REAL" = "mars" ]; then
    DEVICE_REAL="star"
fi

case "$DEVICE_REAL" in
    *"$DEVICE_ROM"*) ;;
    *)
        err "SAI MÃ THIẾT BỊ  /  DEVICE CODE MISMATCH"
        say "Thiết bị: $DEVICE_REAL   |   ROM này: $DEVICE_ROM"
        read -r -p "Nhấn Enter để thoát... " _
        exit 1
        ;;
esac

ok "Thiết bị : $DEVICE_REAL"
ok "ROM      : $DEVICE_ROM"
ok "Slot     : $FLASH_MODE"
ok "Chế độ   : $CHOICE"

ACT_ON=0
[ -f "$ACT_REQ" ] && ACT_ON=$(tr -d '\r\n' < "$ACT_REQ")
if [ "$ACT_ON" = "1" ]; then
    if [ ! -f "$ACT_CLIENT" ]; then
        err "Thiếu activation-client-mac trong package."
        read -r -p "Nhấn Enter để thoát... " _
        exit 1
    fi
    chmod +x "$ACT_CLIENT" 2>/dev/null || true
    ACT_URL=$(tr -d '\r\n' < "$ACT_URL_FILE" 2>/dev/null)
    ACT_KEY=$(tr -d '\r\n' < "$ACT_KEY_FILE" 2>/dev/null)
    if [ -z "$ACT_URL" ] || [ -z "$ACT_KEY" ]; then
        err "Thiếu ActivationURL hoặc ActivationKey trong package."
        read -r -p "Nhấn Enter để thoát... " _
        exit 1
    fi
    SERIAL=$($FASTBOOT getvar serialno 2>&1 | grep -i '^serialno:' | awk '{print $2}' | tr -d '\r\n')
    if [ -z "$SERIAL" ]; then
        err "Không đọc được serial thiết bị."
        read -r -p "Nhấn Enter để thoát... " _
        exit 1
    fi
    BUILD_ID=$(tr -d '\r\n' < "META-INF/Data/BuildID" 2>/dev/null)
    if [ -z "$BUILD_ID" ]; then
        err "Thiếu BuildID trong package."
        read -r -p "Nhấn Enter để thoát... " _
        exit 1
    fi
    section "KÍCH HOẠT SERIAL  /  SERIAL ACTIVATION"
    say "Serial: $SERIAL"
    say "Đang xin lượt flash từ server..."
    "$ACT_CLIENT" flash-authorize --api "$ACT_URL" --serial "$SERIAL" --build-id "$BUILD_ID" \
        --installer "macos" --ticket "$ACT_TICKET" --pubkey "$ACT_KEY"
    if [ $? -ne 0 ]; then
        err "Serial chưa được đăng ký hoặc đã hết lượt flash. Liên hệ admin để cấp thêm lượt."
        read -r -p "Nhấn Enter để thoát... " _
        exit 1
    fi
fi

IMG_ENC=0
[ -f "META-INF/Data/ImageEncrypted" ] && IMG_ENC=$(tr -d '\r\n' < "META-INF/Data/ImageEncrypted")
if [ "$IMG_ENC" = "1" ]; then
    if [ "$ACT_ON" != "1" ]; then
        err "Bản ROM mã hóa image nhưng chưa bật activation."
        read -r -p "Nhấn Enter để thoát... " _
        exit 1
    fi
    BUILD_ID=$(tr -d '\r\n' < "META-INF/Data/BuildID" 2>/dev/null)
    if [ -z "$BUILD_ID" ]; then
        err "Thiếu BuildID trong package."
        read -r -p "Nhấn Enter để thoát... " _
        exit 1
    fi
    say "Đang lấy khóa giải mã image..."
    "$ACT_CLIENT" image-key --api "$ACT_URL" --serial "$SERIAL" --build-id "$BUILD_ID" \
        --ticket "$ACT_TICKET" --pubkey "$ACT_KEY" --out "$ACT_IMG_KEY"
    if [ $? -ne 0 ]; then
        err "Không lấy được image key."
        read -r -p "Nhấn Enter để thoát... " _
        exit 1
    fi
    IMG_DECRYPTED=1
    "$ACT_CLIENT" decrypt-tree --root . --key-file "$ACT_IMG_KEY" --build-id "$BUILD_ID" --keep-encrypted
    if [ $? -ne 0 ]; then
        err "Giải mã image thất bại."
        read -r -p "Nhấn Enter để thoát... " _
        exit 1
    fi
fi

# Tru luot NGAY sau khi cap luot + lay khoa giai ma, khong doi den cuoi.
# Nho vay so luot tren server dung ngay, va cuoi buoc flash khong con phai
# cho goi mang nao nua truoc khi reboot.
if [ "$ACT_ON" = "1" ]; then
    say "Đang trừ lượt flash..."
    if "$ACT_CLIENT" flash-consume --api "$ACT_URL" --serial "$SERIAL" --ticket "$ACT_TICKET"; then
        say "[OK] Đã trừ lượt flash."
    else
        err "[!] Đã cấp lượt nhưng chưa trừ được. Báo admin serial $SERIAL."
    fi
fi

section "GIẢI NÉN IMAGE  /  EXTRACTING"
for f in *.img.zst; do
    [ -e "$f" ] || continue
    par="${f%.img.zst}"
    rm -f "${par}.img" 2>/dev/null
    say "- $par"
    "$ZSTD" -d "$f" -o "${par}.img"
done

section "FLASH ROM"
FLASH_FAIL=0
FAIL_LIST=""

# flash_one <ten-hien-thi> <q|v> <lenh...>
#   q = an output (phan vung phu), v = hien output (phan vung chinh)
#
# Vi sao phai kiem tra: ban cu chay fastboot flash ma khong xet ma tra ve. Mot
# phan vung loi van di tiep den "erase userdata" -> mat du lieu nguoi dung ma
# khong co ROM bu de boot.
flash_one() {
    local label="$1" quiet="$2" rc
    shift 2
    if [ "$quiet" = "q" ]; then
        "$@" >/dev/null 2>&1
    else
        "$@"
    fi
    rc=$?
    if [ "$rc" -ne 0 ]; then
        FLASH_FAIL=$((FLASH_FAIL + 1))
        FAIL_LIST="$FAIL_LIST $label"
        say "- $label  [LỖI]"
    fi
    return 0
}

if [ -d "images" ]; then
    for f in images/*; do
        [ -e "$f" ] || continue
        filename=$(basename "$f")
        case "$filename" in *.enc) continue ;; esac
        par="${filename%.*}"

        if [ "$par" = "cust" ]; then
            flash_one cust q $FASTBOOT flash "$par" "$f"
        elif [ "$par" = "preloader_raw" ]; then
            flash_one preloader_a q $FASTBOOT flash preloader_a "$f"
            flash_one preloader_b q $FASTBOOT flash preloader_b "$f"
            flash_one preloader1 q $FASTBOOT flash preloader1 "$f"
            flash_one preloader2 q $FASTBOOT flash preloader2 "$f"
        elif [[ "$par" == vbmeta* ]]; then
            if [ "$FLASH_MODE" = "AB" ]; then
                flash_one "${par}_a" v $FASTBOOT --disable-verity --disable-verification flash "${par}_a" "$f"
                flash_one "${par}_b" v $FASTBOOT --disable-verity --disable-verification flash "${par}_b" "$f"
            else
                flash_one "$par" v $FASTBOOT --disable-verity --disable-verification flash "$par" "$f"
            fi
        elif [ "$FLASH_MODE" = "AB" ]; then
            flash_one "${par}_a" v $FASTBOOT flash "${par}_a" "$f"
            flash_one "${par}_b" v $FASTBOOT flash "${par}_b" "$f"
        else
            flash_one "$par" v $FASTBOOT flash "$par" "$f"
        fi
    done
fi

if [ -f "super.img" ]; then
    say "- super"
    if $FASTBOOT flash super super.img; then
        rm -f super.img 2>/dev/null
    else
        # Giu lai super.img de flash lai, khong xoa khi that bai.
        FLASH_FAIL=$((FLASH_FAIL + 1))
        FAIL_LIST="$FAIL_LIST super"
        say "- super  [LỖI]"
    fi
fi

# Cong chan: co phan vung loi thi DUNG TRUOC khi xoa du lieu va reboot.
if [ "$FLASH_FAIL" -ne 0 ]; then
    section "FLASH THẤT BẠI"
    say "[X] $FLASH_FAIL phân vùng lỗi:$FAIL_LIST"
    say "KHÔNG xoá dữ liệu người dùng, KHÔNG reboot."
    say "Kiểm tra cáp USB và dung lượng máy rồi chạy lại installer."
    say "File image vẫn còn trong thư mục này để flash lại."
    exit 1
fi

if [ "$CHOICE" = "y" ]; then
    section "FORMAT DATA"
    $FASTBOOT erase frp >/dev/null 2>&1
    $FASTBOOT erase userdata >/dev/null 2>&1
    $FASTBOOT erase metadata >/dev/null 2>&1
    say "- frp / userdata / metadata  [ok]"
fi

printf '\n  %s%s%s\n' "$C_DIM" "$BAR" "$C_OFF"
printf '  %s✓  HOÀN TẤT  /  ALL DONE%s\n' "$C_GREEN" "$C_OFF"
printf '  %s%s%s\n\n' "$C_DIM" "$BAR" "$C_OFF"
say "Thiết bị sẽ tự khởi động lại. Vui lòng đợi 10-15 phút."
if [ "$FLASH_MODE" = "AB" ]; then
    $FASTBOOT set_active a >/dev/null 2>&1
fi

# Luot da duoc tru truoc khi flash, nen o day chi con reboot.
$FASTBOOT reboot
if [ "$IMG_DECRYPTED" = "1" ]; then
    say "File ảnh tạm sẽ được dọn ở tiến trình nền - không cần chờ."
fi
hr
read -r -p "Nhấn Enter để thoát... " _
exit 0
