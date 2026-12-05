#!/bin/bash
# SPDX-License-Identifier: GPL-3.0
# ---------------------------------------------------------------------------
# Test cho verify_patch_refs.py - cổng chặn bảng patch trỏ vào thành viên đã
# biến mất.
#
# Vì sao phải có test: chính script này đã ba lần liên tiếp báo "0 hỏng" SAI
# (regex lớp dừng ở '$', os.path.relpath trả '\' trên Windows, rồi
# startswith("") luôn đúng nên bỏ qua mọi dòng thân hàm). Một cổng chặn báo
# sạch sai còn tệ hơn không có cổng chặn - nó làm người ta tin nhầm.
#
# Chạy: bash bin/tools/test_verify_refs.sh
# ---------------------------------------------------------------------------
set -u

TOOL="$(cd "$(dirname "$0")" && pwd)/verify_patch_refs.py"
WORK=$(mktemp -d) || exit 1
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (mong '$3', được '$2')"; fi; }

# --- cây smali giả ---------------------------------------------------------
# Bar        : có method ok(I)V, field mCount:I
# Bar$1      : ctor (Lcom/foo/Bar;I)V  -> lớp ẩn danh đánh số
# Bar$2      : ctor (Lcom/foo/Bar;II)V -> ctor KHÁC, để bắt lỗi đánh số lại
# Base       : lớp cha, khai method inherited()V
# Child      : .super Base -> method inherited()V phải tra được
mkdir -p "$WORK/tree/com/foo"

cat > "$WORK/tree/com/foo/Bar.smali" <<'SMALI'
.class public Lcom/foo/Bar;
.super Ljava/lang/Object;
.field public mCount:I
.method public static ok(I)V
    .registers 1
    return-void
.end method
# go và hong PHẢI có mặt: bảng patch thật luôn nhắm vào method đã tồn tại trên
# base. Thiếu chúng thì mọi kịch bản A-K đều rơi vào nhánh "method đích không
# có" và không kịch bản nào chạm tới phần soi thân hàm.
.method public go(I)V
    .registers 2
    return-void
.end method
.method public hong(I)V
    .registers 2
    return-void
.end method
SMALI

cat > "$WORK/tree/com/foo/Bar\$1.smali" <<'SMALI'
.class Lcom/foo/Bar$1;
.super Ljava/lang/Object;
.field final synthetic this$0:Lcom/foo/Bar;
.method constructor <init>(Lcom/foo/Bar;I)V
    .registers 3
    return-void
.end method
SMALI

cat > "$WORK/tree/com/foo/Bar\$2.smali" <<'SMALI'
.class Lcom/foo/Bar$2;
.super Ljava/lang/Object;
.method constructor <init>(Lcom/foo/Bar;II)V
    .registers 4
    return-void
.end method
SMALI

cat > "$WORK/tree/com/foo/Base.smali" <<'SMALI'
.class public Lcom/foo/Base;
.super Ljava/lang/Object;
.method public inherited()V
    .registers 1
    return-void
.end method
SMALI

cat > "$WORK/tree/com/foo/Child.smali" <<'SMALI'
.class public Lcom/foo/Child;
.super Lcom/foo/Base;
.method public use()V
    .registers 1
    return-void
.end method
SMALI

# Bộ ba cho kịch bản "chữa lành": Baz.vien có một lớp ẩn danh, và trình biên
# dịch ghi rõ nó thuộc method nào qua annotation EnclosingMethod.
cat > "$WORK/tree/com/foo/Baz.smali" <<'SMALI'
.class public Lcom/foo/Baz;
.super Ljava/lang/Object;
.method public vien(I)V
    .registers 2
    return-void
.end method
SMALI

cat > "$WORK/tree/com/foo/Baz\$1.smali" <<'SMALI'
.class public Lcom/foo/Baz$1;
.super Ljava/lang/Object;
.annotation system Ldalvik/annotation/EnclosingMethod;
    value = {
        "Lcom/foo/Baz;",
        "vien",
        "(I)V"
    }
