#!/bin/bash
# ---------------------------------------------------------------------------
# test_hide_device_params.sh - kiểm tra bản vá "ẩn card thông số".
#
# Vì sao đổi từ hideDeviceParams.ini sang tool này:
#   .ini neo vào ĐÚNG một dòng `invoke-virtual/range {v2 .. v7}, ...showGridView`.
#   Số thanh ghi là thứ trình biên dịch tự chọn. Base 4.0.6.0 dùng {v2 .. v7},
#   base 4.0.7.0 biên dịch lại Settings.apk và dùng bộ khác -> không khớp ->
#   bản vá mất, log chỉ còn một dòng WARN (build #163 và #164).
#
# Kịch bản:
#   A  {v2 .. v7}   -> const/16 v2, invoke {v3, v2}   (đúng như bản .ini cũ)
#   B  {v1 .. v6}   -> const/16 v1, invoke {v2, v1}
#   C  {v4, v5, ...} dạng liệt kê -> const/16 v4, invoke {v5, v4}
#   D  {p1 .. p6}   -> const/16 p1, invoke {p2, p1}
#   E  đã vá rồi    -> rc 4, file không đổi
#   F  không có lệnh gọi -> rc 3, in các dòng nghi ngờ, file không đổi
#   G  descriptor khác (thêm tham số) vẫn khớp
# ---------------------------------------------------------------------------
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TOOL="$HERE/patch_hide_device_params.py"
[ -f "$TOOL" ] || { echo "không thấy $TOOL"; exit 1; }

WORK=$(mktemp -d 2>/dev/null || mktemp -d -t hideparams)
WORK=$(cd "$WORK" && pwd -W 2>/dev/null || pwd)
trap 'rm -rf "$WORK"' EXIT

PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "  [PASS] $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  [FAIL] $1"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (mong '$3', nhận '$2')"; fi; }

# $1 = đường dẫn, $2 = nội dung dòng invoke, $3 = 1 nếu thêm return-void sau
mk() {
    {
        echo '.class Lcom/android/settings/device/MiuiMyDeviceSettings$2;'
        echo '.super Ljava/lang/Object;'
        echo ''
        echo '.method public onClick(Landroid/view/View;)V'
        echo '    .locals 8'
        echo '    iget-object v0, p0, Lcom/android/settings/device/MiuiMyDeviceSettings$2;->this$0:Lcom/android/settings/device/MiuiMyDeviceSettings;'
        echo "    $2"
        echo '    return-void'
        echo '.end method'
    } > "$1"
}

run() { python3 "$TOOL" "$1" 2>"$WORK/err"; }

# --- A: {v2 .. v7} ----------------------------------------------------------
echo "A. {v2 .. v7} - đúng hình dạng base 4.0.6.0"
F="$WORK/a.smali"
mk "$F" 'invoke-virtual/range {v2 .. v7}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridView(Landroid/view/View;Ljava/lang/String;Ljava/lang/String;ZLandroid/view/View$OnClickListener;)V'
out=$(run "$F"); rc=$?
check "rc = 0" "$rc" "0"
check "báo thanh ghi" "$out" "v2 v3"
grep -q 'const/16 v2, 0x8' "$F" && ok "const/16 v2, 0x8" || bad "sai hằng số/thanh ghi tạm"
grep -q 'invoke-virtual {v3, v2}, Landroid/view/View;->setVisibility(I)V' "$F" && ok "setVisibility trên v3" || bad "sai thanh ghi view"
grep -q 'return-void' "$F" && ok "return-void còn nguyên" || bad "return-void bị nuốt"
grep -q 'showGridView' "$F" && ok "lệnh gọi gốc còn nguyên" || bad "lệnh gọi gốc bị mất"
grep -q '# BugOS hideDeviceParams' "$F" && ok "có dấu marker" || bad "thiếu marker"
grep -q 'iget-object v0' "$F" && ok "lệnh trước đó còn nguyên" || bad "lệnh trước bị mất"

