#!/bin/bash
# ---------------------------------------------------------------------------
# test_strrep.sh - kiểm tra bin/strRep.py + hideDeviceParams.ini
#
# Lý do có file này: strRep cũ không kiểm tra chỉ số tìm được. Khi phraseStart
# KHÔNG khớp, lineNumByPhrase trả -1 và fileReplaceRange(-1, endIndex) hiểu là
# "xoá từ dòng 0 tới dòng endIndex" -> ghi đè .class/.super/method phía trên
# bằng nội dung vá. Không báo lỗi. Chỉ cần đổi base ROM (4.0.6.0 -> 4.0.7.0)
# là đủ để xảy ra, vì các mốc ".line N" do trình biên dịch sinh ra đổi theo.
#
# Kịch bản:
#   A  mốc khớp hết            -> chèn đúng, các lệnh khác còn nguyên
#   B  phraseStart không khớp  -> rc 3, file KHÔNG đổi một byte
#   C  phraseEnd không khớp    -> rc 3, file KHÔNG đổi một byte
#
# Kịch bản "ẩn card thông số" đã chuyển sang test_hide_device_params.sh: bản vá
# đó không còn dùng .ini nên không neo vào số thanh ghi / số .line nữa.
# ---------------------------------------------------------------------------
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
STRREP="$REPO/bin/strRep.py"

command -v python >/dev/null 2>&1 || { echo "cần python"; exit 1; }
python -c "import configobj" 2>/dev/null || { echo "cần configobj (pip install ConfigObj)"; exit 1; }
[ -f "$STRREP" ] || { echo "không thấy $STRREP"; exit 1; }

WORK=$(mktemp -d 2>/dev/null || mktemp -d -t strrep)
WORK=$(cd "$WORK" && pwd -W 2>/dev/null || pwd)
trap 'rm -rf "$WORK"' EXIT

PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "  [PASS] $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  [FAIL] $1"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (mong '$3', nhận '$2')"; fi; }

# --- ini tổng hợp -----------------------------------------------------------
cat > "$WORK/t.ini" <<'EOF'
[main]
phraseStart="""    invoke-virtual {v0}, Lcom/x/Y;->a()V"""
phraseEnd="""    invoke-virtual {v0}, Lcom/x/Y;->a()V"""
replaceWith="""
    invoke-virtual {v0}, Lcom/x/Y;->a()V

    const/4 v1, 0x1
"""
EOF

mk_smali() {   # $1=path  $2=1 -> đổi lệnh gọi để phraseStart không khớp
    mkdir -p "$(dirname "$1")"
    {
        echo '.class public Lcom/x/Y;'
        echo ''
        echo '.super Ljava/lang/Object;'
        echo ''
        echo '.method public a()V'
        echo '    .locals 2'
        echo '    return-void'
        echo '.end method'
        echo ''
        echo '.method public b()V'
        echo '    .locals 2'
        echo '    const-string v0, "x"'
        if [ "${2:-0}" = "1" ]; then
            echo '    invoke-virtual {v0}, Lcom/x/Y;->CHANGED()V'
        else
            echo '    invoke-virtual {v0}, Lcom/x/Y;->a()V'
        fi
        echo ''
        echo '    return-void'
        echo '.end method'
    } > "$1"
}

sum() { md5sum "$1" 2>/dev/null | cut -d' ' -f1; }

# --- A: khớp hết ------------------------------------------------------------
echo "A. Mốc khớp hết"
mk_smali "$WORK/a.smali"
python "$STRREP" "$WORK/t.ini" "$WORK/a.smali" >/dev/null 2>&1
check "rc = 0" "$?" "0"
grep -q 'const/4 v1, 0x1' "$WORK/a.smali" && ok "đã chèn const/4" || bad "không chèn được"
[ "$(grep -c 'invoke-virtual {v0}, Lcom/x/Y;->a()V' "$WORK/a.smali")" = "1" ] \
    && ok "lệnh gốc chỉ còn 1 lần (không nhân đôi)" || bad "lệnh gốc bị nhân đôi"
grep -q '^\.class public Lcom/x/Y;' "$WORK/a.smali" && ok ".class còn nguyên" || bad ".class bị mất"
grep -q '^\.method public a()V' "$WORK/a.smali" && ok "method trước đó còn nguyên" || bad "method trước bị mất"

# --- B: phraseStart không khớp ---------------------------------------------
echo "B. phraseStart không khớp"
mk_smali "$WORK/b.smali" 1
before=$(sum "$WORK/b.smali")
python "$STRREP" "$WORK/t.ini" "$WORK/b.smali" >/dev/null 2>"$WORK/b.err"
check "rc = 3 (từ chối)" "$?" "3"
[ "$(sum "$WORK/b.smali")" = "$before" ] && ok "file không đổi một byte" || bad "file bị ghi (đúng lỗi cũ)"
grep -q '^\.class public Lcom/x/Y;' "$WORK/b.smali" && ok "phần đầu file còn nguyên" || bad "phần đầu bị xoá"
grep -q 'phraseStart' "$WORK/b.err" && ok "stderr nói rõ mốc nào sai" || bad "stderr không nói gì"

# --- C: phraseEnd không khớp ------------------------------------------------
echo "C. phraseEnd không khớp"
cat > "$WORK/c.ini" <<'EOF'
[main]
phraseStart="""    invoke-virtual {v0}, Lcom/x/Y;->a()V"""
phraseEnd="""    .line 282"""
replaceWith="""
    invoke-virtual {v0}, Lcom/x/Y;->a()V
"""
EOF
mk_smali "$WORK/c.smali"
before=$(sum "$WORK/c.smali")
python "$STRREP" "$WORK/c.ini" "$WORK/c.smali" >/dev/null 2>"$WORK/c.err"
check "rc = 3 (từ chối)" "$?" "3"
[ "$(sum "$WORK/c.smali")" = "$before" ] && ok "file không đổi một byte" || bad "file bị ghi"
grep -q 'phraseEnd' "$WORK/c.err" && ok "stderr nói rõ mốc cuối sai" || bad "stderr không nói gì"

echo
if [ "$FAIL" -eq 0 ]; then
    echo "TAT CA PASS ($PASS kiem tra)"
    exit 0
fi
echo "CO $FAIL KIEM TRA THAT BAI ($PASS pass)"
exit 1
