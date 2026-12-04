#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Ẩn card "thông số" (CPU/RAM/pin) CHỈ ở trang "Thiết bị của tôi".

Vì sao có file này thay cho hideDeviceParams.ini
------------------------------------------------
Bản .ini cũ neo vào đúng một dòng:

    invoke-virtual/range {v2 .. v7}, ...->showGridView(...)V

Số thanh ghi là thứ trình biên dịch tự chọn. Base 4.0.6.0 dùng {v2 .. v7},
base 4.0.7.0 biên dịch lại Settings.apk và dùng bộ khác -> không khớp ->
strRep không sửa gì -> bản vá mất im lặng (build #163, #164).

Ở đây bám vào thứ KHÔNG đổi: lệnh gọi `showGridView` của presenter, bất kể
thanh ghi nào, bất kể invoke-virtual / invoke-virtual/range / dạng liệt kê.

Thanh ghi được suy ra từ chính lệnh gọi:
    invoke-virtual/range {v2 .. v7}   -> receiver v2, View v3
    invoke-virtual {v1, v2, ...}      -> receiver v1, View v2
Receiver chết ngay sau lệnh gọi nên dùng nó làm thanh ghi tạm cho hằng 0x8;
View là thanh ghi kế tiếp. Đúng cách bản .ini cũ làm với v2/v3, chỉ là không
còn viết cứng số.

Vì sao vá ở MiuiMyDeviceSettings$2 mà không vá presenter
--------------------------------------------------------
showGridView() được gọi từ HAI nơi:
  - MiuiMyDeviceSettings$2        -> trang "Thiết bị của tôi"   (ẩn card)
  - MiuiMyDeviceDetailSettings$1  -> trang "Thông tin và thông số chi tiết"
                                     (PHẢI giữ card: tên máy, chip, ram...)
Sửa trong presenter sẽ ẩn cả hai trang - đúng lỗi đã gặp ở build 2d8f92e.

Mã thoát
--------
  0  đã chèn
  2  lỗi tham số
  3  không tìm thấy lệnh gọi (in ra các dòng nghi ngờ để log tự trả lời)
  4  đã vá rồi (thấy dấu # BugOS hideDeviceParams)
"""
import re
import sys

MARK = "# BugOS hideDeviceParams"

# Bắt mọi dạng gọi showGridView của presenter, giữ nguyên descriptor thật.
CALL = re.compile(
    r"^(?P<indent>[ \t]*)invoke-(?:virtual|direct)(?:/range)?[ \t]+"
    r"\{(?P<regs>[^}]+)\}[ \t]*,[ \t]*"
    r"Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridView\([^)]*\)V[ \t]*$",
    re.M,
)


def bump(reg):
    """v2 -> v3, p1 -> p2. Trả None nếu không phải dạng đơn giản."""
    m = re.fullmatch(r"([vp])(\d+)", reg)
    if not m:
        return None
    return "%s%d" % (m.group(1), int(m.group(2)) + 1)


def split_regs(txt):
    """Trả (receiver, view) từ nội dung trong cặp ngoặc nhọn."""
    txt = txt.strip()
    if ".." in txt:
        parts = [p.strip() for p in txt.split("..")]
        first = parts[0]
        return first, bump(first)
    parts = [p.strip() for p in txt.split(",")]
    if len(parts) < 2:
        return None, None
    return parts[0], parts[1]


def candidates(text):
    """Các dòng có thể là mốc, để log tự nói vì sao trượt."""
    out = []
    for line in text.splitlines():
        if "showGridView" in line:
            out.append(line.rstrip())
    return out[:6]


def main(argv):
    if len(argv) != 2:
        sys.stderr.write("usage: patch_hide_device_params.py <file.smali>\n")
        return 2

    path = argv[1]
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError as e:
        sys.stderr.write("không đọc được %s: %s\n" % (path, e))
        return 3

    if MARK in text:
        return 4

    m = CALL.search(text)
    if not m:
        sys.stderr.write(
            "không thấy lệnh gọi DeviceBasicInfoPresenter->showGridView(...)V trong %s\n"
            % path
        )
        cands = candidates(text)
        if cands:
            sys.stderr.write("  các dòng có 'showGridView' trong file:\n")
            for line in cands:
                sys.stderr.write("    %s\n" % line)
        else:
            sys.stderr.write(
                "  file không nhắc 'showGridView' lần nào - callback có thể đã đổi tên\n"
            )
        return 3

    indent = m.group("indent")
    receiver, view = split_regs(m.group("regs"))
    if not receiver or not view:
        sys.stderr.write("không đọc được thanh ghi trong: %s\n" % m.group(0).strip())
        return 3

    injected = (
        "%s\n"
        "\n"
        "%s%s\n"
        "%s# Ẩn card thông số ở trang này thôi; trang chi tiết vẫn giữ.\n"
        "%sconst/16 %s, 0x8\n"
        "\n"
        "%sinvoke-virtual {%s, %s}, Landroid/view/View;->setVisibility(I)V"
        % (
            m.group(0).rstrip(),
            indent, MARK,
            indent,
            indent, receiver,
            indent, view, receiver,
        )
    )

    text = text[: m.start()] + injected + text[m.end():]
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)

    print("%s %s" % (receiver, view))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
