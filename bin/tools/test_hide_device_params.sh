#!/bin/bash
# ---------------------------------------------------------------------------
# test_hide_device_params.sh - kiểm tra bản vá "ẩn card thông số".
#
# Lịch sử hỏng, để không lặp lại:
#   #163  hideDeviceParams.ini neo `invoke-virtual/range {v2 .. v7}` -> base
#         4.0.7.0 đổi bộ thanh ghi -> trượt.
#   #165  vá theo thanh ghi (đúng), nhưng vẫn tìm file MiuiMyDeviceSettings$2
#         -> "$2" là số thứ tự lớp ẩn danh, base mới xô lệch -> file đó tồn tại
#         mà không gọi showGridView -> trượt.
#
# Nên bộ test này phải chứng minh: đúng thanh ghi, đúng file, và KHÔNG đụng
# trang chi tiết.
#
# Kịch bản:
#   A  {v2 .. v7} ở $2         -> chèn v2/v3, return-void còn
#   B  {v1 .. v6} ở $1         -> số lớp ẩn danh xô lệch vẫn vá được
#   C  dạng liệt kê {v4, v5..} -> v4/v5
#   D  {p1 .. p6}              -> p1/p2
#   H  lớp ngoài MiuiMyDeviceSettings.smali cũng được vá
#   E  chỉ có ở MiuiMyDeviceDetailSettings$1 -> KHÔNG vá, rc 3, báo rõ
#   F  không có showGridView ở đâu -> rc 3, in danh sách file có presenter
#   G  đã vá rồi               -> rc 4, không nhân đôi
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

# mk <dir> <ClassName> <dòng invoke>
mk() {
    local dir="$1" cls="$2" call="$3"
    mkdir -p "$dir"
    {
        echo ".class Lcom/android/settings/device/$cls;"
        echo '.super Ljava/lang/Object;'
        echo ''
        echo '.method public onClick(Landroid/view/View;)V'
        echo '    .locals 8'
        echo '    iget-object v0, p0, Lcom/android/settings/device/MiuiMyDeviceSettings$2;->this$0:Lcom/android/settings/device/MiuiMyDeviceSettings;'
        echo "    $call"
        echo '    return-void'
        echo '.end method'
    } > "$dir/$cls.smali"
}

SHOW='invoke-virtual/range {v2 .. v7}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridView(Landroid/view/View;Ljava/lang/String;Ljava/lang/String;ZLandroid/view/View$OnClickListener;)V'

# --- A ---------------------------------------------------------------------
echo "A. MiuiMyDeviceSettings\$2, {v2 .. v7}"
D="$WORK/a"; mk "$D" 'MiuiMyDeviceSettings$2' "$SHOW"
out=$(python3 "$TOOL" "$D" 2>"$WORK/stderr.txt"); rc=$?
check "rc = 0" "$rc" "0"
check "báo đúng file + thanh ghi" "$out" 'MiuiMyDeviceSettings$2 v2 v3'
F="$D/MiuiMyDeviceSettings\$2.smali"
grep -q 'const/16 v2, 0x8' "$F" && ok "const/16 v2, 0x8" || bad "sai thanh ghi tạm"
grep -q 'invoke-virtual {v3, v2}, Landroid/view/View;->setVisibility(I)V' "$F" && ok "setVisibility trên v3" || bad "sai thanh ghi view"
grep -q 'return-void' "$F" && ok "return-void còn nguyên" || bad "return-void bị nuốt"
grep -q 'showGridView' "$F" && ok "lệnh gọi gốc còn nguyên" || bad "lệnh gọi gốc bị mất"
grep -q '# BugOS hideDeviceParams' "$F" && ok "có marker" || bad "thiếu marker"

# --- B: số lớp ẩn danh đã đổi ---------------------------------------------
echo "B. MiuiMyDeviceSettings\$1 (base mới xô lệch số), {v1 .. v6}"
D="$WORK/b"; mk "$D" 'MiuiMyDeviceSettings$1' 'invoke-virtual/range {v1 .. v6}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridView(Landroid/view/View;Ljava/lang/String;Ljava/lang/String;ZLandroid/view/View$OnClickListener;)V'
out=$(python3 "$TOOL" "$D" 2>"$WORK/stderr.txt"); rc=$?
check "rc = 0" "$rc" "0"
check "báo đúng file + thanh ghi" "$out" 'MiuiMyDeviceSettings$1 v1 v2'
grep -q 'const/16 v1, 0x8' "$D/MiuiMyDeviceSettings\$1.smali" && ok "const/16 v1, 0x8" || bad "sai thanh ghi tạm"

