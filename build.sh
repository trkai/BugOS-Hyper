# Chỉ nhận 1 tham số: đường dẫn/URL ROM. Các tham số repo_name/prefix_id/
# builder_name/builder_id trước đây khai báo nhưng KHÔNG dùng ở đâu trong file -
# notify.py được workflow gọi trực tiếp, không qua build.sh.
baserom="$1"
work_dir=$(pwd)

# Import functions
export PATH=$(pwd)/bin/$(uname)/$(uname -m)/:$PATH
chmod 777 ${work_dir}/bin/*
chmod 777 ${work_dir}/bin/Linux/x86_64/*
source "$work_dir/functions.sh"

# Chỉ báo khi build THẤT BẠI. Bản cũ in "[TRAP] build.sh kết thúc, mã thoát 0" ở
# MỌI lần build thành công, nên dòng cuối log trông như có sự cố và dễ bị đọc
# nhầm là lỗi. Trap phải đặt SAU khi source functions.sh mới có hàm error.
trap 'rc=$?; if [ "$rc" -ne 0 ]; then error "build.sh dừng với mã $rc"; fi' EXIT

# Fix lỗi cấu hình gói apt/dpkg và cài đặt các phụ thuộc cần thiết
sudo dpkg --configure -a 2>/dev/null || true
sudo apt-get update -y
sudo apt-get install -y xmlstarlet aapt libc++1 libc++abi1 erofs-utils

check unzip aria2c 7z zip java zipalign python3 zstd bc xmlstarlet aapt

# Dọn dẹp môi trường trước khi build
rm -rf $work_dir/out
rm -rf $work_dir/build
mkdir -p $work_dir/out

# Kiểm tra dung lượng trước khi tải/extract ROM
avail_gb=$(df -BG --output=avail "$work_dir" | tail -n 1 | tr -dc "0-9")
info "Dung lượng trống: ${avail_gb}GB (cần >= 25GB)"
[ "${DEBUG:-0}" = "1" ] && df -h / "$work_dir"
if [ "${avail_gb:-0}" -lt 25 ]; then
    error "Workspace chỉ còn ${avail_gb}GB, cần >= 25GB. Kiểm tra bước Maximize build space trong workflow."
    exit 1
fi

# Kiểm tra điều kiện mã hoá image NGAY ĐẦU, không để tới cuối build.
#
# uploadROM.sh (dòng 126-127) thoát nếu thiếu IMAGE_MASTER_KEY hoặc nếu
# activation_enabled=false. Nhưng lúc đó đã qua 1-2 giờ build + packROM, toàn bộ
# công sức bỏ đi chỉ vì một secret chưa đặt.
#
# Điều kiện ở đây giữ ĐÚNG BẰNG uploadROM.sh (không chặt hơn): chỉ kiểm sự có
# mặt, không kiểm độ dài khoá - khoá được truyền thẳng cho activation-client,
# bản thân nó mới là nơi xác định định dạng hợp lệ.
IMG_ENC=$(grep -m1 '^image_encryption_enabled=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
if [ "$IMG_ENC" = "true" ]; then
    ACT_ON=$(grep -m1 '^activation_enabled=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
    if [ "$ACT_ON" != "true" ]; then
        error "image_encryption_enabled=true nhưng activation_enabled=false."
        error "Installer sẽ không xin được key để giải mã. Sửa config.env rồi build lại."
        exit 1
    fi
    if [ -z "${IMAGE_MASTER_KEY:-}" ]; then
        error "image_encryption_enabled=true nhưng chưa có biến môi trường IMAGE_MASTER_KEY."
        error "Đặt secret IMAGE_MASTER_KEY trong repo, hoặc tạm đặt"
        error "image_encryption_enabled=false trong config.env để build bản không mã hoá."
        exit 1
    fi
fi

step "Tải / nhận diện ROM"
source "$work_dir/bin/ddevice/getROM.sh" "$baserom"

# ==================== CHUẨN HÓA TÊN FILE ZIP ====================
if [[ ! -f "$baserom" ]]; then
    found_zip=$(ls -S $work_dir/*.zip 2>/dev/null | head -n 1)
    if [[ -n "$found_zip" && -f "$found_zip" ]]; then
        baserom="$found_zip"
    else
        clean_name=$(basename "${baserom%%\?*}")
        if [[ -f "$work_dir/$clean_name" ]]; then
            baserom="$work_dir/$clean_name"
        elif [[ -f "$clean_name" ]]; then
            baserom="$clean_name"
        fi
    fi
fi

if [[ ! -f "$baserom" ]]; then
    error "Không tìm thấy file ROM sau khi tải: $baserom"
    exit 1
fi
# ================================================================

if unzip -l "${baserom}" | grep -q "payload.bin"; then
    baserom_type="payload"
    echo $baserom_type > $work_dir/bin/ddevice/romtype.txt
    unpack "Found payload.bin file"
    super_list="vendor mi_ext odm odm_dlkm system system_dlkm vendor_dlkm product product_dlkm system_ext"
    unpack "ROM validation passed."
elif unzip -l "${baserom}" | grep -q "br$"; then
    baserom_type="br"
    echo $baserom_type > $work_dir/bin/ddevice/romtype.txt
    super_list="system vendor product odm system_ext mi_ext"
    unpack "Found broli file"
    unpack "ROM validation passed."
elif unzip -l "${baserom}" | grep -q "super.img.*"; then
    unpack "Found super.img.* files"
    is_base_rom_eu=true
    unpack "ROM validation passed."
else
    error "Unpack failed"
    exit 1
fi

rm -rf app tmp config build/baserom/
find . -type d -name 'miui_*' | xargs rm -rf

unpack "Files cleaned up."
mkdir -p build/baserom/images/

# Extract partitions
step "Bung partition"
if [[ ${baserom_type} == 'payload' ]]; then
    unpack "Unpacking payload.bin"

    # Lấy payload.bin ra khỏi file zip (nếu chưa có)
    if [[ ! -f build/baserom/payload.bin ]]; then
        unzip -o "${baserom}" payload.bin -d build/baserom/ || { error "Không giải nén được payload.bin từ zip"; exit 1; }
    fi

    # Xoá ZIP ngay sau khi tách payload.bin: giữ lại sẽ hết chỗ khi extract 47 phân vùng
    rm -f "${baserom}"

    payload-extract extract -o build/baserom/images/ build/baserom/payload.bin || { error "Unpacking payload.bin failed"; exit 1; }

    # Giải phóng dung lượng ngay: payload.bin không cần nữa
    rm -f build/baserom/payload.bin

    if [ "${DEBUG:-0}" = "1" ]; then
        echo "--- images/ sau payload-extract ---"
        ls -la build/baserom/images/
        df -h / "$work_dir"
    fi

    # ---> FIX LỖI MẤT PHÂN VÙNG TRÊN PAYLOAD.BIN (A/B DEVICE) <---
    for i in build/baserom/images/*_a.img; do
        if [ -f "$i" ]; then
            mv "$i" "${i%_a.img}.img"
        fi
    done
    for i in build/baserom/images/*_b.img; do
        if [ -f "$i" ]; then
            rm -f "$i"
        fi
    done

elif [[ ${baserom_type} == 'br' ]]; then
    super_list=$(cat build/baserom/dynamic_partitions_op_list | grep "add " | awk '{ print $2 }')
    unpack "Unpacking new.dat.br"
    for brotlipart in ${super_list}; do
        brotli -d build/baserom/$brotlipart.new.dat.br >/dev/null 2>&1
        python3 $work_dir/bin/Linux/x86_64/sdat2img.py build/baserom/$brotlipart.transfer.list build/baserom/$brotlipart.new.dat build/baserom/images/$brotlipart.img >/dev/null 2>&1
        rm -rf build/baserom/$brotlipart.new.dat* build/baserom/$brotlipart.transfer.list build/baserom/$brotlipart.patch.*
    done
elif [[ ${is_base_rom_eu} == true ]]; then
    unpack "Extracting files from BASETROM [super.img]"
    unzip -q "${baserom}" '*super.img*' -d build/baserom/ || error "Extracting [super.img] error"

    super_dir=$(dirname $(find build/baserom -name "*super.img.0*" | head -n 1))
    if [ -z "$super_dir" ]; then
        super_dir="build/baserom/images"
    fi

    unpack "Merging super.img.* into super.img"
    SUPER_FILES=$(ls -v ${super_dir}/*super.img.*)
    if [ -x "/usr/bin/simg2img" ]; then
        /usr/bin/simg2img $SUPER_FILES build/baserom/super.img
    else
        simg2img $SUPER_FILES build/baserom/super.img
    fi

    if [[ ! -s build/baserom/super.img ]]; then
        error "Ghép super.img thất bại! File rỗng hoặc không tồn tại."
        exit 1
    fi

    rm -rf ${super_dir}/*super.img.*
    unpack "[super.img] extracted."

    cust_file=$(find build/baserom -name "cust.img.0" | head -n 1)
    if [[ -n "$cust_file" ]]; then
        cust_dir=$(dirname "$cust_file")
        /usr/bin/simg2img ${cust_dir}/cust.img.* build/baserom/images/cust.img 2>/dev/null || true
        rm -rf ${cust_dir}/cust.img.*
    fi

    unpack "Unpacking BASEROM [super.img]"
    python3 bin/lpunpack.py build/baserom/super.img build/baserom/images/ >/dev/null 2>&1

    for i in build/baserom/images/*_a.img; do
        if [ -f "$i" ]; then
            mv "$i" "${i%_a.img}.img"
        fi
    done

    super_list="system system_ext product vendor odm mi_ext"
fi

for part in ${super_list}; do
    if [ -f "$work_dir/build/baserom/images/${part}.img" ]; then
        # extract_partition tự log "[UNPACK] File X.img extracted." nên không in
        # thêm dòng ">>> extract X" nữa (log build thật bị lặp 2 dòng/partition).
        debug "extract ${part}"
        extract_partition "$work_dir/build/baserom/images/${part}.img" "$work_dir/build/baserom/images" \
            || error "extract ${part} thất bại"
    else
        # odm_dlkm / product_dlkm ... không có trong payload của một số máy - bình
        # thường. Partition BẮT BUỘC được kiểm riêng ngay dưới (vendor/system/
        # product), nên ở đây chỉ cần mức debug.
        debug "không có ${part}.img - bỏ qua"
    fi
done

if [ "${DEBUG:-0}" = "1" ]; then
    echo "--- images/ sau khi extract partition ---"
    ls -la "$work_dir/build/baserom/images/"
    df -h / "$work_dir"
fi

# Bắt buộc phải có các partition chính, nếu không thì dừng luôn (không "giả thành công")
for must in vendor system product; do
    if [ ! -d "$work_dir/build/baserom/images/$must" ] || [ -z "$(ls -A $work_dir/build/baserom/images/$must 2>/dev/null)" ]; then
        error "Thiếu hoặc rỗng partition bắt buộc: $must (giải nén thất bại, xem log phía trên)"
        exit 1
    fi
done

# ==================== ROOT SẴN (SukiSU Ultra LKM) ====================
# Phải chạy TRƯỚC patchpackage.sh: bước đó gọi DISABLE_AVB, tính lại vbmeta
# trên các image hiện có. Vá boot.img sau đó là vbmeta lệch.
step "Root sẵn (SukiSU)"
bash "$work_dir/bin/package/SukiSU/patch.sh"

# RootToolbox / KaoriosToolbox / AppSpoof / FPS_LIMITATION_PATCH đã bị xoá.
# ROM giờ: root sẵn bằng SukiSU, không spoof, không giới hạn FPS patcher.
# Bộ vá de-China nằm ở bin/package/PRECHINAFIX (xem dưới).

# ==================== CHỐT CODENAME ====================
# Nguyên tắc: CHỈ dùng codename có thật, đọc được từ chính ROM. Không suy đoán,
# không lấy tên thương mại thay thế. Không xác định được -> DỪNG BUILD.
#
# Vì sao phải dừng: tên file zip là thứ duy nhất cho biết ROM dành cho máy nào.
# Một cái tên sai (hoặc "mivendor") sẽ khiến người dùng flash nhầm máy.
is_junk_codename() {
    case "$(echo "$1" | tr -d '\r\n ' | tr '[:upper:]' '[:lower:]')" in
        ""|yourdevice|missi|miproduct|mivendor|miui|hyperos|bugos|product|generic|unknown|xiaomi|device|phone|vendor|system|android|qssi|qssi64|qssi_64|emulator|goldfish|mainline) return 0 ;;
    esac
    return 1
}

norm_codename() { echo "$1" | tr -d '\r\n ' | tr '[:upper:]' '[:lower:]'; }

# Nguồn 1: metadata OTA trong zip gốc - chuẩn nhất, do Xiaomi ghi lúc đóng gói.
#   pre-device=songyuan
#   post-build=Xiaomi/songyuan/songyuan:16/...
codename_from_ota_metadata() {
    local meta val
    [ -f "$baserom" ] || return 0
    meta=$(unzip -p "$baserom" META-INF/com/android/metadata 2>/dev/null) || return 0
    [ -n "$meta" ] || return 0
    val=$(printf '%s\n' "$meta" | grep -m1 '^pre-device=' | cut -d'=' -f2-)
    if [ -z "$val" ]; then
        val=$(printf '%s\n' "$meta" | grep -m1 '^post-build=' | cut -d'=' -f2- | cut -d'/' -f2)
    fi
    printf '%s' "$val"
}

# Nguồn 2: build.prop của ROM đã giải nén
codename_from_props() {
    local prop val
    for prop in \
        "$work_dir/build/baserom/images/product/etc/build.prop" \
        "$work_dir/build/baserom/images/vendor/build.prop" \
        "$work_dir/build/baserom/images/system/system/build.prop" \
        "$work_dir/build/baserom/images/odm/etc/build.prop"; do
        [ -f "$prop" ] || continue
        while IFS= read -r val; do
            val=$(printf '%s' "$val" | cut -d'=' -f2- | tr -d '\r\n ')
            if ! is_junk_codename "$val"; then
                printf '%s' "$val"
                return 0
            fi
        done < <(grep -E "^(ro\.product\.product\.device|ro\.product\.vendor\.device|ro\.product\.device|ro\.build\.product)=" "$prop" 2>/dev/null)
    done
}

# Nguồn 3: field 2 trong tên file ROM (getROM.sh đã tách sẵn)
ota_dc=$(norm_codename "$(codename_from_ota_metadata)")
prop_dc=$(norm_codename "$(codename_from_props)")
file_dc=$(norm_codename "$(cat "$work_dir/bin/ddevice/device_code.txt" 2>/dev/null)")

cands=""
for c in "$ota_dc" "$prop_dc" "$file_dc"; do
    is_junk_codename "$c" && continue
    case " $cands " in *" $c "*) continue ;; esac
    cands="$cands $c"
done
cands=$(echo "$cands" | sed -e 's/^ *//' -e 's/ *$//')
n_cands=$(echo "$cands" | wc -w)

