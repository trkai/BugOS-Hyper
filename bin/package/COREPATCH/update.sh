#!/bin/bash
# SPDX-License-Identifier: GPL-3.0
# ---------------------------------------------------------------------------
# COREPATCH dispatcher - bypass verify chữ ký APK trong framework.jar.
#
# Mỗi phiên bản Android có một thư mục riêng, entry point luôn là patch.sh:
#
#   12/13 -> A13/patch.sh   (MIUI 13 / MIUI 14; patcher A13 xử lý "A13 or lower")
#   14    -> A14/patch.sh   (OS1)
#   15    -> A15/patch.sh   (OS2)
#   16    -> A16/patch.sh   (OS3)
#   17    -> A17/patch.sh   (OS4)
#
# KHÔNG thêm nhánh "khác thì bỏ qua": thiếu bypass chữ ký thì mọi APK đã mod
# (kể cả bộ de-China ở PRECHINAFIX) bị PackageManager từ chối nạp với lý do sai
# chữ ký -> ROM không boot được. Thà dừng sớm và nói rõ.
# ---------------------------------------------------------------------------
work_dir=$(pwd)
source "$work_dir/functions.sh"
AndroidVER=$(cat $work_dir/bin/ddevice/androidver.txt 2>/dev/null | tr -d '\r\n ')

case "${AndroidVER%%.*}" in
    17) bash $work_dir/bin/package/COREPATCH/A17/patch.sh ;;
    16) bash $work_dir/bin/package/COREPATCH/A16/patch.sh ;;
    15) bash $work_dir/bin/package/COREPATCH/A15/patch.sh ;;
    14) bash $work_dir/bin/package/COREPATCH/A14/patch.sh ;;
    13|12) bash $work_dir/bin/package/COREPATCH/A13/patch.sh ;;
    *)
        error "COREPATCH: không có patcher cho Android '$AndroidVER' - DỪNG"
        error "Hỗ trợ: 12/13 (MIUI13-14), 14 (OS1), 15 (OS2), 16 (OS3), 17 (OS4)."
        exit 1
        ;;
esac
