#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Soi bảng patch: mọi tham chiếu trong thân hàm vá có thật trong ROM không.

Vì sao cần
----------
Bảng patch được sinh từ base 4.0.6.0. Khi build trên base 4.0.7.0, mọi method
vẫn "khớp tên + chữ ký" nên apply_patches.py báo vá thành công, nhưng THÂN hàm
là của bản cũ. Nếu thân đó gọi một lớp ẩn danh (GreezeManagerService$11) hay một
accessor -$$Nest$m... mà bản mới đã đánh số lại, thì lúc build không ai biết -
chỉ đến khi máy chạy mới nổ:

    java.lang.NoSuchMethodError: No direct method
      <init>(Lcom/miui/server/greeze/GreezeManagerService;ILjava/lang/String;Ljava/lang/String;)V
      in class Lcom/miui/server/greeze/GreezeManagerService$11;
        at ...GreezeManagerService.thawUid(GreezeManagerService.java:760)

system_server chết -> máy "tự reboot". Đúng lỗi gặp ở build #165.

Cách làm
--------
1. Lập chỉ mục mọi class trong cây smali: method "ten(chuKy)ret", field "ten:type".
2. Với từng method trong bảng patch, đọc thân hàm, rút ra mọi tham chiếu
   L<class>;-><member> và L<class>;-><field>:<type>.
3. Class nào có trong cây thì kiểm tra member có thật không; class ngoài cây
   (framework, thư viện) thì bỏ qua.

Dùng:
  verify_patch_refs.py <cây smali> [<cây smali> ...] [--patches <thư mục>]
  verify_patch_refs.py <cây smali> --patch-file <một bảng.json>
  verify_patch_refs.py <cây smali> --patch-file <bảng.json> --prune <bảng-ra.json>

Chế độ --patch-file là cổng chặn lúc build: apply.sh gọi ngay sau khi baksmali
một dex, TRƯỚC khi áp bảng patch, để bảng hỏng thì build đỏ chứ không ra ROM
xanh rồi máy tự reboot.

Chế độ --prune là đường ĐA THIẾT BỊ. Bảng patch sinh từ một base; build trên
máy khác thì một phần bảng không còn đúng. Thay vì chết cả file, --prune ghi ra
một bảng đã lọc: giữ method chứng minh được là an toàn, loại method còn lại
(ROM sẽ chạy code gốc của nó). Loại một method không thể gây NoSuchMethodError
vì không thân hàm nào bị thay. Dòng "[prune] total= kept= dropped=" trên stdout
để apply.sh quyết định có nên bỏ cả file hay không.

