#!/bin/bash
# ---------------------------------------------------------------------------
# COREPATCH - Android 13 (MIUI 14). Bypass verify chữ ký APK trong 4 jar hệ thống.
#
# Bản port từ nothingsvn_xiaomi-toolbuild. Khác bản gốc ở 3 điểm an toàn:
#
#   1. THIẾU JAR -> DỪNG. Bản gốc lặng lẽ bỏ qua, rồi bước đóng gói in
#      "Success" cho một jar chưa hề được vá.
#   2. BỘ VÁ LỖI -> DỪNG. Bản gốc chạy `python3 ... > /dev/null 2>&1`, nuốt cả
#      traceback: một crash giữa đường để lại cây smali vá dở, vẫn được đóng
#      gói và in "Success".
#   3. KHÔNG KHỚP ANCHOR -> DỪNG. Anchor sinh từ jar MIUI 14; nếu ROM đổi cấu
#      trúc thì không method nào bị sửa. Bản gốc vẫn in "Success".
#
# Cả 3 trường hợp trên đều cho ra ROM KHÔNG có signature bypass -> bootloop.
# Thà dừng với lý do rõ ràng (xem log trong jar_temp/<jar>.patch.log).
# ---------------------------------------------------------------------------
dir=$(pwd)
source "$dir/functions.sh"

PATCHER_DIR="$dir/bin/package/COREPATCH/A13"

if [[ ! -d $dir/jar_temp ]]; then
	mkdir -p $dir/jar_temp
fi

get_file_dir() {
	if [[ $1 ]]; then
		sudo find $dir/build/baserom/images/ -name "$1"
	else
		return 0
	fi
}

# Đếm số điểm vá THẬT SỰ đã sửa, đọc từ log của bộ vá.
# Chỉ tính dấu hiệu "đã tìm thấy và đã thay thân method/chuỗi đích".
# KHÔNG tính "Found file"/"Replacing string in file"/"Modifying file": ba dòng
# đó in ra cả khi file tồn tại nhưng anchor không khớp.
count_patch_hits() {
	grep -c -E \
		'Modifying method body for|Found pattern in file|Found target line|Modifying (compareSignatures|notAllowCaptureDisplay|checkSysAppCrack|checkAppSignature) method' \
		"$1" 2>/dev/null | tr -d '\r\n '
}

run_patcher() {
	local jar="$1" script="$2"
	local log="$dir/jar_temp/${jar}.patch.log"
	local rc=0 hits

	if [[ ! -f $script ]]; then
		error "COREPATCH: thiếu bộ vá $script - DỪNG"
		exit 1
	fi

	python3 "$script" >"$log" 2>&1 || rc=$?
	if [[ $rc -ne 0 ]]; then
		error "COREPATCH: bộ vá $jar lỗi (mã $rc) - DỪNG"
		while IFS= read -r l; do error "  $l"; done < <(tail -n 15 "$log")
		exit 1
	fi

	hits=$(count_patch_hits "$log")
	if [[ ${hits:-0} -eq 0 ]]; then
		error "COREPATCH: $jar không khớp anchor nào - DỪNG"
		error "  Anchor sinh từ MIUI 14. Log đầy đủ: jar_temp/${jar}.patch.log"
		while IFS= read -r l; do error "  $l"; done < <(tail -n 15 "$log")
		exit 1
	fi

	debug "COREPATCH: $jar - $hits điểm vá"
}

