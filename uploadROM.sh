#!/bin/bash
work_dir=$(pwd)
source "$work_dir/functions.sh"

os_type=$(cat $work_dir/bin/ddevice/os_type.txt 2>/dev/null | tr -d '\r\n')
base_rom_code=$(cat $work_dir/bin/ddevice/base_rom_code.txt 2>/dev/null | tr -d '\r\n')
androidVER=$(cat $work_dir/bin/ddevice/androidver.txt 2>/dev/null | tr -d '\r\n')
rom_os=$(cat $work_dir/bin/ddevice/rom_os.txt 2>/dev/null | tr -d '\r\n')
regionTYPE=$(cat $work_dir/bin/ddevice/device_type.txt 2>/dev/null | tr -d '\r\n')
baserom_type=$(cat $work_dir/bin/ddevice/romtype.txt 2>/dev/null | tr -d '\r\n')

# ƯU TIÊN LẤY CODENAME CHUẨN ĐÃ ĐƯỢC XỬ LÝ
device_f=$(cat $work_dir/bin/ddevice/device_f.txt 2>/dev/null | tr -d '\r\n ' | tr '[:upper:]' '[:lower:]')
if [[ -z "$device_f" || "$device_f" == "missi" || "$device_f" == "miproduct" || "$device_f" == "mivendor" || "$device_f" == "product" ]]; then
    device_f=$(cat $work_dir/bin/ddevice/device_code.txt 2>/dev/null | tr -d '\r\n ' | tr '[:upper:]' '[:lower:]')
fi
device_code="$device_f"

if [[ $(git branch --show-current 2>/dev/null) == "beta" ]]; then
    polyxver="$(cat Version 2>/dev/null | tr -d '\r\n')"
    status="Development"
else
    polyxver="$(cat Version 2>/dev/null | tr -d '\r\n')"
    status="Official"
fi

# ========================================================
# LOGIC NHẬN DIỆN HỆ ĐIỀU HÀNH CHUẨN XÁC 100%
if [[ "$base_rom_code" == OS* ]]; then
    true_os="HyperOS"
else
    true_os="MIUI"
fi

os_type=$true_os
# ========================================================

target_out_dir="$work_dir/out/${os_type}_${device_f}_${base_rom_code}"
mkdir -p "$target_out_dir/images/"

repack "Compressing super.img"
if [ -f "$work_dir/build/baserom/images/super.img" ]; then
    zstd --rm $work_dir/build/baserom/images/super.img -o $work_dir/build/baserom/images/super.img.zst > /dev/null 2>&1
elif [ -f "$work_dir/build/baserom/super.img" ]; then
    zstd --rm $work_dir/build/baserom/super.img -o $work_dir/build/baserom/images/super.img.zst > /dev/null 2>&1
fi