if [ "$n_cands" -eq 0 ]; then
    error "Không xác định được codename của ROM - DỪNG để không đặt sai tên file."
    error "  OTA metadata : '${ota_dc:-<không có>}'"
    error "  build.prop   : '${prop_dc:-<không có>}'"
    error "  tên file ROM : '${file_dc:-<không có>}'"
    error "Kiểm tra lại base ROM (gói 'mivendor' không chứa codename thiết bị)."
    exit 1
fi

if [ "$n_cands" -gt 1 ]; then
    error "Các nguồn trong ROM ghi codename khác nhau - DỪNG để tránh đặt sai tên."
    error "  OTA metadata : '${ota_dc:-<không có>}'"
    error "  build.prop   : '${prop_dc:-<không có>}'"
    error "  tên file ROM : '${file_dc:-<không có>}'"
    error "Sửa base ROM (hoặc đổi tên file cho khớp) rồi build lại."
    exit 1
fi

final_dc="$cands"
[ "$final_dc" != "$file_dc" ] && mods "Codename: tên file ghi '$file_dc' -> dùng '$final_dc' (nguồn trong ROM)"
mods "Codename: $final_dc"

# Ghi ĐỒNG BỘ: tên zip lấy từ device_f.txt, thông báo Telegram lấy từ device_code.txt.
device_f="$final_dc"
echo "$device_f" > "$work_dir/bin/ddevice/device_f.txt"
echo "$final_dc" > "$work_dir/bin/ddevice/device_code.txt"