.end annotation
.method constructor <init>(Lcom/foo/Baz;I)V
    .registers 3
    return-void
.end method
SMALI

# --- bảng patch: mỗi kịch bản một file ------------------------------------
mkpatch() {   # <tên> <thân hàm...>
    local name="$1"; shift
    python3 - "$WORK/$name.json" "$@" <<'PY'
import json, sys
out, body = sys.argv[1], sys.argv[2:]
json.dump({"com/foo/Bar.smali": {"methods": {"public go(I)V": body}}},
          open(out, "w"), ensure_ascii=False)
PY
}

run() {   # <bảng> -> in "MÃ|nội dung"
    local out rc
    out=$(python3 "$TOOL" "$WORK/tree" --patch-file "$WORK/$1.json" 2>&1)
    rc=$?
    printf '%s|%s' "$rc" "$out"
}

echo "== A. tham chiếu đúng =="
mkpatch a \
  '.method public go(I)V' \
  '    new-instance v0, Lcom/foo/Bar$1;' \
  '    invoke-direct {v0, p0, p1}, Lcom/foo/Bar$1;-><init>(Lcom/foo/Bar;I)V' \
  '    invoke-static {p1}, Lcom/foo/Bar;->ok(I)V' \
  '    iget v1, p0, Lcom/foo/Bar;->mCount:I'
r=$(run a)
check "mã thoát"      "${r%%|*}" "0"
case "${r#*|}" in *THIEU*) bad "không được báo THIEU";; *) ok "không báo THIEU";; esac

echo "== B. lớp ẩn danh bị đánh số lại (đúng lỗi build #165) =="
# Bar$1 có ctor (Lcom/foo/Bar;I)V; gọi ctor 2 tham số trên Bar$1 -> phải bắt
mkpatch b \
  '.method public go(I)V' \
  '    new-instance v0, Lcom/foo/Bar$1;' \
  '    invoke-direct {v0, p0, p1}, Lcom/foo/Bar$1;-><init>(Lcom/foo/Bar;II)V'
r=$(run b)
check "mã thoát" "${r%%|*}" "1"
case "${r#*|}" in *'THIEU METHOD com/foo/Bar$1'*) ok "chỉ đúng lớp Bar\$1";; *) bad "thiếu THIEU METHOD Bar\$1";; esac

echo "== C. field không tồn tại =="
mkpatch c \
  '.method public go(I)V' \
  '    iget v1, p0, Lcom/foo/Bar;->mMissing:I'
r=$(run c)
check "mã thoát" "${r%%|*}" "1"
# Dòng báo dùng %-6s nên "FIELD" thành "FIELD " (hai dấu cách) - so theo tên
# thành viên, đừng so theo khoảng trắng.
case "${r#*|}" in *'FIELD'*'mMissing:I'*) ok "báo đúng field";; *) bad "thiếu THIEU FIELD";; esac
# Bản trước dùng group 3 làm cờ "là method" nên field bị báo thành method.
case "${r#*|}" in *'THIEU METHOD com/foo/Bar -> mMissing'*) bad "field bị báo thành METHOD";; *) ok "field không bị báo thành METHOD";; esac

echo "== D. tham chiếu ra ngoài cây (framework) =="
mkpatch d \
  '.method public go(I)V' \
  '    invoke-virtual {p0}, Ljava/lang/Object;->hashCode()I' \
  '    invoke-static {}, Lcom/ngoai/HeThong;->khongCo()V'
r=$(run d)
check "mã thoát" "${r%%|*}" "0"
case "${r#*|}" in *THIEU*) bad "không được báo THIEU";; *) ok "bỏ qua lớp ngoài cây";; esac

