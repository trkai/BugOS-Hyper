#!/usr/bin/env bash
# Test khoi "Nguon danh sach" trong bin/package/FCMFIX/fcm-fix.sh.
#
# Cach lam: TRICH NGUYEN VAN khoi code tu file that roi chay trong mot moi
# truong co stub cho pm/dumpsys/content/cmd. Nho vay test bam sat code dang
# chay, khong phai mot ban sao chep de roi lech dan.
#
#   bash bin/tools/test_keep_apps.sh
#
# Kiem 3 thu:
#   1. auto=true  -> gop danh sach khai tay + app nguoi dung co quyen thong bao
#   2. auto=false -> chi danh sach khai tay
#   3. auto rong  -> mac dinh BAT
# Va 2 bat bien o moi truong hop:
#   - app he thong (khong co trong pm list packages -3) KHONG duoc lot vao
#   - GMS khong bi xu ly lai (da lam o pk_disarm)
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
SRC="$HERE/../package/FCMFIX/fcm-fix.sh"
[ -f "$SRC" ] || { echo "khong thay $SRC"; exit 1; }

WORK=$(mktemp -d)
BLOCK="$WORK/block.sh"
PASS=0; FAIL=0; PASS0=0

ok()   { PASS=$((PASS+1)); echo "PASS  $*"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL  $*"; }

start=$(grep -n '^KEEP=\$(conf_get fcm_fix_keep_apps)' "$SRC" | cut -d: -f1)
end=$(grep -n '^rm -f "\$LIST"' "$SRC" | cut -d: -f1)
if [ -z "$start" ] || [ -z "$end" ]; then
    echo "FAIL  khong tim thay khoi 'Nguon danh sach' trong $SRC"
    exit 1
fi
sed -n "${start},${end}p" "$SRC" > "$BLOCK"
# Duong dan tuong doi: tranh guard safe-delete cua moi truong Windows.
sed -i 's#^LIST=.*#LIST="list.txt"#' "$BLOCK"

# Dong don dep phai co trong source that, nhung phai bo khoi ban trich thi
# test moi doc lai duoc file ket qua.
if grep -qx 'rm -f "\$LIST"' "$SRC"; then PASS0=1; else PASS0=0; fi
sed -i '/^rm -f "\$LIST"$/d' "$BLOCK"

cat > "$WORK/harness.sh" <<'STUB'
AUTO_VAL="$AUTO_VAL"
conf_get() {
    case "$1" in
        fcm_fix_keep_apps) echo "tw.nekomimi.nekogram,com.foo.bar" ;;
        fcm_fix_keep_auto) echo "$AUTO_VAL" ;;
    esac
}
say() { echo "[say] $*"; }
pm() {
    [ "$1" = "list" ] || return 0
    # KHONG co com.system.only: do la app he thong.
    # CO com.google.android.gms: de kiem nhanh skip.
    printf 'package:com.zing.zalo\npackage:com.facebook.orca\npackage:com.android.chrome\n'
    printf 'package:com.google.android.gms\npackage:tw.nekomimi.nekogram\n'
}
dumpsys() {
    cat <<'EOF'
  Package [com.zing.zalo] (abc):
      android.permission.POST_NOTIFICATIONS: granted=true
  Package [com.facebook.orca] (def):
      android.permission.POST_NOTIFICATIONS: granted=true
  Package [com.android.chrome] (ghi):
      android.permission.POST_NOTIFICATIONS: granted=true
  Package [com.system.only] (jkl):
      android.permission.POST_NOTIFICATIONS: granted=true
  Package [com.google.android.gms] (mno):
      android.permission.POST_NOTIFICATIONS: granted=true
  Package [com.no.notif] (pqr):
      android.permission.POST_NOTIFICATIONS: granted=false
EOF
}
content() { :; }
cmd() { :; }
STUB
cat "$BLOCK" >> "$WORK/harness.sh"

run_case() {
    local auto_val="$1" label="$2" expect="$3" out got
    rm -f "$WORK/list.txt" 2>/dev/null
    out=$(cd "$WORK" && AUTO_VAL="$auto_val" bash harness.sh 2>&1)
    got=$(sort -u "$WORK/list.txt" 2>/dev/null | tr '\n' ',' | sed 's/,$//')
    if [ "$got" = "$expect" ]; then ok "$label danh sach dung"; else
        bad "$label danh sach sai"
        echo "      mong doi: $expect"
        echo "      thuc te : $got"
        echo "$out" | sed 's/^/      | /'
    fi
    case "$out" in
        *"com.google.android.gms ->"*) bad "$label gms bi xu ly lai" ;;
        *) ok "$label gms duoc skip" ;;
    esac
    case "$got" in
        *com.system.only*) bad "$label app he thong lot vao" ;;
        *) ok "$label app he thong bi loai" ;;
    esac
}

echo "== khoi trich: dong $start-$end =="
[ "$PASS0" -eq 1 ] && ok "source co dong don dep rm -f LIST" || bad "source thieu dong don dep"
echo

EXPECT_ALL="com.android.chrome,com.facebook.orca,com.foo.bar,com.google.android.gms,com.zing.zalo,tw.nekomimi.nekogram"
run_case "true"  "auto=true " "$EXPECT_ALL"
run_case "false" "auto=false" "com.foo.bar,tw.nekomimi.nekogram"
run_case ""      "auto rong " "$EXPECT_ALL"

echo
echo "==== PASS=$PASS FAIL=$FAIL ===="
rm -rf "$WORK" 2>/dev/null
[ "$FAIL" -eq 0 ] && [ "$PASS0" -eq 1 ]