jar_util()
{
    cd "$dir"
    #binary
    if [[ $3 == "fw" ]]; then
        bak="java -jar $dir/bin/apktool/baksmaliv2.jar d --api 33"
        sma="java -jar $dir/bin/apktool/smaliv2.jar a --api 33"
    fi

    if [[ $1 == "d" ]]; then
        patch "Patching $2 : "

        # head -n 1: nếu find khớp nhiều bản (một số ROM có bản sao trong
        # system_ext), chuỗi nhiều dòng sẽ làm `cp` lỗi và bước sau báo sai
        # thành "không khớp anchor". Lấy bản đầu tiên.
        file_path=$(get_file_dir "$2" | head -n 1)
        if [[ -z $file_path ]]; then
            error "COREPATCH: ROM không có $2 - DỪNG (thiếu file này thì không thể bypass chữ ký)"
            exit 1
        fi
        sudo cp "$file_path" "$dir/jar_temp"
        sudo chown $(whoami) "$dir/jar_temp/$2"
        unzip "$dir/jar_temp/$2" -d "$dir/jar_temp/$2.out"  >/dev/null 2>&1
        if [[ -d $dir/jar_temp/"$2.out" ]]; then
            rm -rf "$dir/jar_temp/$2"
            for dex in $(find "$dir/jar_temp/$2.out" -maxdepth 1 -name "*dex" ); do
                if [[ $4 ]]; then
                    if [[ ! "$dex" == *"$4"* ]]; then
                        $bak "$dex" -o "$dex.out"
                        [[ -d "$dex.out" ]] && rm -rf "$dex"
                    fi
                else
                    $bak "$dex" -o "$dex.out"
                    [[ -d "$dex.out" ]] && rm -rf "$dex"
                fi
            done
        fi
    else
        if [[ $1 == "a" ]]; then
            if [[ -d $dir/jar_temp/$2.out ]]; then
                cd "$dir/jar_temp/$2.out"
                for fld in $(find -maxdepth 1 -name "*.out" ); do
                    if [[ $4 ]]; then
                        if [[ ! "$fld" == *"$4"* ]]; then
                            $sma "$fld" -o "$(echo ${fld//.out})"
                            [[ -f "$(echo ${fld//.out})" ]] && rm -rf "$fld"
                        fi
                    else
                        $sma "$fld" -o "$(echo ${fld//.out})"
                        [[ -f "$(echo ${fld//.out})" ]] && rm -rf "$fld"
                    fi
                done
                7za a -tzip -mx=0 "$dir/jar_temp/$2_notal" "$dir/jar_temp/$2.out/." >/dev/null 2>&1
                zipalign 4 "$dir/jar_temp/$2_notal" "$dir/jar_temp/$2"
                if [[ -f $dir/jar_temp/$2 ]]; then
                    sudo cp -rf "$dir/jar_temp/$2" "$(get_file_dir "$2")"
                    patch "$2 Success"
                    rm -rf "$dir/jar_temp/$2.out" "$dir/jar_temp/$2_notal"
                else
                    # Không đóng gói lại được = jar gốc vẫn chưa vá. Dừng, không
                    # đi tiếp để tạo ROM thiếu bypass.
                    error "COREPATCH: đóng gói lại $2 thất bại - DỪNG"
                    exit 1
                fi
            fi
        fi
    fi
}

Patch_Framework () {
    jar_util d 'framework.jar' fw 0 10
    run_patcher 'framework.jar' "$PATCHER_DIR/framework_patch.py"
    jar_util a 'framework.jar' fw 0 10
}

Patch_SV () {
    jar_util d 'services.jar' fw 0 10
    run_patcher 'services.jar' "$PATCHER_DIR/services_patch.py"
    jar_util a 'services.jar' fw 0 10
}

Patch_Miuisv () {
    jar_util d 'miui-services.jar' fw 0 10
    run_patcher 'miui-services.jar' "$PATCHER_DIR/miui_service_patch.py"
    jar_util a 'miui-services.jar' fw 0 10
}

Patch_MiuiFramework () {
    jar_util d 'miui-framework.jar' fw 0 10
    run_patcher 'miui-framework.jar' "$PATCHER_DIR/miui_frw_patch.py"
    jar_util a 'miui-framework.jar' fw 0 10
}

Patch_Framework
Patch_SV
Patch_Miuisv
Patch_MiuiFramework
