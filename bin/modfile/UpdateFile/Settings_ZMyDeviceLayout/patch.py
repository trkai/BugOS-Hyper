#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Patch Settings My Device layout + OS line + Vietnamese strings.

Usage:
  patch.py <decoded-settings-dir>
  patch.py --merge-vi <decoded-settings-dir> <decoded-overlay-dir>
"""
import re
import sys
from pathlib import Path


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def write(path: Path, text: str) -> None:
    path.write_text(text, encoding="utf-8", newline="\n")


def find_res(root: Path) -> Path:
    """Find the resource root no matter how APKEditor lays it out on this OS."""
    candidates = sorted(root.glob("resources/*/res"))
    candidates += [root / "root" / "res", root / "res"]
    for candidate in candidates:
        if (candidate / "layout" / "device_info_item_kashi.xml").is_file():
            return candidate
    matches = sorted(root.rglob("device_info_item_kashi.xml"))
    if matches:
        return matches[0].parent.parent
    raise SystemExit(f"[X] không tìm thấy device_info_item_kashi.xml trong {root}")


def find_values_res(root: Path, locale: str) -> Path:
    """Find the res dir containing values[-locale]/strings.xml."""
    matches = sorted(root.rglob(f"{locale}/strings.xml"))
    if matches:
        return matches[0].parent.parent
    raise SystemExit(f"[X] không tìm thấy {locale}/strings.xml trong {root}")


def find_smali(root: Path, filename: str) -> Path:
    """Find a smali file wherever the decoder put it.

    APKEditor lays dex sources out differently per APK and per version
    (smali/, smali_classes2/, smali/classes3/, root/smali/...). Hardcoding
    one shape makes the whole patch die with FileNotFoundError on any ROM
    that uses another, and update.sh then silently keeps the stock APK.
    """
    matches = sorted(root.rglob(filename))
    if matches:
        return matches[0]
    dirs = sorted({p.name for p in root.iterdir() if p.is_dir() and "smali" in p.name})
    raise SystemExit(
        f"[X] không tìm thấy {filename} trong {root} (thư mục smali: {dirs or 'không có'})"
    )


def replace_once(path: Path, old: str, new: str, label: str) -> None:
    text = read(path)
    if new in text:
        # "[skip]" cũ đọc lên như "không làm được". Thực ra đây là đã áp rồi -
        # thường vì Settings_ROMInformation chép sẵn layout kashi đã vá vào APK
        # trước mod này. Ghi rõ ra để không phải đi tra lại mỗi lần đọc log.
        print(f"[done] {label} (đã áp trước đó)")
        return
    if old not in text:
        raise SystemExit(f"[X] anchor không khớp: {label} ({path})")
    write(path, text.replace(old, new, 1))
    print(f"[ok] {label}")


def patch_layouts(root: Path) -> None:
    res = find_res(root)

    dev = res / "layout" / "device_info_item_kashi.xml"
    replace_once(
        dev,
        '<com.google.android.material.card.MaterialCardView android:layout_width="fill_parent"\n'
        '                      android:layout_height="wrap_content"\n'
        '                      android:layout_marginBottom="8.0dp"\n'
        '                      android:minHeight="143.0dp"',
        '<com.google.android.material.card.MaterialCardView android:layout_width="fill_parent"\n'
        '                      android:layout_height="fill_parent"\n'
        '                      android:minHeight="128.0dp"',
        "device_info card height",
    )
    text = read(dev)
    m = re.search(r'<TextView[^>]*android:id="@id/summary".*?/>', text, re.S)
    if not m:
        raise SystemExit("[X] anchor không khớp: summary trong device_info_item_kashi.xml")
    block = m.group(0)
    if 'android:ellipsize="end"' in block:
        print("[done] device name single line (đã áp trước đó)")
    else:
        new_block = block
        if 'android:maxLines="1"' in new_block:
            new_block = new_block.replace(
                'android:maxLines="1"',
                'android:ellipsize="end"\n              android:maxLines="1"',
                1,
            )
        else:
            new_block = new_block.replace(
                'android:layout_width="wrap_content"',
                'android:layout_width="fill_parent"',
                1,
            )
            new_block = new_block.replace(
                'android:lineSpacingMultiplier="1.15"',
                'android:ellipsize="end"\n'
                '              android:maxLines="1"\n'
                '              android:lineSpacingMultiplier="1.15"',
                1,
            )
        write(dev, text.replace(block, new_block, 1))
        print("[ok] device name single line")

    mem = res / "layout" / "storage_info_item_kashi.xml"
    replace_once(
        mem,
        '<com.google.android.material.card.MaterialCardView android:layout_width="fill_parent"\n'
        '                      android:layout_height="wrap_content"\n'
        '                      android:layout_marginBottom="8.0dp"\n'
        '                      android:minHeight="143.0dp"',
        '<com.google.android.material.card.MaterialCardView android:layout_width="fill_parent"\n'
        '                      android:layout_height="fill_parent"\n'
        '                      android:minHeight="128.0dp"',
        "storage card height",
    )

    dev_layout = res / "layout" / "device_layout.xml"
    replace_once(
        dev_layout,
        '    <LinearLayout android:orientation="horizontal"\n'
        '                  android:clipChildren="true"\n'
        '                  android:layout_width="fill_parent"\n'
        '                  android:layout_height="wrap_content"\n'
        '                  android:baselineAligned="false">',
        '    <LinearLayout android:orientation="horizontal"\n'
        '                  android:clipChildren="true"\n'
        '                  android:layout_width="fill_parent"\n'
        '                  android:layout_height="128.0dp"\n'
        '                  android:baselineAligned="false">',
        "two-card row height",
    )

    settings_layout = res / "layout" / "my_device_settings.xml"
    replace_once(
        settings_layout,
        '                     android:layout_height="0.0dp"\n'
        '                     android:layout_marginTop="12.0dp"',
        '                     android:layout_height="0.0dp"\n'
        '                     android:layout_marginTop="13.0dp"',
        "gap below cards = 38px",
    )

    dimens = res / "values" / "dimens.xml"
    replace_once(
        dimens,
        '  <dimen name="my_device_os_logo_area_height">173.0dp</dimen>',
        '  <dimen name="my_device_os_logo_area_height">171.33dp</dimen>',
        "gap logo -> cards = 38px",
    )

    version_card = res / "layout" / "miui_version_card.xml"
    text = read(version_card)
    if 'android:tag="bugos_os_version"' not in text:
        old = (
            '        <com.kashi.settings.view.SpecsTextView android:textSize="16.0sp"\n'
            '                              android:textColor="@android:color/system_accent1_50"\n'
            '                              android:id="@id/device_name_in_banner"\n'
            '                              android:layout_width="fill_parent"\n'
            '                              android:layout_height="wrap_content"\n'
            '                              android:text="Redmi Note 10 Pro"\n'
            '                              android:singleLine="true"\n'
            '                              android:layout_below="@id/about_phone_rom_name_info"\n'
            '                              android:layout_alignStart="@id/about_phone_rom_name_info" />\n'
            '        \n'
            '      </LinearLayout>'
        )
        new = (
            '        <com.kashi.settings.view.SpecsTextView android:textSize="16.0sp"\n'
            '                              android:textColor="@android:color/system_accent1_50"\n'
            '                              android:id="@id/device_name_in_banner"\n'
            '                              android:layout_width="fill_parent"\n'
            '                              android:layout_height="wrap_content"\n'
            '                              android:text="Redmi Note 10 Pro"\n'
            '                              android:singleLine="true"\n'
            '                              android:layout_below="@id/about_phone_rom_name_info"\n'
            '                              android:layout_alignStart="@id/about_phone_rom_name_info" />\n'
            '        <TextView android:tag="bugos_os_version"\n'
            '                  android:textSize="12.0sp"\n'
            '                  android:textColor="@android:color/system_accent1_50"\n'
            '                  android:layout_width="fill_parent"\n'
            '                  android:layout_height="wrap_content"\n'
            '                  android:layout_marginTop="2.0dp"\n'
            '                  android:singleLine="true"\n'
            '                  android:ellipsize="end"\n'
            '                  android:includeFontPadding="false" />\n'
            '        \n'
            '      </LinearLayout>'
        )
        if old not in text:
            raise SystemExit("[X] anchor không khớp: OS TextView trong miui_version_card.xml")
        write(version_card, text.replace(old, new, 1))
        print("[ok] OS TextView dưới banner")
    else:
        print("[done] OS TextView dưới banner (đã áp trước đó)")

    smali = find_smali(root, "MiuiVersionCard.smali")
    text = read(smali)
    if "refreshBugosOsVersion" not in text:
        old_call = (
            "    invoke-virtual {p0}, Lcom/android/settings/device/MiuiVersionCard;->refreshVersionName()V\n"
            "\n"
            "    invoke-static {p0}, Lcom/android/settings/kashi/Utils;->setBlurCardElement(Lcom/android/settings/device/MiuiVersionCard;)V"
        )
        new_call = (
            "    invoke-virtual {p0}, Lcom/android/settings/device/MiuiVersionCard;->refreshVersionName()V\n"
            "\n"
            "    invoke-direct {p0}, Lcom/android/settings/device/MiuiVersionCard;->refreshBugosOsVersion()V\n"
            "\n"
            "    invoke-static {p0}, Lcom/android/settings/kashi/Utils;->setBlurCardElement(Lcom/android/settings/device/MiuiVersionCard;)V"
        )
        if old_call not in text:
            raise SystemExit("[X] anchor không khớp: gọi refreshBugosOsVersion")
        text = text.replace(old_call, new_call, 1)

        old_method = ".method public refreshVersionName()V\n    .locals 1"
        new_method = (
            ".method private refreshBugosOsVersion()V\n"
            "    .locals 4\n"
            "\n"
            '    const-string v0, "bugos_os_version"\n'
            "\n"
            "    invoke-virtual {p0, v0}, Landroid/widget/FrameLayout;->findViewWithTag(Ljava/lang/Object;)Landroid/view/View;\n"
            "\n"
            "    move-result-object v0\n"
            "\n"
            "    if-eqz v0, :done\n"
            "\n"
            "    check-cast v0, Landroid/widget/TextView;\n"
            "\n"
            '    const-string/jumbo v1, "ro.bugos.osversioncode"\n'
            "\n"
            '    const-string v2, ""\n'
            "\n"
            "    invoke-static {v1, v2}, Landroid/os/SystemProperties;->get(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;\n"
            "\n"
            "    move-result-object v1\n"
            "\n"
            "    invoke-static {v1}, Landroid/text/TextUtils;->isEmpty(Ljava/lang/CharSequence;)Z\n"
            "\n"
            "    move-result v3\n"
            "\n"
            # if-nez = nhay khi v3 KHAC 0, tuc khi prop RONG -> dung nhanh fallback.
            # Dung if-eqz o day la nguoc: prop co gia tri van roi vao fallback.
            "    if-nez v3, :fallback\n"
            "\n"
            "    invoke-virtual {v0, v1}, Landroid/widget/TextView;->setText(Ljava/lang/CharSequence;)V\n"
            "\n"
            "    goto :done\n"
            "\n"
            "    :fallback\n"
            '    const-string/jumbo v1, "ro.mi.os.version.incremental"\n'
            "\n"
            '    const-string v2, ""\n'
            "\n"
            "    invoke-static {v1, v2}, Landroid/os/SystemProperties;->get(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;\n"
            "\n"
            "    move-result-object v1\n"
            "\n"
            "    invoke-virtual {v0, v1}, Landroid/widget/TextView;->setText(Ljava/lang/CharSequence;)V\n"
            "\n"
            "    :done\n"
            "    return-void\n"
            ".end method\n"
            "\n"
            ".method public refreshVersionName()V\n"
            "    .locals 1"
        )
        if old_method not in text:
            raise SystemExit("[X] anchor không khớp: method refreshVersionName")
        text = text.replace(old_method, new_method, 1)
        write(smali, text)
        print("[ok] smali OS version")
    else:
        print("[done] smali OS version (đã áp trước đó)")


def merge_vi(settings: Path, overlay: Path) -> None:
    base = find_values_res(settings, "values") / "values" / "strings.xml"
    src = find_values_res(overlay, "values-vi") / "values-vi" / "strings.xml"
    if not src.exists():
        print("[warn] overlay không có values-vi/strings.xml")
        return
    names = set(re.findall(r'<string\s+name="([^"]+)"', read(base)))
    blocks = re.findall(r"<string\b[^>]*>.*?</string>", read(src), re.S)
    keep = []
    for block in blocks:
        m = re.search(r'name="([^"]+)"', block)
        if m and m.group(1) in names:
            keep.append(block)
    if not keep:
        print("[warn] không có string tiếng Việt khớp tên")
        return
    out = '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n' + "\n".join(keep) + "\n</resources>\n"
    dst = find_values_res(settings, "values") / "values-vi" / "strings.xml"
    dst.parent.mkdir(parents=True, exist_ok=True)
    write(dst, out)
    print(f"[ok] merge {len(keep)} string tiếng Việt")


def main() -> None:
    if len(sys.argv) >= 4 and sys.argv[1] == "--merge-vi":
        merge_vi(Path(sys.argv[2]), Path(sys.argv[3]))
    elif len(sys.argv) == 2:
        patch_layouts(Path(sys.argv[1]))
    else:
        raise SystemExit("usage: patch.py <settings-dir> | patch.py --merge-vi <settings-dir> <overlay-dir>")


if __name__ == "__main__":
    main()
