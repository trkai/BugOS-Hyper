#!/bin/bash
# ---------------------------------------------------------------------------
# test_provision_patch.sh - kiểm tra bộ vá bộ chọn kiểu Gần đây (Provision).
#
# Không cần ROM, không cần APK: lấy nguyên khối python nhúng trong update.sh
# rồi chạy trên smali giả lập đúng hình dạng của bản OS4 thật.
#
#   Utils.smali                     khai báo getRecentsLayoutStyleNums(), KHÔNG
#                                   hề nhắc isSupportStackedLayout
#   RecentTaskStyleFragment.smali   khai báo isSupportStackedLayout() và
#                                   adjustLayoutByStyleCount(), chỉ GỌI
#                                   Utils.getRecentsLayoutStyleNums()
#
# nên log đúng phải là:
#   RecentTaskStyleFragment.smali:getRecentsLayoutStyleNums=khong-thay;
#   RecentTaskStyleFragment.smali:isSupportStackedLayout=da-vá;
#   RecentTaskStyleFragment.smali:adjustLayoutByStyleCount=da-nop;
#   Utils.smali:getRecentsLayoutStyleNums=da-vá
#
# Kịch bản:
#   A  ROM bình thường            -> vá đủ 2 hàm + nop removeView, rc 0
#   B  thiếu hẳn 1 hàm            -> rc 2 + dòng "THIEU: <tên>", KHÔNG ghi file
#   C  hàm còn nhưng đã vá rồi    -> da-roi, rc 1 (không có gì để làm)
#   D  removeView xuất hiện 2 lần -> bo-qua(2), không nop bừa
# ---------------------------------------------------------------------------
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRC="$HERE/../modfile/UpdateFile/Provision_RecentsStyle/update.sh"

command -v python3 >/dev/null 2>&1 || { echo "cần python3"; exit 1; }
[ -f "$SRC" ] || { echo "không thấy $SRC"; exit 1; }

WORK=$(mktemp -d 2>/dev/null || mktemp -d -t provpatch)
WORK=$(cd "$WORK" && pwd -W 2>/dev/null || pwd)
trap 'rm -rf "$WORK"' EXIT

# Lấy nguyên khối python nhúng, không chép tay để test không bị lệch bản.
awk '/<< .PYEOF.$/ { f = 1; next } f && /^PYEOF$/ { exit } f' "$SRC" > "$WORK/patch.py"
[ -s "$WORK/patch.py" ] || { echo "không trích được khối python từ update.sh"; exit 1; }

PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); echo "  [PASS] $1"; }
bad()  { FAIL=$((FAIL + 1)); echo "  [FAIL] $1"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (mong '$3', nhận '$2')"; fi; }

# --- fixture ---------------------------------------------------------------
mk_utils() {   # $1=đường dẫn  $2=1 -> bỏ hẳn khai báo getRecentsLayoutStyleNums
    mkdir -p "$(dirname "$1")"
    {
        echo '.class public final Lcom/android/provision/Utils;'
        echo ''
        echo '.method public constructor <init>()V'
        echo '    .locals 0'
        echo '    invoke-direct {p0}, Ljava/lang/Object;-><init>()V'
        echo '    return-void'
        echo '.end method'
        echo ''
        if [ "${2:-0}" = "1" ]; then
            # hồi quy: hàm biến mất, chỉ còn lời gọi ở nơi khác
            echo '.method public static helper(Landroid/content/Context;)I'
            echo '    .locals 1'
            echo '    const/4 v0, 0x0'
            echo '    return v0'
            echo '.end method'
        else
            echo '.method public static getRecentsLayoutStyleNums(Landroid/content/Context;)I'
            echo '    .locals 3'
            echo '    const/4 v3, 0x2'
            echo ''
            echo '    invoke-virtual {p0}, Landroid/content/Context;->getContentResolver()Landroid/content/ContentResolver;'
            echo '    move-result-object v0'
            echo '    return v3'
            echo '.end method'
        fi
    } > "$1"
}

mk_frag() {    # $1=đường dẫn  $2=1 -> thân hàm đã vá sẵn  $3=số lệnh removeView
    mkdir -p "$(dirname "$1")"
    {
        echo '.class public Lcom/android/provision/RecentTaskStyleFragment;'
        echo ''
        echo '.method public isSupportStackedLayout()Z'
        if [ "${2:-0}" = "1" ]; then
            echo '    .locals 1'
            echo '    const/4 v0, 0x1'
            echo '    return v0'
        else
            echo '    .locals 1'
            echo '    invoke-static {p0}, Lcom/android/provision/Utils;->getRecentsLayoutStyleNums(Landroid/content/Context;)I'
            echo '    move-result v0'
            echo '    const/4 v1, 0x3'
            echo '    if-lt v0, v1, :cond_0'
            echo '    const/4 v0, 0x1'
            echo '    return v0'
            echo '    :cond_0'
            echo '    const/4 v0, 0x0'
            echo '    return v0'
        fi
        echo '.end method'
        echo ''
        echo '.method public adjustLayoutByStyleCount()V'
        echo '    .locals 2'
        echo '    iget-object v0, p0, Lcom/android/provision/RecentTaskStyleFragment;->mVisualCheckGroup:Landroid/widget/LinearLayout;'
        echo '    iget-object v1, p0, Lcom/android/provision/RecentTaskStyleFragment;->mRecentStackedCheckBox:Landroid/widget/CheckBox;'
        echo '    invoke-virtual {v0, v1}, Landroid/view/ViewGroup;->removeView(Landroid/view/View;)V'
        if [ "${3:-1}" = "2" ]; then
            echo '    iget-object v1, p0, Lcom/android/provision/RecentTaskStyleFragment;->mOtherCheckBox:Landroid/widget/CheckBox;'
            echo '    invoke-virtual {v0, v1}, Landroid/view/ViewGroup;->removeView(Landroid/view/View;)V'
        fi
        echo '    return-void'
        echo '.end method'
    } > "$1"
}

run() {   # in ra: "<rc>|<stdout gộp>"
    local d="$1"; shift
    local out rc
    out=$(cd "$d" && python3 "$WORK/patch.py" "$@" 2>&1)
    rc=$?
    printf '%s|%s' "$rc" "$out"
}

# --- A: ROM bình thường -----------------------------------------------------
echo "A. ROM bình thường - cả hai hàm đều có"
A="$WORK/a"; mkdir -p "$A"; D="$A"
mk_utils "$D/Utils.smali"
mk_frag  "$D/RecentTaskStyleFragment.smali"
r=$(run "$D" "$D/Utils.smali" "$D/RecentTaskStyleFragment.smali")
rc=${r%%|*}; out=${r#*|}
check "rc = 0" "$rc" "0"
case "$out" in
    *"Utils.smali:getRecentsLayoutStyleNums=da-vá"*) ok "Utils.getRecentsLayoutStyleNums được vá" ;;
    *) bad "Utils.getRecentsLayoutStyleNums không được vá: $out" ;;
esac
case "$out" in
    *"RecentTaskStyleFragment.smali:isSupportStackedLayout=da-vá"*) ok "isSupportStackedLayout được vá" ;;
    *) bad "isSupportStackedLayout không được vá: $out" ;;
esac
case "$out" in
    *"adjustLayoutByStyleCount=da-nop"*) ok "removeView bị nop" ;;
    *) bad "removeView không bị nop: $out" ;;
esac
case "$out" in
    *"Utils.smali:isSupportStackedLayout"*) bad "log vẫn báo isSupportStackedLayout cho Utils.smali (nhiễu cũ)" ;;
    *) ok "không báo nhiễu isSupportStackedLayout cho Utils.smali" ;;
esac
case "$out" in
    *"THIEU:"*) bad "báo thiếu hàm dù ROM đủ: $out" ;;
    *) ok "không báo thiếu hàm" ;;
esac
grep -q 'const/4 v0, 0x3' "$D/Utils.smali" && ok "thân Utils thật sự đổi sang 0x3" \
    || bad "thân Utils không đổi"
