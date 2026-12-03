#!/bin/bash
# SPDX-License-Identifier: GPL-3.0
# ---------------------------------------------------------------------------
# COREPATCH dispatcher - bypass verify chữ ký APK trong framework.jar.
#
# Mỗi phiên bản Android có bộ patcher riêng. A13-A16 port từ
# nothingsvn_xiaomi-toolbuild; A17 là nhánh riêng của repo này.
#
#   12/13 -> A13/Penguin13.sh   (MIUI 13 / MIUI 14; "A13 or lower")
#   14    -> A14/Penguin14.sh   (OS1)
#   15    -> A15/Penguin15.sh   (OS2)
#   16    -> A16/Penguin16.sh   (OS3)
#   17    -> jar_patcher_a17.sh (OS4)
#
# KHÔNG thêm nhánh "khác thì bỏ qua": thiếu bypass chữ ký thì mọi APK đã mod
# (kể cả bộ de-China ở PRECHINAFIX) bị PackageManager từ chối nạp với lý do sai
# chữ ký -> ROM không boot được. Thà dừng sớm và nói rõ.
# ---------------------------------------------------------------------------
work_dir=$(pwd)
source "$work_dir/functions.sh"
AndroidVER=$(cat $work_dir/bin/ddevice/androidver.txt 2>/dev/null | tr -d '\r\n ')

case "${AndroidVER%%.*}" in
    17)
        # A17: patcher riêng của repo, API 37, fail-fast
        bash $work_dir/bin/package/COREPATCH/jar_patcher_a17.sh
        ;;
    16)
        # A16 (OS3): patcher gốc, cùng họ với A17
        bash $work_dir/bin/package/COREPATCH/A16/Penguin16.sh
        ;;
    15)
        # A15 (OS2)
        bash $work_dir/bin/package/COREPATCH/A15/Penguin15.sh
        ;;
    14)
        # A14 (OS1)
        bash $work_dir/bin/package/COREPATCH/A14/Penguin14.sh
        ;;
    13|12)
        # A13 và A12 (MIUI 14 / MIUI 13) - Penguin13 xử lý "A13 or lower"
        bash $work_dir/bin/package/COREPATCH/A13/Penguin13.sh
        ;;
    *)
        error "COREPATCH: không có patcher cho Android '$AndroidVER' - DỪNG"
        error "Hỗ trợ: 12/13 (MIUI13-14), 14 (OS1), 15 (OS2), 16 (OS3), 17 (OS4)."
        exit 1
        ;;
esac
