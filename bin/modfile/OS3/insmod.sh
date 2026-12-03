work_dir=$(pwd)
source "$work_dir/functions.sh"

# Mod riêng cho OS3 nằm trong bin/modfile/OS3/. Hiện thư mục RỖNG: OS3 chỉ cần
# build được như OS4, không kèm modfile nào. dispatch_mods tự bỏ qua khi không
# có mod, nên build không in dòng "Starting..." vô nghĩa.
rom_os=$(cat "$work_dir/bin/ddevice/rom_os.txt" 2>/dev/null | tr -d '\r\n ')
if [[ "$rom_os" != "OS3" ]]; then
    exit 0
fi

dispatch_mods "$work_dir/bin/modfile/OS3" "insmod" "Áp mod OS3"