getvar=$(cat "$work_dir/bin/ddevice/device_f.txt" 2>/dev/null)
[ -z "$getvar" ] && getvar="$device_f"
# ===================================================================

rm -rf config
rm -rf build/baserom/payload.bin build/baserom/super.img

# Kỹ thuật ép tên: Làm sạch hậu tố NT/INT và ép về tên thương hiệu riêng
MY_BRAND_NAME="BugOS"
echo "$MY_BRAND_NAME" > $work_dir/bin/ddevice/os_type.txt
echo "$MY_BRAND_NAME" > $work_dir/bin/ddevice/brand.txt

step "Đọc thông tin thiết bị"
# Không in thêm dòng "Gathering Devices Infomations" nữa: step() ngay trên đã
# nói đúng việc đang làm, và dòng cũ còn sai chính tả.
bash $work_dir/bin/ddevice/getname.sh "$getvar"
bash $work_dir/bin/ddevice/fetchINFO.sh

# Cổng chặn version: dừng NGAY nếu Android của ROM chưa có đủ bộ patch.
# Không có bước này thì một ROM A17 thiếu jar_patcher_a17.sh sẽ build ra
# framework.jar không được bypass verify chữ ký -> không boot được.
step "Kiểm tra target Android"
bash $work_dir/bin/ddevice/target_check.sh || { error "Dừng: Android target chưa được hỗ trợ đầy đủ"; exit 1; }

