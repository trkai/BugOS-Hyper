#!/bin/bash
# SPDX-License-Identifier: GPL-3.0
# ---------------------------------------------------------------------------
# BootAnimation - thay bootanimation.zip của ROM bằng bản BugOS.
#
# File nguồn phải là bootanimation.zip "trần" (desc.txt + partN/*.png), KHÔNG
# phải module Magisk. desc.txt của bản này là `1156 2510 30` - đúng độ phân
# giải màn hình K90 (annibale), 30 fps, 36 frame chạy một lần.
#
# VÌ SAO KHÔNG ĐOÁN ĐƯỜNG DẪN:
#   ROM khác nhau đặt bootanimation ở chỗ khác nhau (system/media,
#   product/media, system_ext/media). Bản HyperOS này thường ở system/media,
#   nhưng thay vì tin vào ký ức thì ở đây TÌM trong toàn bộ images rồi thay
#   mọi file khớp. Nếu không tìm thấy, mod KHÔNG im lặng: nó liệt kê các thư
#   mục media để biết ROM đặt ở đâu.
#
# VÌ SAO DÙNG `cp -f` CHỨ KHÔNG XOÁ RỒI CHÉP:
#   cp ghi đè lên chính file đích -> giữ nguyên inode, mode và SELinux label
#   mà fspatch.py đã đặt. Xoá rồi chép tạo file mới, phải cấu hình lại
#   fs_config, và quên một dòng là bootanimation mất quyền đọc -> màn hình đen.
# ---------------------------------------------------------------------------
work_dir=$(pwd)
source "$work_dir/functions.sh"

MAIN="$work_dir/build/baserom/images"
SRC="$work_dir/bin/modfile/Universal/BootAnimation/files"

[ -d "$MAIN" ] || { warn "BootAnimation: chưa có images - bỏ qua"; exit 0; }

BA=$(ls "$SRC"/BugOS-bootanimation*.zip 2>/dev/null | head -n 1)
[ -f "$BA" ] || { error "BootAnimation: thiếu file nguồn trong $SRC"; exit 1; }

# Kiểm tra file nguồn đúng định dạng trước khi nhét vào ROM. Một zip hỏng ở
# đây = màn hình đen suốt thời gian boot, rất khó lần ra sau khi flash.
if ! unzip -l "$BA" 2>/dev/null | grep -q "desc.txt"; then
    error "BootAnimation: $(basename "$BA") không có desc.txt - không phải bootanimation.zip"
    exit 1
fi
if ! unzip -l "$BA" 2>/dev/null | grep -qE "part[0-9]+/"; then
    error "BootAnimation: $(basename "$BA") không có thư mục partN/"
    exit 1
fi

# Chỉ lấy file nằm trong một thư mục media, tránh bắt nhầm file test hay bản
# sao trong docs.
#
# Dùng `find -print0` + `read -d ''` chứ KHÔNG `for f in $LIST`: đường dẫn
# build có thể chứa dấu cách (đã gặp thật: ".../WorkBuddy AI/..."), và vòng
# for không quote sẽ tách nó thành nhiều mảnh rồi cp vào đường dẫn rác.
# Vòng while đọc từ process substitution chạy trong shell hiện tại nên `n` và
# `exit 1` vẫn có tác dụng (khác với `find | while` - chạy trong subshell).
size_src=$(stat -c%s "$BA" 2>/dev/null || echo 0)
n=0

while IFS= read -r -d '' f; do
    rel="${f#$MAIN/}"
    old=$(stat -c%s "$f" 2>/dev/null || echo "?")
    cp -f "$BA" "$f" || { error "BootAnimation: không ghi được $rel"; exit 1; }

    # cp có thể "thành công" mà file đích vẫn là symlink hỏng hoặc bị ghi dở.
    new=$(stat -c%s "$f" 2>/dev/null || echo 0)
    if [ "$new" != "$size_src" ]; then
        error "BootAnimation: $rel sai kích thước ($new != $size_src) - DỪNG"
        exit 1
    fi

    mods "BootAnimation: $rel  (${old}B -> ${new}B)"
    n=$((n + 1))
done < <(find "$MAIN" -type f -name 'bootanimation*.zip' -path '*/media/*' -print0 2>/dev/null)

if [ "$n" -eq 0 ]; then
    warn "BootAnimation: không thấy bootanimation*.zip trong images - bỏ qua"
    warn "  các thư mục media hiện có:"
    while IFS= read -r -d '' d; do
        warn "    ${d#$MAIN/}"
    done < <(find "$MAIN" -type d -name media -print0 2>/dev/null)
    exit 0
fi

mods "BootAnimation: đã thay $n file"