Mã thoát: 0 không có tham chiếu hỏng (hoặc đã prune xong), 1 có, 2 không phân
giải được gì (chỉ ở chế độ quét cả thư mục - dấu hiệu cây smali không khớp bảng
patch).
"""
import json
import os
import re
import sys

# .method public static foo(ILjava/lang/String;)V
RE_METHOD = re.compile(r"^\.method\s+(?:[\w\- ]+\s+)?([\w$<>]+)\(([^)]*)\)(\S+)")
# .field public final mFoo:I   |   .field private mBar:Ljava/lang/String;
RE_FIELD = re.compile(r"^\.field\s+(?:[\w\- ]+\s+)?([\w$]+):(\S+)")
# tham chiếu trong thân hàm
# Tên lớp PHẢI cho phép '$' (lớp ẩn danh: GreezeManagerService$11). Bản đầu
# dùng [\w/$]+ nên dừng ở '$' và bỏ qua đúng những tham chiếu cần bắt.
# Nhóm có tên: 'fld' chỉ tồn tại khi là FIELD. Bản trước dùng m.group(3) làm cờ
# "là method", nhưng nhánh field cũng chiếm group 3 -> field bị báo thành method
# và sinh ra hơn 1400 báo động giả.
RE_REF = re.compile(
    r"L(?P<cls>[^;]+);->(?P<mem>[\w$<>]+)"
    r"(?:\((?P<sig>[^)]*)\)(?P<ret>\S+)|:(?P<fld>\S+))"
)
# Khóa trong "added": "public static foo(ILjava/lang/String;)V" - không có chữ
# ".method" ở đầu, nên RE_METHOD không dùng lại được.
RE_KEY = re.compile(r"^(?:[\w\- ]+\s+)?([\w$<>]+)\(([^)]*)\)(\S+)$")


def sig_norm(key):
    """'public freezeFloatWins(Ljava/util/List;...)V' -> 'freezeFloatWins(...)V'.

    Bảng patch ghi khóa kèm access modifier ("public", "private static"...),
    còn chỉ mục smali chỉ giữ tên + chữ ký. Không chuẩn hoá thì mọi method đều
    bị coi là "không có trên base" và prune xoá sạch bảng.
    """
    m = RE_KEY.match(key.strip())
    if not m:
        return key.strip()
    return "%s(%s)%s" % (m.group(1), m.group(2), m.group(3))

# Thành viên của java.lang.Object, khai sẵn.
#
# VÌ SAO CẦN: Object không nằm trong cây smali của APK/jar nào, nên khi một lớp
# có `.super Ljava/lang/Object;` thì lookup() không đi tiếp được và trả None
# ("không kết luận"). Mà gần như MỌI lớp ẩn danh / lambda đều kế thừa Object -
# đúng nhóm lớp hay bị đánh số lại khi build lại APK. Hệ quả: bỏ sót đúng loại
# lỗi mà công cụ này sinh ra để bắt.
#
# Khai sẵn Object thì lookup() kết luận được: không thấy thành viên trong Object
# và không còn lớp cha nào chưa biết -> chắc chắn thiếu.
STUB = {
    "java/lang/Object": {
        "m": {
            "<init>()V",
            "equals(Ljava/lang/Object;)Z",
            "hashCode()I",
            "toString()Ljava/lang/String;",
            "getClass()Ljava/lang/Class;",
            "clone()Ljava/lang/Object;",
            "finalize()V",
            "notify()V",
            "notifyAll()V",
            "wait()V",
            "wait(J)V",
            "wait(JI)V",
            "registerNatives()V",
        },
        "f": set(),
        "s": set(),
    },
}


def index_tree(root, index):
    """index: class -> {'m': set('name(sig)ret'), 'f': set('name:type')}"""
    for dirpath, _dirs, files in os.walk(root):
        for name in files:
            if not name.endswith(".smali"):
                continue
            path = os.path.join(dirpath, name)
            # PHẢI đổi \ -> / : trên Windows os.path.relpath trả "com\\miui\\...",
            # còn khoá trong bảng patch là "com/miui/...". Không đổi thì mọi
            # class đều "không có trong cây" -> bỏ qua hết -> báo 0 lỗi sai.
            cls = os.path.relpath(path, root).replace(os.sep, "/")[: -len(".smali")]
            entry = index.setdefault(cls, {"m": set(), "f": set(), "s": set()})
            # EnclosingMethod: trình biên dịch tự ghi lớp ẩn danh này thuộc
            # method nào. Đây là sự thật của base, không phải suy đoán - dùng để
            # tìm lại đúng lớp khi nó bị đánh số lại ở base khác.
            enc = None
            enc_parts = []
            try:
                with open(path, "r", encoding="utf-8", errors="replace") as f:
                    for line in f:
                        s = line.strip()
                        if enc is not None:
                            if s.startswith(".end annotation"):
                                if len(enc_parts) >= 3:
                                    outer = enc_parts[0]
                                    if outer.startswith("L") and outer.endswith(";"):
                                        outer = outer[1:-1]
                                    enc = (outer, enc_parts[1], enc_parts[2])
                                    entry["e"] = enc
                                enc = None
                                continue
                            for mm in re.finditer(r'"([^"]*)"', s):
                                enc_parts.append(mm.group(1))
                            continue
                        if s.startswith(".annotation system Ldalvik/annotation/EnclosingMethod;"):
                            enc = "start"
                            enc_parts = []
                            continue
                        if line.startswith(".method"):
                            m = RE_METHOD.match(line.rstrip())
                            if m:
                                entry["m"].add("%s(%s)%s" % (m.group(1), m.group(2), m.group(3)))
                        elif line.startswith(".super") or line.startswith(".implements"):
                            m = re.search(r"L([^;]+);", line)
                            if m:
                                entry["s"].add(m.group(1))
                        elif line.startswith(".field"):
                            m = RE_FIELD.match(line.rstrip())
                            if m:
                                entry["f"].add("%s:%s" % (m.group(1), m.group(2)))
            except OSError:
                continue


def index_additions(index, table):
    """Nạp member mà CHÍNH bảng patch này sẽ thêm, trả về set class mới toanh.

    Vì sao phải nạp: bảng có hai khóa sinh ra thành viên mới -
      "added"   thêm method vào một lớp đã có trong base
      "_newfile" tạo cả lớp mới (nội dung nằm trong "_body")
    Thân hàm vá được phép gọi thẳng vào những member đó, và sau khi
    apply_patches.py chạy thì chúng CHẮC CHẮN tồn tại. Nếu chỉ lập chỉ mục từ cây
    smali (trạng thái TRƯỚC vá) thì tham chiếu hợp lệ bị báo THIEU và build dừng.

    Đã xảy ra thật, build 05/12/2026: DeviceBasicInfoPresenter.initData (vá) gọi
    ParseMiShopDataUtils->getItemTitle(Context;JSONObject;)String, mà method đó
    do chính bảng thêm vào -> PRECHINAFIX dừng, build đỏ.

    Trả về set class KHÔNG có trong cây, để bộ lọc "bảng này có thuộc cây này
    không" không bị đánh lừa bởi lớp do bảng trước vừa bơm vào.
    """
    fresh = set()
    for fname, ent in table.items():
        cls = fname[: -len(".smali")] if fname.endswith(".smali") else fname
        body = ent.get("_body")
        is_new = isinstance(body, str)

        # Lớp không có trong cây VÀ bảng không tạo file mới: apply_file() trong
        # apply_patches.py sẽ bỏ qua khóa "added" (nó chỉ báo thiếu "methods"),
        # nên method đó KHÔNG hề được thêm. Đừng nạp - để tham chiếu vào nó vẫn
        # bị báo THIEU đúng như lúc chạy thật, thay vì che mất lỗi.
        if cls not in index and not is_new:
            continue

        e = index.get(cls)
        if e is None:
            e = {"m": set(), "f": set(), "s": set()}
            index[cls] = e
            fresh.add(cls)

        for key in (ent.get("added") or {}):
            m = RE_KEY.match(key.strip())
            if m:
                e["m"].add("%s(%s)%s" % (m.group(1), m.group(2), m.group(3)))

        if is_new:
            for line in body.splitlines():
                line = line.strip()
                if line.startswith(".method"):
                    m = RE_METHOD.match(line)
                    if m:
                        e["m"].add("%s(%s)%s" % (m.group(1), m.group(2), m.group(3)))
                elif line.startswith(".super") or line.startswith(".implements"):
                    m = re.search(r"L([^;]+);", line)
                    if m:
                        e["s"].add(m.group(1))
                elif line.startswith(".field"):
                    m = RE_FIELD.match(line)
                    if m:
                        e["f"].add("%s:%s" % (m.group(1), m.group(2)))
    return fresh


def lookup(index, cls, want, kind, seen=None):
    """Tra member. Trả True / False / None (None = không kết luận được).

    - Đi lên .super/.implements vì field/method thừa kế là hợp lệ.
    - <init>/<clinit> KHÔNG bao giờ thừa kế: constructor phải khai ngay trong
      lớp đó, nên chỉ tra đúng lớp, không đi lên.
    - Lớp cha không có trong chỉ mục (PhoneWindowManager ở services.jar...) thì
      không thể kết luận thiếu -> None, để không báo động giả.
    """
    if seen is None:
        seen = set()
    if cls in seen:
        return False
    seen.add(cls)
    entry = index.get(cls)
    if entry is None:
        return None
    if want in entry[kind]:
        return True
    if want.startswith("<init>") or want.startswith("<clinit>"):
        return False
    unknown = False
    for parent in entry.get("s", ()):
        r = lookup(index, parent, want, kind, seen)
        if r is True:
            return True
        if r is None:
            unknown = True
    return None if unknown else False


def find_candidates(index, cls, want, kind, limit=10):
    """Lớp KHÁC trong cây có đúng thành viên đang bị báo thiếu.

    Vì sao cần: khi trinh biên dịch đánh số lại lớp ẩn danh (Foo$11 -> Foo$12),
    thân hàm cũ gọi Foo$11-><init>(...) và bị báo thiếu - trong khi lớp đúng vẫn
    nằm đó, chỉ mang số khác.

    Sắp xếp theo tên: bản trước lấy 3 cái đầu theo thứ tự os.walk, mà thứ tự đó
    đổi giữa các lần chạy -> cùng một ROM cho hai danh sách khác nhau (build
    14:22 ra $18/$14, build 14:40 ra $6/$CallbackDeathRecipient). Danh sách
    không ổn định thì không dùng để kết luận được gì.

    Chỉ tìm trong các lớp CÙNG tên gốc (Foo$* của chính Foo) để không gợi ý một
    lớp chẳng liên quan chỉ vì tình cờ trùng chữ ký.
    """
    key = "m" if kind == "METHOD" else "f"
    stem = cls.split("$", 1)[0]
    out = []
    for c in sorted(index):
        if c == cls or not c.startswith(stem + "$"):
            continue
        if want in index[c].get(key, ()):
            out.append(c)
    if len(out) > limit:
        return ", ".join(out[:limit]) + " ... (+%d nữa)" % (len(out) - limit)
    return ", ".join(out)


def heal_refs(index, cls, sig, body, enc_total=0):
    """Đổi số lớp ẩn danh bị đánh số lại, dựa vào annotation EnclosingMethod.

    Vì sao cần: bảng patch lưu nguyên thân hàm, trong đó có
        new-instance v12, Lcom/foo/Bar$12;
        invoke-direct {v12, ...}, Lcom/foo/Bar$12;-><init>(...ILjava/lang/String;Ljava/lang/String;)V
    Base khác đánh số lớp ẩn danh khác đi -> $12 vẫn tồn tại nhưng là lớp KHÁC,
    constructor khác chữ ký -> NoSuchMethodError lúc chạy.

    Trình biên dịch có ghi lại sự thật này: mỗi lớp ẩn danh mang annotation
    EnclosingMethod chỉ rõ nó thuộc lớp + method + chữ ký nào. Đối chiếu ba thứ
    đó là biết ngay lớp đúng, không phải đoán theo số.

    Trả (thân mới, [(số cũ, số mới)], ghi chú). Không chắc chắn thì trả nguyên
    trạng - thà bỏ method còn hơn đoán bừa rồi ghi thân hàm sai vào
    system_server. Ghi chú nói RÕ vì sao không chữa được, vì "0 lớp tự sửa"
    không cho biết là do annotation bị strip hay do có nhiều ứng viên.
    """
    m = RE_KEY.match(sig.strip())
    if not m:
        return body, [], ""
    name, args, ret = m.group(1), m.group(2), m.group(3)
    desc = "(%s)%s" % (args, ret)

    # Lớp ẩn danh mà thân hàm nhắc tới nhưng base này không có.
    missing = set()
    pat = re.compile(r"L(%s\$[0-9]+);" % re.escape(cls))
    for line in body:
        for mm in pat.finditer(line):
            if mm.group(1) not in index:
                missing.add(mm.group(1))
    if not missing:
        return body, [], ""

    # Lớp ẩn danh thuộc ĐÚNG method đang vá, theo lời trình biên dịch.
    # Bỏ $$ExternalSyntheticLambda: lambda do trình biên dịch sinh, không phải
    # lớp ẩn danh mà `new-instance` trong thân hàm đang nhắm tới. Thay bằng nó
    # thì cú pháp ctor không còn khớp và ngữ nghĩa cũng khác.
    owned = [c for c in sorted(index)
             if index[c].get("e") and index[c]["e"][0] == cls
             and index[c]["e"][1] == name and index[c]["e"][2] == desc
             and "$$ExternalSyntheticLambda" not in c]

    if not owned:
        if enc_total == 0:
            return body, [], "cây smali không còn EnclosingMethod (bị strip) - không tự chữa được"
        return body, [], "không lớp nào khai EnclosingMethod cho method này"

    new_body = list(body)
    changes = []
    note = ""
    for old in sorted(missing):
        # Chữ ký constructor mà thân hàm đang gọi - dùng để phân biệt khi một
        # method có nhiều lớp ẩn danh (freezeFloatWins, thawUid đều vậy).
        want_ctor = None
        cpat = re.compile(r"L%s;-><init>\(([^)]*)\)V" % re.escape(old))
        for line in body:
            mm = cpat.search(line)
            if mm:
                want_ctor = "<init>(%s)V" % mm.group(1)
                break
        cands = [c for c in owned if want_ctor is None or want_ctor in index[c]["m"]]
        if len(cands) != 1:
            note = "%d lớp cùng khai EnclosingMethod cho method này - không phân biệt được" % len(cands)
            continue
        new = cands[0]
        new_body = [l.replace("L%s;" % old, "L%s;" % new) for l in new_body]
        changes.append((old, new))
    if changes and not note:
        note = ""
    return new_body, changes, note


def main(argv):
    roots = []
    pdir = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        "..", "package", "PRECHINAFIX", "patches")
    pfile = None
    prune_path = None
    args = argv[1:]
    i = 0
    while i < len(args):
        if args[i] == "--patches" and i + 1 < len(args):
            pdir = args[i + 1]
            i += 2
        elif args[i] == "--patch-file" and i + 1 < len(args):
            pfile = args[i + 1]
            i += 2
        elif args[i] == "--prune" and i + 1 < len(args):
            prune_path = args[i + 1]
            i += 2
        else:
            roots.append(args[i])
            i += 1
    if not roots:
        sys.stderr.write(__doc__)
        return 2

    # Danh sách bảng cần kiểm. Chế độ một file dùng cho cổng chặn lúc build.
    if pfile:
        if not os.path.isfile(pfile):
            sys.stderr.write("khong thay bang patch: %s\n" % pfile)
            return 2
        tables = [pfile]
    else:
        tables = [os.path.join(pdir, n) for n in sorted(os.listdir(pdir))
                  if n.endswith(".json")]

    index = {}
    for cls, ent in STUB.items():
        index.setdefault(cls, {"m": set(ent["m"]), "f": set(ent["f"]),
                               "s": set(ent["s"])})
    for r in roots:
        sys.stderr.write("index %s ...\n" % r)
        index_tree(r, index)
    # Đếm lớp có EnclosingMethod: nếu bằng 0 thì cả cây đã bị strip annotation,
    # và bước tự chữa lớp ẩn danh chắc chắn không chạy được - nói thẳng ra thay
    # vì để log chỉ ghi "0 lớp tự sửa" mà không rõ nguyên nhân.
    enc_total = sum(1 for e in index.values() if e.get("e"))
    sys.stderr.write("  %d class (%d co EnclosingMethod)\n" % (len(index), enc_total))

    bad = 0
    checked = 0
    resolved = 0
    seen = set()
    injected = set()
    # Có method nào bị loại vì lý do cứng không. Dùng cho mã thoát thay vì
    # `bad`, vì `bad` đếm tham chiếu đã khử trùng.
    any_bad = False

    # Chế độ --prune: bảng patch sinh từ một base, còn build có thể chạy trên
    # base khác (máy khác / bản ROM khác). Thay vì "hỏng một method là chết cả
    # file", ghi lại từng method KHÔNG chứng minh được là an toàn rồi xuất một
    # bảng đã lọc - phần còn lại vẫn vá, phần bị loại giữ nguyên bản gốc của ROM.
    #
    # Vì sao an toàn: method bị loại thì KHÔNG bị thay thân, tức ROM chạy đúng
    # code gốc của nó. Không thể có NoSuchMethodError từ thân hàm cũ. Đây là
    # thoái hoá về "ROM gốc", không phải "ROM vá nửa vời".
    drop = {}          # fname -> {sig gốc trong bảng: lý do}
    pruned_table = {}
    healed = {}        # (fname, sig) -> thân đã sửa số lớp ẩn danh
    tbl_total = 0

    for path in tables:
        with open(path, encoding="utf-8") as f:
            table = json.load(f)

        # Chế độ quét cả thư mục: chỉ kiểm bảng thuộc về cây đang xét.
        #
        # Không lọc thì mọi bảng bị đối chiếu với mọi cây, và vì mỗi APK/jar đều
        # đóng gói kotlin riêng (phiên bản khác nhau), tham chiếu kotlin trong
        # bảng của SystemUI bị đem so với kotlin của miui-services -> báo hỏng
        # sai. Một bảng mà không lớp nào của nó có trong cây thì bảng đó không
        # thuộc cây này.
        #
        # Chế độ --patch-file KHÔNG lọc: người gọi đã tự chọn đúng cặp, và bảng
        # có thể chỉ vá một lớp nằm ngoài cây (vd. patch ColorOS).
        if not pfile:
            own = 0
            for k in table:
                kk = k[: -len(".smali")] if k.endswith(".smali") else k
                if kk in index and kk not in injected:
                    own += 1
                    break
            if not own:
                continue

        # Kiểm tham chiếu trên trạng thái SAU vá: member do bảng này thêm vào
        # ("added" / "_newfile") phải có mặt trước khi soi, nếu không thân hàm
        # vá gọi vào chúng sẽ bị báo THIEU oan.
        injected |= index_additions(index, table)

        for fname, ent in table.items():
            cls = fname[: -len(".smali")] if fname.endswith(".smali") else fname
            # Lớp do chính bảng tạo ra (_newfile) thì không có gì để đối chiếu -
            # nó sẽ được ghi mới, mọi tham chiếu bên trong là của tác giả bảng.
            is_new = isinstance(ent.get("_body"), str)
            for sig, body in ent.get("methods", {}).items():
                if not isinstance(body, list):
                    continue
                checked += 1

                # Hai lý do loại KHÔNG nằm trong thân hàm: bản thân method đích
                # không còn. apply_patches.py so tên + chữ ký với file smali của
                # lớp, không tìm thấy thì trả exit 2 và cả file không được vá.
                reason = None
                if not is_new:
                    if cls not in index:
                        reason = "lớp không có trên base này"
                    elif sig_norm(sig) not in index[cls]["m"]:
                        reason = "method không có trên base này"
                if reason:
                    drop.setdefault(fname, {})[sig] = reason
                    print("BỎ     %-6s %s -> %s  (%s)" % ("METHOD", cls, sig, reason))
                    # Chế độ chặn build: method đích không còn cũng là lỗi cứng,
                    # y như tham chiếu hỏng - apply_patches.py sẽ trả exit 2 và
                    # cả file không được vá.
                    if not prune_path:
                        any_bad = True
                    continue

                # Đa thiết bị: trước khi kết luận "hỏng", thử tìm lại đúng lớp
                # ẩn danh theo EnclosingMethod. Sửa được thì dùng thân đã sửa.
                heal_note = ""
                if prune_path:
                    body, fixed, heal_note = heal_refs(index, cls, sig, body, enc_total)
                    if fixed:
                        for old, new in fixed:
                            print("HEAL   %s -> %s" % (old, new))
                        healed[(fname, sig)] = body

                ref_bad = False
                # Thành viên hỏng ĐẦU TIÊN, để dòng BỎ nói rõ vì sao. Không có
                # nó thì log chỉ còn "bỏ 3" mà người đọc không biết bỏ cái gì -
                # đúng lỗ hổng gặp ở build dada 05/12/2026 (ba method Greeze bị
                # loại qua nhánh này, và nhánh này khi đó không in dòng nào).
                first_bad = None   # (lớp, thành viên, kind)
                for line in body:
                    line = line.strip()
                    if not line or line.startswith(("#", ".", ":")):
                        continue
                    for m in RE_REF.finditer(line):
                        tcls = m.group("cls")
                        tgt = index.get(tcls)
                        member = m.group("mem")
                        if m.group("fld"):
                            want = "%s:%s" % (member, m.group("fld"))
                            kind = "FIELD"
                        else:
                            want = "%s(%s)%s" % (member, m.group("sig"), m.group("ret"))
                            kind = "METHOD"
                        if tgt is None:
                            # Lớp không có trong cây: thường là framework/thư viện
                            # -> không kết luận được, bỏ qua.
                            #
                            # NHƯNG nếu đây là lớp ẩn danh mà lớp CHA của nó CÓ
                            # trong cây thì nó thuộc cây đang xét, và vắng mặt là
                            # thiếu thật. Bản trước bỏ qua mọi trường hợp nên một
                            # lớp ẩn danh bị xoá hẳn vẫn được coi là hợp lệ: thân
                            # hàm vá được ghi vào, máy chết lúc chạy bằng
                            # NoClassDefFoundError thay vì bị chặn ở build.
                            stem = tcls.split("$", 1)[0]
                            if "$" in tcls and stem in index:
                                ref_bad = True
                                if first_bad is None:
                                    first_bad = (tcls, want, kind)
                                key = ("CLASS", tcls, want)
                                if key not in seen:
                                    seen.add(key)
                                    bad += 1
                                    print("THIEU CLASS  %s  (lớp cha %s có trong cây, lớp này không)"
                                          % (tcls, stem))
                                    print("             dùng trong %s -> %s" % (cls, sig))
                                    print("             %s" % line)
                            continue
                        resolved += 1
                        ok = lookup(index, tcls, want, "f" if kind == "FIELD" else "m")
                        if ok is True or ok is None:
                            # None: có lớp cha nằm ngoài cây đang xét nên
                            # không dám khẳng định thiếu.
                            continue
                        ref_bad = True
                        if first_bad is None:
                            first_bad = (tcls, want, kind)
                        key = (kind, tcls, want)
                        if key in seen:
                            continue
                        seen.add(key)
                        bad += 1
                        print("THIEU %-6s %s -> %s" % (kind, tcls, want))
                        print("             dùng trong %s -> %s" % (cls, sig))
                        print("             %s" % line)

                if ref_bad:
                    fcls, fwant, fkind = first_bad
                    reason = "thân hàm gọi %s->%s (không có trên base)" % (fcls, fwant)
                    # Lớp ẩn danh bị đánh số lại: lớp ĐÚNG vẫn nằm trong cây, chỉ
                    # mang số khác. Chỉ ra ứng viên thì việc sửa bảng patch chỉ
                    # còn là đổi một con số, không phải tải lại ROM 8 GB.
                    if "$" in fcls:
                        cand = find_candidates(index, fcls, fwant, fkind)
                        if cand:
                            reason += " | cùng chữ ký trên base này: %s" % cand
                    if heal_note:
                        reason += " | " + heal_note
                    drop.setdefault(fname, {})[sig] = reason
                    print("BỎ     %-6s %s -> %s  (%s)" % ("METHOD", cls, sig, reason))
                    # Mã thoát tính theo any_bad, không theo `bad`: `bad` đếm
                    # tham chiếu hỏng đã khử trùng, nên một method có thể bị loại
                    # mà không tăng `bad` (member đó đã báo ở method khác).
                    if not prune_path:
                        any_bad = True

        # Xuất bảng đã lọc. Giữ nguyên "added" / "_newfile" / "_body": chúng tạo
        # thành viên MỚI nên không có gì trên base để đối chiếu, và bỏ chúng đi
        # sẽ làm những method được giữ lại gọi vào khoảng trống.
        if prune_path:
            kept_ent = {}
            tbl_total += sum(len(e.get("methods") or {}) for e in table.values())
            for fname, ent in table.items():
                rest = {k: v for k, v in ent.items() if k != "methods"}
                gone = drop.get(fname, {})
                keep = {}
                for s, b in (ent.get("methods") or {}).items():
                    if s in gone:
                        continue
                    keep[s] = healed.get((fname, s), b)
                if keep:
                    rest["methods"] = keep
                if keep or rest.get("added") or rest.get("_newfile") or rest.get("_body"):
                    kept_ent[fname] = rest
            pruned_table.update(kept_ent)

    print()
    print("đã kiểm %d method, %d tham chiếu nội bộ, %d hỏng" % (checked, resolved, bad))

    if prune_path:
        dropped = sum(len(v) for v in drop.values())
        print("[prune] total=%d kept=%d dropped=%d"
              % (tbl_total, tbl_total - dropped, dropped))
        try:
            with open(prune_path, "w", encoding="utf-8", newline="\n") as f:
                json.dump(pruned_table, f, ensure_ascii=False, indent=1)
                f.write("\n")
        except OSError as e:
            sys.stderr.write("khong ghi duoc bang da loc: %s\n" % e)
            return 2
        # Chế độ prune KHÔNG bao giờ chặn build: mọi thứ không chứng minh được
        # đã bị loại khỏi bảng, phần còn lại chắc chắn áp được.
        return 0

    if resolved == 0:
        if pfile:
            # Bảng hợp lệ vẫn có thể chỉ trỏ ra ngoài cây (framework, thư viện).
            # Không kết luận được gì, nhưng cũng không phải lỗi -> đừng chặn build.
            print("GHI CHU: bang nay khong tham chieu class nao trong cay - bo qua")
            return 0
        # Không phân giải được tham chiếu nào = cây smali không khớp bảng patch
        # (sai đường dẫn, sai dex, hoặc lỗi chuẩn hoá đường dẫn). Báo 0 lỗi lúc
        # này là báo sai - phải thoát khác 0 để không ai tin nhầm.
        print("CANH BAO: khong phan giai duoc tham chieu nao - cay smali khong khop bang patch")
        return 2
    return 0 if not any_bad else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