step "Debloat"
# debloat.sh tự in dòng tổng kết ("xoá N thư mục ..."), không cần "Done" ở đây.
bash $work_dir/bin/ddevice/DEBLOAT/debloat.sh

# OS1/OS2 da bi xoa: chung chi co dispatcher, khong co mod nao ben trong.
step "Mod theo máy (OS4 / Universal)"
bash $work_dir/bin/modfile/OS4/insmod.sh
bash $work_dir/bin/modfile/Universal/insfile.sh

# ==================== THỨ TỰ BẮT BUỘC - ĐỌC TRƯỚC KHI ĐỔI ====================
# 1. PRECHINAFIX    -> vá bộ máy hệ thống (số file/method thật in ở log, đừng
#                      ghi cứng ở đây: con số đổi mỗi lần thêm bảng patch):
#                      MiuiSystemUI, PowerKeeper, Settings, miui-services.jar,
#                      miui-framework.jar. Mỗi dex có bảng riêng
#                      (patches/<ten>-classesN.json).
# 2. FEATURE_UNLOCK -> vá tính năng người dùng (22 file / 38 method):
#                      mở chụp màn hình, bỏ giới hạn FPS, cửa sổ nổi,
#                      Android/data, mua theme/vault, SetupWizard, bỏ chặn 10s.
#                      Cũng vá services.jar (PRECHINAFIX KHÔNG đụng services.jar).
# 3. insupdate.sh   -> Settings_ROMInformation decode lại Settings.apk ĐÃ VÁ rồi
#                      mới gắn branding.
# 4. patchpackage.sh -> COREPATCH decompile rồi VÁ + GHI ĐÈ cả 4 jar
#                      (framework, services, miui-services, miui-framework).
#
# RÀNG BUỘC CHÍNH: COREPATCH GHI ĐÈ 4 jar bằng bản nó tự build, nên nó phải chạy
# TRÊN bản mà PRECHINAFIX + FEATURE_UNLOCK vừa vá. Đảo thứ tự -> mất toàn bộ
# patch và mất luôn bypass chữ ký -> ROM không boot.
#
# Hai bộ patch độc lập nhau (không file nào trùng), nên thứ tự giữa chúng không
# quan trọng; nhưng cả hai PHẢI đứng trước patchpackage.sh.
#
# Patch dùng "thay thân method" nên vẫn sống sau khi COREPATCH decompile + build
# lại jar.
# =============================================================================
step "Vá de-China (PRECHINAFIX)"
# Phải kiểm exit code: apply.sh thoát 3 khi bảng patch trỏ vào thành viên đã
# biến mất trên base mới. Loại lỗi đó KHÔNG làm build đỏ trước đây - ROM ra vẫn
# boot rồi system_server chết (NoSuchMethodError), máy tự reboot vài phút một
# lần. Thà không có ROM còn hơn phát hành ROM tự reboot.
bash $work_dir/bin/package/PRECHINAFIX/apply.sh || {
    error "PRECHINAFIX thất bại - dừng build (xem thông điệp ngay trên)"
    exit 1
}
step "Mở khoá tính năng (FEATURE_UNLOCK)"
bash $work_dir/bin/package/FEATURE_UNLOCK/apply.sh
step "Mod app (UpdateFile)"
bash $work_dir/bin/modfile/UpdateFile/insupdate.sh
step "COREPATCH + đóng gói package"
bash $work_dir/bin/package/patchpackage.sh

