#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Ẩn card "thông số" (CPU/RAM/pin) CHỈ ở trang "Thiết bị của tôi".

Vì sao có file này thay cho hideDeviceParams.ini
------------------------------------------------
Bản .ini cũ neo vào đúng một dòng:

    invoke-virtual/range {v2 .. v7}, ...->showGridView(...)V

Số thanh ghi là thứ trình biên dịch tự chọn. Base 4.0.6.0 dùng {v2 .. v7},
base 4.0.7.0 biên dịch lại Settings.apk và dùng bộ khác -> không khớp -> bản
vá mất im lặng (build #163).

Vì sao không còn tìm đúng file MiuiMyDeviceSettings$2.smali
-----------------------------------------------------------
Lần sửa thứ hai vẫn hỏng, log build #165 nói:

    không thấy lệnh gọi ...->showGridView(...)V trong
    .../com/android/settings/device/MiuiMyDeviceSettings$2.smali
    file không nhắc 'showGridView' lần nào - callback có thể đã đổi tên

File đó TỒN TẠI nhưng không gọi showGridView. Lý do: "$2" cũng là số do trình
biên dịch đặt cho lớp ẩn danh. Thêm/bớt một listener trong MiuiMyDeviceSettings
là số thứ tự xô lệch, và callback click giờ có thể là $1, $3, hoặc đã dồn vào
lớp ngoài.

Nên bây giờ không đoán tên file nữa: quét cả cây smali, tìm MỌI chỗ gọi
showGridView, rồi chỉ vá những file thuộc họ MiuiMyDeviceSettings (trang "Thiết
bị của tôi"). Tuyệt đối không đụng MiuiMyDeviceDetailSettings - đó là trang
"Thông tin và thông số chi tiết", nơi card CPU/RAM PHẢI còn.

Thanh ghi được suy ra từ chính lệnh gọi:
    invoke-virtual/range {v2 .. v7}   -> receiver v2, View v3
    invoke-virtual {v1, v2, ...}      -> receiver v1, View v2
Receiver chết ngay sau lệnh gọi nên dùng nó làm thanh ghi tạm cho hằng 0x8;
View là thanh ghi kế tiếp. Đúng cách bản .ini cũ làm với v2/v3, chỉ là không
còn viết cứng số.

Dùng:  patch_hide_device_params.py <thư mục Settings đã decode>

Mã thoát
--------
  0  đã chèn (stdout: "<file> <receiver> <view>" mỗi dòng)
  2  lỗi tham số
  3  không tìm thấy chỗ nào để vá (stderr liệt kê nghi phạm)
  4  đã vá rồi
"""
import os
import re
import sys

MARK = "# BugOS hideDeviceParams"

# Họ class của trang "Thiết bị của tôi". Khớp cả lớp ngoài và mọi lớp ẩn danh.
HOME_CLASS = re.compile(r"^MiuiMyDeviceSettings(\$.*)?$")
# Trang chi tiết - TUYỆT ĐỐI không vá (chỉ để đọc log cho rõ, không dùng để lọc).
DETAIL_CLASS = re.compile(r"^MiuiMyDeviceDetailSettings(\$.*)?$")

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


def read(path):
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        return f.read()


def write(path, text):
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)


def walk_smali(root):
    for dirpath, _dirs, files in os.walk(root):
        for name in files:
            if name.endswith(".smali"):
                yield os.path.join(dirpath, name)


def patch_file(path):
    """Chèn sau MỌI lệnh gọi showGridView trong file. Trả list (recv, view)."""
    text = read(path)
    hits = list(CALL.finditer(text))
    if not hits:
        return []

    done = []
    # Chèn từ cuối lên để offset của các lệnh phía trước không bị xô.
    for m in reversed(hits):
        receiver, view = split_regs(m.group("regs"))
        if not receiver or not view:
            continue
        indent = m.group("indent")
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
        done.append((receiver, view))

    write(path, text)
    return list(reversed(done))


def main(argv):
    if len(argv) != 2:
        sys.stderr.write("usage: patch_hide_device_params.py <settings-dir>\n")
        return 2
    root = argv[1]
    if not os.path.isdir(root):
        sys.stderr.write("không phải thư mục: %s\n" % root)
        return 3

    already = []
    patched = []
    # Nghi phạm để báo khi không vá được: mọi file nhắc tới call / presenter.
    with_call = []
    with_presenter = []

    for path in walk_smali(root):
        cls = os.path.basename(path)[:-len(".smali")]
        try:
            text = read(path)
        except OSError:
            continue

        if "showGridView" in text:
            with_call.append(cls)
        elif "DeviceBasicInfoPresenter" in text:
            with_presenter.append(cls)

        if not HOME_CLASS.match(cls):
            continue  # kể cả MiuiMyDeviceDetailSettings - không đụng
        if MARK in text:
            already.append(cls)
            continue

        for receiver, view in patch_file(path):
            patched.append((cls, receiver, view))

    if patched:
        for cls, receiver, view in patched:
            print("%s %s %s" % (cls, receiver, view))
        return 0

    if already:
        for cls in already:
            print("%s" % cls)
        return 4

    # Không vá được: nói rõ đã tìm ở đâu và thấy gì, để log tự trả lời.
    sys.stderr.write(
        "không tìm thấy lệnh gọi DeviceBasicInfoPresenter->showGridView(...)V "
        "trong họ class MiuiMyDeviceSettings*\n"
    )
    if with_call:
        sys.stderr.write("  file có 'showGridView' nhưng KHÔNG thuộc họ MiuiMyDeviceSettings:\n")
        for cls in with_call[:10]:
            mark = "  <- trang chi tiết, không được vá" if DETAIL_CLASS.match(cls) else ""
            sys.stderr.write("    %s%s\n" % (cls, mark))
    else:
        sys.stderr.write("  KHÔNG file nào trong Settings nhắc 'showGridView'\n")
        if with_presenter:
            sys.stderr.write("  file có 'DeviceBasicInfoPresenter':\n")
            for cls in with_presenter[:10]:
                sys.stderr.write("    %s\n" % cls)
        else:
            sys.stderr.write("  cũng KHÔNG file nào nhắc 'DeviceBasicInfoPresenter'\n")
    return 3


if __name__ == "__main__":
    sys.exit(main(sys.argv))