echo "== E. thành viên thừa kế từ lớp cha =="
python3 - "$WORK/e.json" <<'PY'
import json, sys
json.dump({"com/foo/Child.smali": {"methods": {"public use()V": [
    '.method public use()V',
    '    invoke-virtual {p0}, Lcom/foo/Child;->inherited()V',
]}}}, open(sys.argv[1], "w"), ensure_ascii=False)
PY
r=$(run e)
check "mã thoát" "${r%%|*}" "0"
case "${r#*|}" in *THIEU*) bad "không được báo THIEU";; *) ok "đi lên .super";; esac

echo "== F. <init> KHÔNG thừa kế =="
python3 - "$WORK/f.json" <<'PY'
import json, sys
json.dump({"com/foo/Child.smali": {"methods": {"public use()V": [
    '.method public use()V',
    '    invoke-direct {p0}, Lcom/foo/Child;-><init>()V',
]}}}, open(sys.argv[1], "w"), ensure_ascii=False)
PY
r=$(run f)
check "mã thoát" "${r%%|*}" "1"
case "${r#*|}" in *'THIEU METHOD com/foo/Child'*) ok "ctor không đi lên lớp cha";; *) bad "ctor bị coi là thừa kế";; esac

echo "== G. bảng chỉ trỏ ra ngoài cây -> không chặn build =="
mkpatch g \
  '.method public go(I)V' \
  '    invoke-static {}, Lcom/ngoai/HeThong;->khongCo()V'
r=$(run g)
check "mã thoát" "${r%%|*}" "0"
case "${r#*|}" in *'GHI CHU'*) ok "có ghi chú bỏ qua";; *) bad "thiếu ghi chú";; esac

echo "== H. thiếu file bảng =="
out=$(python3 "$TOOL" "$WORK/tree" --patch-file "$WORK/khong-ton-tai.json" 2>&1); rc=$?
check "mã thoát" "$rc" "2"

# ---------------------------------------------------------------------------
# --prune: chế độ đa thiết bị.
#
# Vì sao phải test riêng: prune quyết định method nào bị LOẠI khỏi bảng, tức
# quyết định ROM thiếu gì. Loại nhầm một method tốt = mất bản vá trong im lặng;
# giữ nhầm một method hỏng = NoSuchMethodError lúc chạy. Cả hai đều không lộ ra
# ở build xanh, nên chỉ test mới bắt được.
# ---------------------------------------------------------------------------
run_prune() {   # <bảng> <tên file ra> -> in "MÃ|nội dung"
    local out rc
    out=$(python3 "$TOOL" "$WORK/tree" --patch-file "$WORK/$1.json" --prune "$WORK/$2" 2>&1)
    rc=$?
    printf '%s|%s' "$rc" "$out"
}

echo "== I. prune: loại method hỏng, giữ method tốt, exit 0 =="
python3 - "$WORK/i.json" <<'PY'
import json, sys
json.dump({"com/foo/Bar.smali": {"methods": {
    "public go(I)V": ['.method public go(I)V',
                      '    iget v1, p0, Lcom/foo/Bar;->mCount:I'],
    "public hong(I)V": ['.method public hong(I)V',
                        '    invoke-direct {v0, p0, p1}, Lcom/foo/Bar$1;-><init>(Lcom/foo/Bar;II)V'],
}}}, open(sys.argv[1], "w"), ensure_ascii=False)
PY
r=$(run_prune i i-out.json)
check "mã thoát" "${r%%|*}" "0"
case "${r#*|}" in *'[prune] total=2 kept=1 dropped=1'*) ok "đếm đúng 2/1/1";; *) bad "sai dòng [prune]";; esac
kept=$(python3 -c "import json;print(','.join(json.load(open(r'$WORK/i-out.json'))['com/foo/Bar.smali']['methods']))")
check "method giữ lại" "$kept" "public go(I)V"

