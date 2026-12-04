#!/bin/bash
# SPDX-License-Identifier: GPL-3.0
# Test cho smali_with_retry() trong bin/package/PRECHINAFIX/apply.sh.
#
# Hàm được RÚT THẲNG từ apply.sh (không copy) để test đúng code đang chạy;
# `java` được thay bằng stub trên PATH.
#
# Kịch bản:
#   A. 3 class độc, không có trong bảng patch  -> bỏ cả 3 trong một lần, rc 0
#   B. bad2 nằm trong bảng patch               -> dừng ở bad2, rc 1, bad2 còn
#   C. lỗi chỉ in đường dẫn file (không có "method L...;") -> vẫn bỏ được
#   D. lỗi không nhắc tên class nào            -> rc 1 + có dòng giải thích
#   E. lỗi chỉ vì debug info                   -> giữ class, chỉ mất .line

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
APPLY="$HERE/../package/PRECHINAFIX/apply.sh"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/smretry.XXXXXX")" && { pwd -W 2>/dev/null || pwd; })" || exit 1
trap 'rm -rf "$WORK" 2>/dev/null' EXIT

FAIL=0
pass() { printf '  [ok]   %s\n' "$1"; }
fail() { printf '  [FAIL] %s\n' "$1"; FAIL=$((FAIL + 1)); }

[ -f "$APPLY" ] || { echo "khong thay $APPLY"; exit 1; }

# ------------------------------------------------------- rut ham tu apply.sh
# Rút theo tên: thêm hàm mới vào apply.sh thì khai báo thêm ở đây, không phải
# sửa awk.
extract_fn() {
    awk -v fn="$1" '
        $0 == fn "() {" { f = 1 }
        f { print }
        f && $0 == "}" { exit }
    ' "$APPLY"
}
{ extract_fn drop_test_tree; extract_fn smali_with_retry; } > "$WORK/func.sh"
if ! grep -q 'smali_with_retry()' "$WORK/func.sh" || ! grep -q 'drop_test_tree()' "$WORK/func.sh"; then
    echo "khong rut duoc day du ham tu $APPLY"
    exit 1
fi

# ---------------------------------------------------------------- stub java
mkdir -p "$WORK/bin"
cat > "$WORK/bin/java" <<'STUB'
#!/bin/bash
smali_dir=""
out=""
prev=""
for a in "$@"; do
    [ "$prev" = "-o" ] && out="$a"
    [ -d "$a" ] && smali_dir="$a"
    prev="$a"
done
[ -n "$smali_dir" ] && [ -n "$out" ] || { echo "stub: thieu tham so" >&2; exit 2; }

mode="${STUB_MODE:-desc}"

if [ "$mode" = "line" ]; then
    hit="$(grep -rl '^[[:space:]]*\.line ' "$smali_dir" 2>/dev/null | sort | head -1)"
    if [ -n "$hit" ]; then
        echo "Exception in thread \"main\" org.jf.util.ExceptionWithContext: $hit[3,4] Error for input '.line'" >&2
        exit 1
    fi
    : > "$out"
    exit 0
fi

bad="$(find "$smali_dir" -name 'bad*.smali' 2>/dev/null | sort | head -1)"
if [ -n "$bad" ]; then
    rel="${bad#$smali_dir/}"
    cls="${rel%.smali}"
    case "$mode" in
        desc)    echo "Exception in thread \"main\" org.jf.util.ExceptionWithContext: While processing method L$cls; failed" >&2 ;;
        path)    echo "Exception in thread \"main\" org.jf.util.ExceptionWithContext: $bad[12,4] Error for input '.method'" >&2 ;;
        garbage) echo "Exception in thread \"main\": something went wrong" >&2 ;;
    esac
    exit 1
fi
: > "$out"
exit 0
STUB
chmod +x "$WORK/bin/java"
# PATH phải ở dạng POSIX: MSYS bash không quét file không có đuôi trong một
# entry kiểu "C:/..." nên sẽ nhảy sang java.exe thật thay vì stub.
STUB_DIR="$(cygpath -u "$WORK/bin" 2>/dev/null || echo "$WORK/bin")"
PATH="$STUB_DIR:$PATH"
export PATH

SMALI_JAR="$WORK/fake.jar"
warn_msg() { echo "  [WARN] $1"; }
# shellcheck disable=SC1091
. "$WORK/func.sh"

mk_tree() {
    local t="$1"
    mkdir -p "$t/com/example"
    local c
    for c in good bad1 bad2 bad3; do
        printf '.class public Lcom/example/%s;\n.super Ljava/lang/Object;\n' "$c" > "$t/com/example/$c.smali"
    done
}

run_case() {  # $1=src $2=out $3=patch $4=log
    smali_with_retry "$1" "$2" "$4" "$3" >"$WORK/last.out" 2>&1
    echo $?
}

