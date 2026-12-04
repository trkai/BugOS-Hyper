#!/bin/bash
# SPDX-License-Identifier: GPL-3.0

export DEBIAN_FRONTEND=noninteractive
sudo apt purge -y firefox
# Không chạy `apt upgrade`: kernel mới + mkinitramfs sẽ hết chỗ trên root fs (maximize-build-space)
sudo apt update -y
sudo apt install -y software-properties-common
sudo add-apt-repository -y ppa:ubuntu-toolchain-r/test
sudo apt update -y
sudo apt install -y aria2 jq rclone sshpass python-is-python3 wget python3 lz4 xz-utils device-tree-compiler zlib1g-dev gcc g++ libc6 libstdc++6 python3-pip dialog libgtk-3-dev aapt busybox zip erofs-utils unzip p7zip-full zipalign zstd bc android-sdk-libsparse-utils xmlstarlet
pip3 install --no-cache-dir ConfigObj telebot setuptools

# rclone từ apt của Ubuntu là bản 1.60 (2022). Bản này xử lý 429 của Google
# Drive kém hơn nhiều so với bản mới và hay bị trả về trang HTML
# "your computer or network may be sending automated queries" - đúng lỗi đã
# gặp khi upload ROM. Ưu tiên binary chính thức; tải hỏng thì giữ bản apt
# (file này không có set -e nên build vẫn đi tiếp).
if curl -fsSL --max-time 120 -o /tmp/rclone.zip https://downloads.rclone.org/rclone-current-linux-amd64.zip; then
    if unzip -q -o /tmp/rclone.zip -d /tmp/rclone_unzip \
        && sudo install -m 0755 /tmp/rclone_unzip/rclone-*/rclone /usr/local/bin/rclone; then
        # HOME=/tmp: setup.sh chạy bằng sudo, để rclone tạo ~/.config/rclone
        # trong $HOME thật thì thư mục đó thuộc root và bước upload sau
        # (chạy bằng user runner) sẽ bị "Permission denied".
        echo "rclone: dùng bản chính thức $(HOME=/tmp rclone version | head -n 1)"
    else
        echo "rclone: giải nén/cài bản chính thức thất bại - giữ bản apt"
    fi
else
    echo "rclone: không tải được bản chính thức - giữ bản apt"
fi

sudo apt clean && sudo rm -rf /var/lib/apt/lists/*