# ----> ĐIỀU KIỆN ÁP DỤNG ĐỊNH DANH VÀ BẢN QUYỀN <----
CURRENT_CODENAME="$(cat $work_dir/bin/ddevice/device_code.txt 2>/dev/null)"
[ -z "$CURRENT_CODENAME" ] && CURRENT_CODENAME="$(cat $work_dir/bin/ddevice/device_model.txt 2>/dev/null)"
[ -z "$CURRENT_CODENAME" ] && CURRENT_CODENAME="$(cat $work_dir/bin/ddevice/device_f.txt 2>/dev/null)"

if [ -z "$CURRENT_CODENAME" ] || [ "$CURRENT_CODENAME" = "missi" ]; then
    for prop in \
        "$work_dir/build/baserom/images/product/etc/build.prop" \
        "$work_dir/build/baserom/images/vendor/build.prop" \
        "$work_dir/build/baserom/images/system/system/build.prop"; do
        if [ -f "$prop" ]; then
            val=$(grep -E "^(ro\.product\.product\.device|ro\.product\.vendor\.device|ro\.product\.device)=" "$prop" | head -n 1 | cut -d'=' -f2 | tr -d '\r\n ')
            if [ -n "$val" ] && [ "$val" != "missi" ]; then
                CURRENT_CODENAME="$val"
                break
            fi
        fi
    done