# --- B: {v1 .. v6} ----------------------------------------------------------
echo "B. {v1 .. v6} - base 4.0.7.0 đổi bộ thanh ghi"
F="$WORK/b.smali"
mk "$F" 'invoke-virtual/range {v1 .. v6}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridView(Landroid/view/View;Ljava/lang/String;Ljava/lang/String;ZLandroid/view/View$OnClickListener;)V'
out=$(run "$F"); rc=$?
check "rc = 0" "$rc" "0"
check "báo thanh ghi" "$out" "v1 v2"
grep -q 'const/16 v1, 0x8' "$F" && ok "const/16 v1, 0x8" || bad "sai thanh ghi tạm"
grep -q 'invoke-virtual {v2, v1}, Landroid/view/View;->setVisibility(I)V' "$F" && ok "setVisibility trên v2" || bad "sai thanh ghi view"

# --- C: dạng liệt kê -------------------------------------------------------
echo "C. {v4, v5, v6, v7, v8, v9} - dạng liệt kê"
F="$WORK/c.smali"
mk "$F" 'invoke-virtual {v4, v5, v6, v7, v8, v9}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridView(Landroid/view/View;Ljava/lang/String;Ljava/lang/String;ZLandroid/view/View$OnClickListener;)V'
out=$(run "$F"); rc=$?
check "rc = 0" "$rc" "0"
check "báo thanh ghi" "$out" "v4 v5"
grep -q 'const/16 v4, 0x8' "$F" && ok "const/16 v4, 0x8" || bad "sai thanh ghi tạm"

# --- D: thanh ghi p --------------------------------------------------------
echo "D. {p1 .. p6} - thanh ghi tham số"
F="$WORK/d.smali"
mk "$F" 'invoke-virtual/range {p1 .. p6}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridView(Landroid/view/View;Ljava/lang/String;Ljava/lang/String;ZLandroid/view/View$OnClickListener;)V'
out=$(run "$F"); rc=$?
check "rc = 0" "$rc" "0"
check "báo thanh ghi" "$out" "p1 p2"
grep -q 'const/16 p1, 0x8' "$F" && ok "const/16 p1, 0x8" || bad "sai thanh ghi tạm"

# --- G: descriptor khác ----------------------------------------------------
echo "G. descriptor thêm tham số vẫn khớp"
F="$WORK/g.smali"
mk "$F" 'invoke-virtual/range {v2 .. v8}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridView(Landroid/view/View;Ljava/lang/String;Ljava/lang/String;ZLandroid/view/View$OnClickListener;I)V'
out=$(run "$F"); rc=$?
check "rc = 0" "$rc" "0"
grep -q 'setVisibility(I)V' "$F" && ok "vẫn chèn được" || bad "không chèn được"

# --- E: đã vá rồi ----------------------------------------------------------
echo "E. Chạy lại trên file đã vá"
F="$WORK/a.smali"
before=$(md5sum "$F" | cut -d' ' -f1)
out=$(run "$F"); rc=$?
check "rc = 4" "$rc" "4"
[ "$(md5sum "$F" | cut -d' ' -f1)" = "$before" ] && ok "file không đổi" || bad "file bị ghi"
[ "$(grep -c 'setVisibility(I)V' "$F")" = "1" ] && ok "chỉ một khối setVisibility" || bad "bị nhân đôi"

# --- F: không có lệnh gọi --------------------------------------------------
echo "F. Không có lệnh gọi showGridView"
F="$WORK/f.smali"
{
    echo '.class Lcom/android/settings/device/MiuiMyDeviceSettings$2;'
    echo '.method public onClick(Landroid/view/View;)V'
    echo '    .locals 2'
    echo '    invoke-virtual {v0}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridViewX(Landroid/view/View;)V'
    echo '    return-void'
    echo '.end method'
} > "$F"
before=$(md5sum "$F" | cut -d' ' -f1)
out=$(run "$F"); rc=$?
check "rc = 3" "$rc" "3"
[ "$(md5sum "$F" | cut -d' ' -f1)" = "$before" ] && ok "file không đổi" || bad "file bị ghi"
grep -q 'showGridViewX' "$WORK/err" && ok "stderr in dòng nghi ngờ để log tự trả lời" || bad "stderr không in dòng nào"

echo
if [ "$FAIL" -eq 0 ]; then
    echo "TAT CA PASS ($PASS kiem tra)"
    exit 0
fi
echo "CO $FAIL KIEM TRA THAT BAI ($PASS pass)"
exit 1