echo "== A. 3 class doc, khong co trong bang patch =="
A="$WORK/a"; mk_tree "$A"
: > "$WORK/empty.json"
RC=$(run_case "$A" "$WORK/a.dex" "$WORK/empty.json" "$WORK/a.log")
[ "$RC" -eq 0 ] && pass "rc 0" || fail "rc $RC (mong doi 0)"
[ "$(grep -c 'bỏ class smali không ghi được' "$WORK/last.out")" -eq 3 ] \
    && pass "bo du 3 class trong mot lan goi" || fail "khong bo du 3 class"
[ -f "$A/com/example/good.smali" ] && pass "good.smali con nguyen" || fail "good.smali bi xoa"
ls "$A"/com/example/bad*.smali >/dev/null 2>&1 && fail "van con bad*.smali" || pass "da xoa het bad*"

echo "== B. bad2 nam trong bang patch =="
B="$WORK/b"; mk_tree "$B"
printf '{"com/example/bad2.smali": {"methods": {}}}\n' > "$WORK/patch.json"
RC=$(run_case "$B" "$WORK/b.dex" "$WORK/patch.json" "$WORK/b.log")
[ "$RC" -eq 1 ] && pass "rc 1" || fail "rc $RC (mong doi 1)"
[ -f "$B/com/example/bad2.smali" ] && pass "bad2 KHONG bi xoa" || fail "bad2 bi xoa - nguy hiem"
grep -q 'nằm trong bảng patch' "$WORK/last.out" && pass "bao dung ly do" || fail "thieu thong bao bang patch"

echo "== C. loi chi in duong dan file =="
C="$WORK/c"; mk_tree "$C"
STUB_MODE=path RC=$(STUB_MODE=path run_case "$C" "$WORK/c.dex" "$WORK/empty.json" "$WORK/c.log")
[ "$RC" -eq 0 ] && pass "rc 0" || fail "rc $RC (mong doi 0)"
ls "$C"/com/example/bad*.smali >/dev/null 2>&1 && fail "van con bad*.smali" || pass "van doc duoc ten class tu duong dan"

echo "== D. loi khong nhac ten class =="
D="$WORK/d"; mk_tree "$D"
RC=$(STUB_MODE=garbage run_case "$D" "$WORK/d.dex" "$WORK/empty.json" "$WORK/d.log")
[ "$RC" -eq 1 ] && pass "rc 1" || fail "rc $RC (mong doi 1)"
grep -q 'không đọc được tên class' "$WORK/last.out" && pass "co dong giai thich trong log" || fail "that bai IM LANG - khong co chan doan"

echo "== E. loi chi vi debug info =="
E="$WORK/e"; mkdir -p "$E/com/example"
{
    printf '.class public Lcom/example/KeepMe;\n.super Ljava/lang/Object;\n\n'
    printf '.method public static run()V\n    .registers 1\n    .line 42\n    return-void\n.end method\n'
} > "$E/com/example/KeepMe.smali"
RC=$(STUB_MODE=line run_case "$E" "$WORK/e.dex" "$WORK/empty.json" "$WORK/e.log")
[ "$RC" -eq 0 ] && pass "rc 0" || fail "rc $RC (mong doi 0)"
[ -f "$E/com/example/KeepMe.smali" ] && pass "class duoc GIU" || fail "class bi xoa - sai"
grep -q '^bỏ class' "$WORK/last.out" && fail "le ra khong bo class nao" || pass "khong bo class nao"
grep -q '^[[:space:]]*\.line ' "$E/com/example/KeepMe.smali" && fail "van con .line" || pass "da bo .line"

echo "== F. cay platform/test/ bi don TRUOC khi lap =="
F="$WORK/f"; mkdir -p "$F/com/example" "$F/platform/test/motion/compose"
printf '.class public Lcom/example/Good;\n.super Ljava/lang/Object;\n' > "$F/com/example/Good.smali"
printf '.class public Lplatform/test/motion/Bad1;\n' > "$F/platform/test/motion/bad1.smali"
printf '.class public Lplatform/test/motion/Bad2;\n' > "$F/platform/test/motion/compose/bad2.smali"
RC=$(run_case "$F" "$WORK/f.dex" "$WORK/empty.json" "$WORK/f.log")
[ "$RC" -eq 0 ] && pass "rc 0 (lap duoc ngay lan dau)" || fail "rc $RC (mong doi 0)"
[ -d "$F/platform/test" ] && fail "cay platform/test van con" || pass "da xoa ca cay platform/test/"
grep -q 'xoá cây platform/test/' "$WORK/last.out" && pass "co dong thong bao" || fail "thieu thong bao"
grep -q '^bỏ class' "$WORK/last.out" && fail "van phai bo tung class - chua don cay" || pass "khong con bo tung class"
[ -f "$F/com/example/Good.smali" ] && pass "class ngoai cay con nguyen" || fail "xoa nham class khac"

echo
if [ "$FAIL" -eq 0 ]; then
    echo "TAT CA PASS"
    exit 0
fi
echo "$FAIL test FAIL"
exit 1