fi

CURRENT_CODENAME="$(echo "$CURRENT_CODENAME" | tr -d ' ' | tr '[:upper:]' '[:lower:]')"

if [[ "$CURRENT_CODENAME" =~ (pudding|pandora|popsicle|nezha) ]]; then
    info "Thiết bị thuộc Xiaomi 17 Series ($CURRENT_CODENAME): Giữ nguyên toàn bộ HyperOS/MIUI và version prop gốc."
else
    # ----> ĐÓNG DẤU BẢN QUYỀN BugOS (FIX HIỂN THỊ CHỮ DƯỚI LOGO) <----
    info "Đang đặt lại mã OS gốc cho display.id..."

    find "$work_dir/build/baserom/images/" -type f -name "*.prop" -exec sed -i 's/MIUINT/MIUI/g' {} +
    find "$work_dir/build/baserom/images/" -type f -name "*.prop" -exec sed -i 's/HyperNT/HyperOS/g' {} +

    ORIGINAL_INC=""
    if [ -f "$work_dir/bin/ddevice/base_rom_code.txt" ]; then
        ORIGINAL_INC="$(head -n 1 "$work_dir/bin/ddevice/base_rom_code.txt" | tr -d '\r\n ')"
    fi

    if [ -z "$ORIGINAL_INC" ]; then
        for prop in \
            "$work_dir/build/baserom/images/system/system/build.prop" \
            "$work_dir/build/baserom/images/product/etc/build.prop"; do
            if [ -f "$prop" ]; then
                ORIGINAL_INC=$(grep -E "^ro\.build\.version\.incremental=" "$prop" | head -n 1 | cut -d'=' -f2 | tr -d '\r\n ')
                [ -n "$ORIGINAL_INC" ] && break
            fi
        done
    fi

    if [ -z "$ORIGINAL_INC" ]; then
        rom_os_val=$(cat "$work_dir/bin/ddevice/rom_os.txt" 2>/dev/null | tr -d '\r\n')
        [ -n "$rom_os_val" ] && ORIGINAL_INC="${rom_os_val}.0" || ORIGINAL_INC="OS4.0"
    fi

    # display.id = mã OS gốc, KHÔNG kèm "BugOS x.x". Branding đã nằm ở logo
    # Settings và boot animation; nhét tên vào đây làm mã OS hiển thị sai ở mọi
    # chỗ đọc Build.DISPLAY (trình cài đặt, thông tin thiết bị, log).
    find "$work_dir/build/baserom/images/" -type f -name "*.prop" | while read -r f; do
        sed -i "s/^ro\.build\.display\.id=.*/ro.build.display.id=$ORIGINAL_INC/g" "$f"
        sed -i "s/^ro\.system\.build\.display\.id=.*/ro.system.build.display.id=$ORIGINAL_INC/g" "$f"
    done
fi

# ----> FIX HIỂN THỊ ĐÚNG TÊN MÁY (MARKET NAME) <----
info "Đang đồng bộ tên hiển thị của thiết bị (Market Name)..."

DEVICE_MARKET_NAME="$(cat $work_dir/bin/ddevice/device_name.txt 2>/dev/null)"
[ -z "$DEVICE_MARKET_NAME" ] && DEVICE_MARKET_NAME="$(cat $work_dir/bin/ddevice/name_devices.txt 2>/dev/null)"