echo "== J. prune: method đích không có trên base -> loại, không phải lỗi =="
python3 - "$WORK/j.json" <<'PY'
import json, sys
json.dump({"com/foo/Bar.smali": {"methods": {
    "public khongTonTai(I)V": ['.method public khongTonTai(I)V', '    return-void'],
    "public go(I)V": ['.method public go(I)V', '    return-void'],
}}}, open(sys.argv[1], "w"), ensure_ascii=False)
PY
r=$(run_prune j j-out.json)
check "mã thoát" "${r%%|*}" "0"
case "${r#*|}" in *'method không có trên base này'*) ok "nói rõ lý do";; *) bad "thiếu lý do";; esac
n=$(python3 -c "import json;print(len(json.load(open(r'$WORK/j-out.json'))['com/foo/Bar.smali']['methods']))")
check "còn 1 method" "$n" "1"

echo "== K. prune: không loại gì thì bảng ra giống hệt bảng vào =="
mkpatch k '.method public go(I)V' '    return-void'
r=$(run_prune k k-out.json)
check "mã thoát" "${r%%|*}" "0"
case "${r#*|}" in *'kept=1 dropped=0'*) ok "dropped=0";; *) bad "báo loại nhầm";; esac
same=$(python3 -c "
import json
a=json.load(open(r'$WORK/k.json')); b=json.load(open(r'$WORK/k-out.json'))
print('yes' if a==b else 'no')")
check "nội dung không đổi" "$same" "yes"

echo "== L. prune giữ nguyên _newfile khi mọi method bị loại =="
python3 - "$WORK/l.json" <<'PY'
import json, sys
json.dump({
  "com/foo/Bar.smali": {"methods": {"public khongTonTai(I)V": ['.method public khongTonTai(I)V']}},
  "com/foo/Moi.smali": {"_newfile": True, "_body": ".class public Lcom/foo/Moi;\n.super Ljava/lang/Object;\n"},
}, open(sys.argv[1], "w"), ensure_ascii=False)
PY
r=$(run_prune l l-out.json)
check "mã thoát" "${r%%|*}" "0"
keepnew=$(python3 -c "
import json
d=json.load(open(r'$WORK/l-out.json'))
print('yes' if 'com/foo/Moi.smali' in d and 'com/foo/Bar.smali' not in d else 'no')")
check "giữ _newfile, bỏ lớp rỗng" "$keepnew" "yes"

echo "== M. prune: method bị loại vì THAM CHIẾU phải có dòng BỎ nêu đích danh =="
# Lỗ hổng thật gặp ở build dada 05/12/2026: nhánh loại vì tham chiếu hỏng chỉ
# ghi vào drop[] mà không in dòng nào, nên log chỉ còn "bỏ 3" - người đọc không
# biết ba method nào, cũng không biết thiếu thành viên gì để mà sinh lại bảng.
python3 - "$WORK/m.json" <<'PY'
import json, sys
json.dump({"com/foo/Bar.smali": {"methods": {
    "public hong(I)V": ['.method public hong(I)V',
                        '    invoke-direct {v0, p0, p1}, Lcom/foo/Bar$1;-><init>(Lcom/foo/Bar;II)V'],
}}}, open(sys.argv[1], "w"), ensure_ascii=False)
PY
r=$(run_prune m m-out.json)
case "${r#*|}" in
    *'BỎ'*'public hong(I)V'*) ok "có dòng BỎ";;
    *) bad "thiếu dòng BỎ cho method bị loại vì tham chiếu";;
esac
case "${r#*|}" in
    *'Bar$1-><init>(Lcom/foo/Bar;II)V'*) ok "nêu đúng thành viên thiếu";;
    *) bad "dòng BỎ không nêu thành viên thiếu";;
esac