repack "Generating flashing script"
# Gom file ảnh hệ thống theo từng kiểu ROM nguồn
if [[ ${baserom_type} == 'payload' ]]; then
    mv -f $work_dir/build/baserom/images/super.img.zst "$target_out_dir/" 2>/dev/null || true
    mv -f $work_dir/build/baserom/images/*.img "$target_out_dir/images/" 2>/dev/null || true
elif [[ ${baserom_type} == 'br' ]]; then
    mv -f $work_dir/build/baserom/firmware-update/* "$target_out_dir/images/" 2>/dev/null || true
    mv -f $work_dir/build/baserom/images/super.img.zst "$target_out_dir/" 2>/dev/null || true
else
    # Nhánh cho Xiaomi.eu hoặc các bản build trích xuất super.img
    mv -f $work_dir/build/baserom/images/super.img.zst "$target_out_dir/" 2>/dev/null || true
    # Chuyển toàn bộ các partition img đi kèm (boot, dtbo, vendor_boot, cust...)
    find $work_dir/build/baserom/ -maxdepth 2 -type f -name "*.img" -exec mv -f {} "$target_out_dir/images/" \; 2>/dev/null || true
fi

# Generate dynamic script flash
cp -rf $work_dir/bin/script2flash/META-INF "$target_out_dir/"
# Bỏ hẳn recovery installer: chỉ cho flash qua fastboot.
rm -rf "$target_out_dir/META-INF/com"
rm -f "$target_out_dir/META-INF/updater-script"
cp -rf $work_dir/bin/script2flash/*.bat "$target_out_dir/" 2>/dev/null || true
cp -rf $work_dir/bin/script2flash/*.sh "$target_out_dir/" 2>/dev/null || true

# Ép CRLF cho .bat / .cmd: CI checkout trên Linux trả LF (do `* text=auto`),
# mà cmd.exe gặp .bat LF-only sẽ parse sai từng dòng -> installer không chạy.
for _b in "$target_out_dir"/*.bat "$target_out_dir"/*.cmd; do
    [ -f "$_b" ] || continue
    sed -i 's/\r$//' "$_b" 2>/dev/null || true
    sed -i 's/$/\r/' "$_b" 2>/dev/null || true
done
unset _b

# Ngược lại: .sh phải là LF thuần, CRLF ở shebang làm Linux báo "bad interpreter".
for _s in "$target_out_dir"/*.sh; do
    [ -f "$_s" ] || continue
    sed -i 's/\r$//' "$_s" 2>/dev/null || true
done
unset _s

# cust.img: chỉ dùng bản mẫu trong repo khi ROM không có cust thật.
#
# Bản mẫu chỉ 2 MB. Trước đây `cp -rf` chạy SAU bước mv nên nó đè lên cust.img
# thật vừa giải nén từ base ROM (build.sh: simg2img cust.img.* -> images/cust.img),
# tức là máy nhận một cust rỗng thay vì cust của ROM gốc.
if [ ! -f "$target_out_dir/images/cust.img" ]; then
    cp -rf $work_dir/bin/script2flash/cust.img "$target_out_dir/images/" 2>/dev/null || true
fi

mkdir -p "$target_out_dir/META-INF/Data"
echo "$device_f" > "$target_out_dir/META-INF/Data/DeviceCode"

# Cổng active serial: ghi cấu hình vào package để installer đọc lúc flash.
ACT_ON=$(grep -m1 '^activation_enabled=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
ACT_URL=$(grep -m1 '^activation_api_url=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2- | tr -d '" \r\n')
ACT_KEY=$(grep -m1 '^activation_public_key=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2- | tr -d '" \r\n')
if [ "$ACT_ON" = "true" ]; then
    [ -z "$ACT_URL" ] && { echo "LỖI: activation_api_url trống nhưng activation_enabled=true" >&2; exit 1; }
    [ -z "$ACT_KEY" ] && { echo "LỖI: activation_public_key trống nhưng activation_enabled=true" >&2; exit 1; }
    case "$ACT_URL" in
        *REPLACE-ME*) echo "LỖI: activation_api_url vẫn là placeholder. Deploy Worker rồi cập nhật config.env." >&2; exit 1 ;;
    esac
    echo "1" > "$target_out_dir/META-INF/Data/ActivationRequired"
    echo "$ACT_URL" > "$target_out_dir/META-INF/Data/ActivationURL"
    echo "$ACT_KEY" > "$target_out_dir/META-INF/Data/ActivationKey"
else
    echo "0" > "$target_out_dir/META-INF/Data/ActivationRequired"
fi

# Mã hóa image theo build key: chỉ installer đã active mới xin được key.
build_date=$(TZ=Asia/Ho_Chi_Minh date +%d%m%Y)
BUILD_ID="${device_code}_${base_rom_code}_${build_date}"
BUILD_ID=$(printf '%s' "$BUILD_ID" | tr -c 'A-Za-z0-9._-' '_')
echo "$BUILD_ID" > "$target_out_dir/META-INF/Data/BuildID"

IMG_ENC=$(grep -m1 '^image_encryption_enabled=' "$work_dir/config.env" 2>/dev/null | cut -d= -f2 | tr -d ' \r\n')
if [ "$IMG_ENC" = "true" ]; then
    [ "$ACT_ON" = "true" ] || { echo "LỖI: image_encryption_enabled=true nhưng activation_enabled=false" >&2; exit 1; }
    IMG_MASTER="${IMAGE_MASTER_KEY:-}"
    [ -z "$IMG_MASTER" ] && { echo "LỖI: thiếu biến môi trường IMAGE_MASTER_KEY" >&2; exit 1; }

    case "$(uname -s 2>/dev/null)" in
        MINGW*|MSYS*|CYGWIN*) CRYPT="$work_dir/bin/script2flash/META-INF/bin/activation-client.exe" ;;
        Darwin*)
            if [ "$(uname -m 2>/dev/null)" = "arm64" ]; then
                CRYPT="$work_dir/bin/script2flash/META-INF/bin/activation-client-mac-arm64"
            else
                CRYPT="$work_dir/bin/script2flash/META-INF/bin/activation-client-mac"
            fi
            ;;
        *) CRYPT="$work_dir/bin/script2flash/META-INF/bin/activation-client-linux" ;;
    esac
    [ -f "$CRYPT" ] || { echo "LỖI: không thấy công cụ mã hóa: $CRYPT" >&2; exit 1; }
    chmod +x "$CRYPT" 2>/dev/null || true

    # Dọn .enc còn sót từ lần build trước để tránh zip trộn key/BuildID cũ.
    find "$target_out_dir" -type f -name '*.enc' -delete 2>/dev/null || true

    for f in "$target_out_dir"/images/* "$target_out_dir"/super.img "$target_out_dir"/*.img.zst; do
        [ -f "$f" ] || continue
        case "$f" in *.enc) continue ;; esac
        rel="${f#$target_out_dir/}"
        "$CRYPT" encrypt --master-key "$IMG_MASTER" --build-id "$BUILD_ID" \
            --in "$f" --out "$f.enc" --name "$rel" || {
            echo "LỖI: mã hóa thất bại: $rel" >&2
            exit 1
        }
        rm -f "$f"
    done
    echo "1" > "$target_out_dir/META-INF/Data/ImageEncrypted"
else
    echo "0" > "$target_out_dir/META-INF/Data/ImageEncrypted"
fi

repack "Done"

# Định dạng tên file: BugOS_<codename>_<phiên bản os>_<ngày tháng năm>.zip
final_zip_name="BugOS_${device_code}_${base_rom_code}_${build_date}.zip"

find "$target_out_dir" | xargs touch
pushd "$target_out_dir/" || exit
zip -r "$work_dir/out/$final_zip_name" ./*
popd || exit

repack "Build completed"
repack "Output: $(pwd)/out/$final_zip_name"

output_file="out/$final_zip_name"
echo "$final_zip_name" > $work_dir/bin/ddevice/output_zip.txt