# Nếu vẫn chưa có hoặc là giá trị mặc định, trích xuất trực tiếp từ các prop gốc của ROM
if [ -z "$DEVICE_MARKET_NAME" ] || [ "$DEVICE_MARKET_NAME" = "Xiaomi Device" ] || [ "$DEVICE_MARKET_NAME" = "Không tìm thấy key" ]; then
    for prop in \
        "$work_dir/build/baserom/images/product/etc/build.prop" \
        "$work_dir/build/baserom/images/system/system/build.prop" \
        "$work_dir/build/baserom/images/vendor/build.prop" \
        "$work_dir/build/baserom/images/odm/etc/build.prop"; do
        if [ -f "$prop" ]; then
            val=$(grep -E "^(ro\.product\.marketname|ro\.product\.product\.marketname|ro\.product\.model)=" "$prop" 2>/dev/null | head -n 1 | cut -d'=' -f2 | tr -d '\r\n')
            if [ -n "$val" ] && [ "$val" != "Xiaomi Device" ]; then
                DEVICE_MARKET_NAME="$val"
                break
            fi
        fi
    done
fi

[ -z "$DEVICE_MARKET_NAME" ] && DEVICE_MARKET_NAME="Xiaomi Device"

# Cập nhật đồng bộ vào cả 2 file
echo "$DEVICE_MARKET_NAME" > "$work_dir/bin/ddevice/device_name.txt"
echo "$DEVICE_MARKET_NAME" > "$work_dir/bin/ddevice/name_devices.txt"

# KHÔNG ghi đè ro.product.*.model bằng market name.
#
# "model" là mã phần cứng (2510DRK44C), "market name" là tên bán ra
# (REDMI K90). Trước đây build ghi market name vào cả 4 prop model, hậu quả:
#   - Build.MODEL sai, nên trình cài đặt hiện "XIAOMI REDMI 2510DRK44C" lẫn
#     lộn thay vì mã máy
#   - ro.product.model_for_attestation vẫn là mã gốc -> hai bên lệch nhau
#   - Settings vẫn hiện đúng tên máy vì nó đọc ro.product.marketname, không
#     đọc model. Nên bỏ phần ghi đè này không mất gì.
find "$work_dir/build/baserom/images/" -type f -name "*.prop" | while read -r f; do
    sed -i "/^ro\.product\.marketname=/d" "$f"
    echo "ro.product.marketname=$DEVICE_MARKET_NAME" >> "$f"

    sed -i "/^ro\.market\.name=/d" "$f"
    echo "ro.market.name=$DEVICE_MARKET_NAME" >> "$f"
done

# ----> FIX LỖI ĐÓNG GÓI REPACK (NHẬN DIỆN A/B DEVICE CHO HYPEROS 3) <----
info "Đang đồng bộ lại prop để Pack ROM không bị lỗi..."

# vendor đã được kiểm tra tồn tại ở trên, chỉ cần đảm bảo có build.prop và cờ A/B
if [ ! -f "$work_dir/build/baserom/images/vendor/build.prop" ]; then
    if [ -f "$work_dir/build/baserom/images/vendor/etc/build.prop" ]; then
        cp "$work_dir/build/baserom/images/vendor/etc/build.prop" "$work_dir/build/baserom/images/vendor/build.prop"
    else
        echo "ro.build.ab_update=true" > "$work_dir/build/baserom/images/vendor/build.prop"
    fi
fi

if ! grep -q "ro.build.ab_update=true" "$work_dir/build/baserom/images/vendor/build.prop"; then
    echo "ro.build.ab_update=true" >> "$work_dir/build/baserom/images/vendor/build.prop"
fi

# ----> THÊM PROP TÙY CHỈNH <----
info "Đang thêm prop persist.sys.zk.multi=1..."
for f in \
    "$work_dir/build/baserom/images/system/system/build.prop" \
    "$work_dir/build/baserom/images/product/etc/build.prop"; do
    if [ -f "$f" ]; then
        sed -i '/^persist\.sys\.zk\.multi=/d' "$f"
        # đảm bảo file kết thúc bằng xuống dòng trước khi thêm
        [ -n "$(tail -c1 "$f")" ] && echo "" >> "$f"
        echo "persist.sys.zk.multi=1" >> "$f"
    fi
done

find "$work_dir/build/baserom/images/" -exec touch -t 200901010000.00 {} + 2> /dev/null || true