# --- C: dạng liệt kê -------------------------------------------------------
echo "C. dạng liệt kê {v4, v5, ...}"
D="$WORK/c"; mk "$D" 'MiuiMyDeviceSettings$3' 'invoke-virtual {v4, v5, v6, v7, v8, v9}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridView(Landroid/view/View;Ljava/lang/String;Ljava/lang/String;ZLandroid/view/View$OnClickListener;)V'
out=$(python3 "$TOOL" "$D" 2>"$WORK/stderr.txt"); rc=$?
check "rc = 0" "$rc" "0"
check "báo thanh ghi" "$out" 'MiuiMyDeviceSettings$3 v4 v5'

# --- D: thanh ghi p -------------------------------------------------------
echo "D. thanh ghi p {p1 .. p6}"
D="$WORK/d"; mk "$D" 'MiuiMyDeviceSettings$4' 'invoke-virtual/range {p1 .. p6}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->showGridView(Landroid/view/View;Ljava/lang/String;Ljava/lang/String;ZLandroid/view/View$OnClickListener;)V'
out=$(python3 "$TOOL" "$D" 2>"$WORK/stderr.txt"); rc=$?
check "rc = 0" "$rc" "0"
check "báo thanh ghi" "$out" 'MiuiMyDeviceSettings$4 p1 p2'

# --- H: lớp ngoài ---------------------------------------------------------
echo "H. lớp ngoài MiuiMyDeviceSettings.smali"
D="$WORK/h"; mk "$D" 'MiuiMyDeviceSettings' "$SHOW"
out=$(python3 "$TOOL" "$D" 2>"$WORK/stderr.txt"); rc=$?
check "rc = 0" "$rc" "0"
check "báo thanh ghi" "$out" 'MiuiMyDeviceSettings v2 v3'

# --- E: chỉ có ở trang chi tiết -------------------------------------------
echo "E. Chỉ có ở MiuiMyDeviceDetailSettings\$1 - phải KHÔNG vá"
D="$WORK/case_e"; mk "$D" 'MiuiMyDeviceDetailSettings$1' "$SHOW"
before=$(md5sum "$D/MiuiMyDeviceDetailSettings\$1.smali" | cut -d' ' -f1)
out=$(python3 "$TOOL" "$D" 2>"$WORK/stderr.txt"); rc=$?
check "rc = 3" "$rc" "3"
[ "$(md5sum "$D/MiuiMyDeviceDetailSettings\$1.smali" | cut -d' ' -f1)" = "$before" ] \
    && ok "file trang chi tiết không bị sửa" || bad "đã sửa trang chi tiết"
grep -q 'MiuiMyDeviceDetailSettings' "$WORK/stderr.txt" && ok "stderr chỉ ra file nghi ngờ" || bad "stderr không nêu file"
grep -q 'trang chi tiết, không được vá' "$WORK/stderr.txt" && ok "nói rõ vì sao không vá" || bad "thiếu lời giải thích"

# --- F: không có showGridView ở đâu ---------------------------------------
echo "F. Không file nào có showGridView"
D="$WORK/f"; mkdir -p "$D"
{
    echo '.class Lcom/android/settings/device/Foo;'
    echo '.method public a()V'
    echo '    .locals 1'
    echo '    invoke-static {}, Lcom/android/settings/device/DeviceBasicInfoPresenter;->zzz()V'
    echo '    return-void'
    echo '.end method'
} > "$D/Foo.smali"
out=$(python3 "$TOOL" "$D" 2>"$WORK/stderr.txt"); rc=$?
check "rc = 3" "$rc" "3"
grep -q 'KHÔNG file nào trong Settings nhắc' "$WORK/stderr.txt" && ok "nói rõ không có showGridView" || bad "stderr không nói"
grep -q 'Foo' "$WORK/stderr.txt" && ok "liệt kê file có presenter" || bad "không liệt kê file có presenter"

# --- G: chạy lại -----------------------------------------------------------
echo "G. Chạy lại trên cây đã vá"
D="$WORK/a"
before=$(md5sum "$D/MiuiMyDeviceSettings\$2.smali" | cut -d' ' -f1)
out=$(python3 "$TOOL" "$D" 2>"$WORK/stderr.txt"); rc=$?
check "rc = 4" "$rc" "4"
[ "$(md5sum "$D/MiuiMyDeviceSettings\$2.smali" | cut -d' ' -f1)" = "$before" ] \
    && ok "file không đổi" || bad "file bị ghi"
[ "$(grep -c 'setVisibility(I)V' "$D/MiuiMyDeviceSettings\$2.smali")" = "1" ] \
    && ok "chỉ một khối setVisibility" || bad "bị nhân đôi"

echo
if [ "$FAIL" -eq 0 ]; then
    echo "TAT CA PASS ($PASS kiem tra)"
    exit 0
fi
echo "CO $FAIL KIEM TRA THAT BAI ($PASS pass)"
exit 1
