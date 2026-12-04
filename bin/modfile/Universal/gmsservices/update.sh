work_dir=$(pwd)
source "$work_dir/functions.sh"
rom_os=$(cat $work_dir/bin/ddevice/rom_os.txt)
androidVER=$(cat $work_dir/bin/ddevice/androidver.txt)
regionTYPE=$(cat $work_dir/bin/ddevice/device_type.txt)
MAIN_FOLDER="$work_dir/build/baserom/images"

if [[ $regionTYPE == "China" ]]; then 
  # ---- Thay GMS APEX (tùy chọn) ------------------------------------------
  # GMS core KHÔNG nằm trong repo. Base ROM (OS4 China) đã có sẵn
  # product/apex/com.google.android.gmssystem.prodvic.apex (155 MB, ký GOOGPLAY).
  # Muốn dùng bộ GMS khác thì thả file .apex vào gmsservices/apex/ - mod này ghi
  # đè lên đúng file tương ứng trong base (tìm theo tên gói trong manifest, nên
  # tên file không cần trùng).
  #
  # Kiểm tra TRƯỚC khi ghi: APEX sai chữ ký hoặc version thấp hơn base sẽ bị hệ
  # thống từ chối lúc mount, và khi đó GMS biến mất khỏi máy (Play Store, Maps,
  # Play Services chết). Phải để build đỏ trên runner, không phải để người dùng
  # phát hiện sau khi flash.
  APEX_SRC="$work_dir/bin/modfile/Universal/gmsservices/apex"
  if [ -d "$APEX_SRC" ]; then
    for cand in "$APEX_SRC"/*.apex; do
      [ -f "$cand" ] || continue
      res=$(python3 "$work_dir/bin/modfile/Universal/gmsservices/apex_check.py" \
              --candidate "$cand" --base-dir "$MAIN_FOLDER/product/apex" 2>&1)
      rc=$?
      if [ "$rc" -ne 0 ]; then
        error "GMS APEX $(basename "$cand") bị từ chối: $res"
        error "Bỏ file này khỏi gmsservices/apex/ hoặc thay bằng bản hợp lệ."
        exit 1
      fi
      apex_target=$(printf '%s' "$res" | cut -d'|' -f2)
      cp -f "$cand" "$apex_target"
      mods "GMS APEX: thay $(basename "$apex_target") - $(printf '%s' "$res" | cut -d'|' -f4) >= base $(printf '%s' "$res" | cut -d'|' -f5)"
    done
  fi

  # Google (Velvet) KHÔNG tải ở đây. Bản tải từ release ngoài là APK đơn, không có
  # config split, nên nếu đặt vào product/priv-app/GoogleVelvet thì manifest khai
  # requiredSplitTypes mà thiếu split -> PackageManager từ chối cả gói.
  # Mod GApps_Preinstall (từng đặt sẵn Velvet kèm split) đã bị bỏ, nên Velvet không
  # còn trong ROM: người dùng cài từ Play. Play Store thì vẫn ở product/priv-app/
  # Phonesky ngay bên dưới, do chính mod này chép vào.
  cp -rf $work_dir/bin/modfile/Universal/gmsservices/product/* $work_dir/build/baserom/images/product/
  cp -rf $work_dir/bin/modfile/Universal/gmsservices/system_ext/* $work_dir/build/baserom/images/system_ext/
  echo "ro.miui.has_gmscore=1" >> $work_dir/build/baserom/images/system/system/build.prop
  # maps: repo chỉ còn bộ A17 (lấy từ ROM OS4/A17 thật - annibale,
  # OS4.0.6.0.XPKCNXM). Bộ A13/A14/A15 đã xoá cùng các nhánh Android cũ, nên
  # KHÔNG còn fallback "dùng A15 cho chắc": thiếu đúng bộ là lỗi, phải biết ngay.
  if [ -d "$work_dir/bin/modfile/Universal/gmsservices/maps/A${androidVER}/framework" ]; then
    cp -rf "$work_dir/bin/modfile/Universal/gmsservices/maps/A${androidVER}/framework" "$work_dir/build/baserom/images/product/"
  else
    warn "GMS maps: không có bộ cho Android $androidVER (chỉ còn A17) - bỏ qua phần maps"
  fi
  mods "Added GMS Done"
else
  mods "Detected Xiaomi Global ROM!Skipped Added GMS."
fi