echo "== N. prune: lớp ẩn danh đánh số lại -> phải gợi ý lớp đúng =="
# Đúng ca dada: thân hàm gọi Bar\$10-><init>(Bar;II)V, Bar\$10 không có ctor đó,
# nhưng Bar\$2 có. Gợi ý này là thứ biến "bỏ method" thành "sửa một con số".
python3 - "$WORK/n.json" <<'PY'
import json, sys
json.dump({"com/foo/Bar.smali": {"methods": {
    "public hong(I)V": ['.method public hong(I)V',
                        '    invoke-direct {v0, p0, p1}, Lcom/foo/Bar$10;-><init>(Lcom/foo/Bar;II)V'],
}}}, open(sys.argv[1], "w"), ensure_ascii=False)
PY
r=$(run_prune n n-out.json)
case "${r#*|}" in
    *'cùng chữ ký trên base này: com/foo/Bar$2'*) ok "gợi ý đúng Bar\$2";;
    *) bad "không gợi ý được lớp đúng";;
esac

echo "== O. chữa lành: lớp ẩn danh đánh số lại -> tự đổi số theo EnclosingMethod =="
# Baz\$1 khai EnclosingMethod = (Baz, vien, (I)V). Bảng patch gọi Baz\$9 (số của
# base khác) với đúng chữ ký ctor của Baz\$1 -> phải tự đổi \$9 -> \$1 và vá được,
# KHÔNG bỏ method.
python3 - "$WORK/o.json" <<'PY'
import json, sys
json.dump({"com/foo/Baz.smali": {"methods": {
    "public vien(I)V": ['.method public vien(I)V',
                        '    new-instance v0, Lcom/foo/Baz$9;',
                        '    invoke-direct {v0, p0, p1}, Lcom/foo/Baz$9;-><init>(Lcom/foo/Baz;I)V',
                        '    return-void'],
}}}, open(sys.argv[1], "w"), ensure_ascii=False)
PY
r=$(run_prune o o-out.json)
check "mã thoát" "${r%%|*}" "0"
case "${r#*|}" in *'[prune] total=1 kept=1 dropped=0'*) ok "không bỏ method nào";; *) bad "vẫn bỏ method";; esac
case "${r#*|}" in *'HEAL   com/foo/Baz$9 -> com/foo/Baz$1'*) ok "báo đã đổi số";; *) bad "không báo HEAL";; esac
fixed=$(python3 -c "
import json
b=json.load(open(r'$WORK/o-out.json'))['com/foo/Baz.smali']['methods']['public vien(I)V']
t='\n'.join(b)
print('yes' if 'Baz\$1;-><init>' in t and 'Baz\$9' not in t else 'no')")
check "thân hàm đã trỏ lớp đúng" "$fixed" "yes"

echo "== P. chữa lành: hai lớp cùng chữ ký -> KHÔNG đoán, bỏ method =="
# Baz\$2 cũng khai EnclosingMethod = (Baz, vien, (I)V) với cùng ctor. Hai ứng
# viên thì không có căn cứ chọn - phải bỏ method thay vì đoán bừa.
cat > "$WORK/tree/com/foo/Baz\$2.smali" <<'SMALI'
.class public Lcom/foo/Baz$2;
.super Ljava/lang/Object;
.annotation system Ldalvik/annotation/EnclosingMethod;
    value = {
        "Lcom/foo/Baz;",
        "vien",
        "(I)V"
    }
.end annotation
.method constructor <init>(Lcom/foo/Baz;I)V
    .registers 3
    return-void
.end method
SMALI
r=$(run_prune o p-out.json)
case "${r#*|}" in *'[prune] total=1 kept=0 dropped=1'*) ok "không đoán bừa, bỏ method";; *) bad "đã đoán bừa";; esac
case "${r#*|}" in *'2 lớp cùng khai EnclosingMethod'*) ok "nói rõ vì sao không chữa";; *) bad "thiếu lý do không chữa";; esac
rm -f "$WORK/tree/com/foo/Baz\$2.smali"

echo
echo "-------------------------------------------"
echo "PASS $PASS   FAIL $FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