grep -q 'const/4 v0, 0x1' "$D/RecentTaskStyleFragment.smali" && ok "thân fragment thật sự đổi sang 0x1" \
    || bad "thân fragment không đổi"
grep -q 'ViewGroup;->removeView' "$D/RecentTaskStyleFragment.smali" \
    && bad "removeView vẫn còn" || ok "removeView đã thành nop"
grep -q '\.annotation' "$D/Utils.smali" && bad "annotation bị mất" || ok "annotation giữ nguyên (không có để mất)"

# --- B: thiếu hẳn một hàm ---------------------------------------------------
echo "B. ROM nền mất khai báo getRecentsLayoutStyleNums"
D="$WORK/b"; mkdir -p "$D"
mk_utils "$D/Utils.smali" 1
mk_frag  "$D/RecentTaskStyleFragment.smali"
before_u=$(cat "$D/Utils.smali"); before_f=$(cat "$D/RecentTaskStyleFragment.smali")
r=$(run "$D" "$D/Utils.smali" "$D/RecentTaskStyleFragment.smali")
rc=${r%%|*}; out=${r#*|}
check "rc = 2 (báo hồi quy)" "$rc" "2"
case "$out" in
    *"THIEU: getRecentsLayoutStyleNums"*) ok "nêu đúng tên hàm thiếu" ;;
    *) bad "không nêu tên hàm thiếu: $out" ;;
esac
[ "$(cat "$D/Utils.smali")" = "$before_u" ] && ok "Utils.smali không bị ghi" \
    || bad "Utils.smali bị ghi dù thiếu hàm"
[ "$(cat "$D/RecentTaskStyleFragment.smali")" = "$before_f" ] && ok "fragment không bị ghi" \
    || bad "fragment bị ghi dù thiếu hàm"

# --- C: chạy lại trên cây đã vá (idempotency) -------------------------------
echo "C. Chạy lại trên cây A đã vá"
D="$A"
r=$(run "$D" "$D/Utils.smali" "$D/RecentTaskStyleFragment.smali")
rc=${r%%|*}; out=${r#*|}
check "rc = 1 (không có gì để làm)" "$rc" "1"
case "$out" in
    *"THIEU:"*) bad "báo thiếu hàm sai: $out" ;;
    *) ok "không báo thiếu hàm" ;;
esac
case "$out" in
    *"Utils.smali:getRecentsLayoutStyleNums=da-roi"*) ok "Utils nhận ra đã vá (da-roi)" ;;
    *) bad "Utils không nhận ra đã vá: $out" ;;
esac
case "$out" in
    *"isSupportStackedLayout=da-roi"*) ok "fragment nhận ra đã vá (da-roi)" ;;
    *) bad "fragment không nhận ra đã vá: $out" ;;
esac
[ "$(grep -c 'const/4 v0, 0x3' "$D/Utils.smali")" = "1" ] && ok "không nhân đôi thân hàm" \
    || bad "thân hàm bị vá chồng"

# --- D: removeView hai lần --------------------------------------------------
echo "D. adjustLayoutByStyleCount xoá 2 view"
D="$WORK/d"; mkdir -p "$D"
mk_utils "$D/Utils.smali"
mk_frag  "$D/RecentTaskStyleFragment.smali" 0 2
r=$(run "$D" "$D/Utils.smali" "$D/RecentTaskStyleFragment.smali")
out=${r#*|}
case "$out" in
    *"adjustLayoutByStyleCount=bo-qua(2)"*) ok "báo bo-qua(2), không nop bừa" ;;
    *) bad "không báo bo-qua(2): $out" ;;
esac
[ "$(grep -c 'ViewGroup;->removeView' "$D/RecentTaskStyleFragment.smali")" = "2" ] \
    && ok "cả hai removeView còn nguyên" || bad "removeView bị sửa bừa"

echo
if [ "$FAIL" -eq 0 ]; then
    echo "TAT CA PASS ($PASS kiem tra)"
    exit 0
fi
echo "CO $FAIL KIEM TRA THAT BAI ($PASS pass)"
exit 1
