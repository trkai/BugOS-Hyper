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

Chế độ --patch-file là cổng chặn lúc build: apply.sh gọi ngay sau khi baksmali
một dex, TRƯỚC khi áp bảng patch, để bảng hỏng thì build đỏ chứ không ra ROM
xanh rồi máy tự reboot.

Mã thoát: 0 không có tham chiếu hỏng, 1 có, 2 không phân giải được gì (chỉ ở
chế độ quét cả thư mục - dấu hiệu cây smali không khớp bảng patch).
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
            try:
                with open(path, "r", encoding="utf-8", errors="replace") as f:
                    for line in f:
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


def main(argv):
    roots = []
    pdir = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        "..", "package", "PRECHINAFIX", "patches")
    pfile = None
    args = argv[1:]
    i = 0
    while i < len(args):
        if args[i] == "--patches" and i + 1 < len(args):
            pdir = args[i + 1]
            i += 2
        elif args[i] == "--patch-file" and i + 1 < len(args):
            pfile = args[i + 1]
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
    sys.stderr.write("  %d class\n" % len(index))

    bad = 0
    checked = 0
    resolved = 0
    seen = set()
    injected = set()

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
            for sig, body in ent.get("methods", {}).items():
                if not isinstance(body, list):
                    continue
                checked += 1
                for line in body:
                    line = line.strip()
                    if not line or line.startswith(("#", ".", ":")):
                        continue
                    for m in RE_REF.finditer(line):
                        tcls = m.group("cls")
                        tgt = index.get(tcls)
                        if tgt is None:
                            continue  # class ngoài cây (framework, thư viện)
                        resolved += 1
                        member = m.group("mem")
                        if m.group("fld"):
                            want = "%s:%s" % (member, m.group("fld"))
                            kind = "FIELD"
                            ok = lookup(index, tcls, want, "f")
                        else:
                            want = "%s(%s)%s" % (member, m.group("sig"), m.group("ret"))
                            kind = "METHOD"
                            ok = lookup(index, tcls, want, "m")
                        if ok is True or ok is None:
                            # None: có lớp cha nằm ngoài cây đang xét nên
                            # không dám khẳng định thiếu.
                            continue
                        key = (kind, tcls, want)
                        if key in seen:
                            continue
                        seen.add(key)
                        bad += 1
                        print("THIEU %-6s %s -> %s" % (kind, tcls, want))
                        print("             dùng trong %s -> %s" % (cls, sig))
                        print("             %s" % line)

    print()
    print("đã kiểm %d method, %d tham chiếu nội bộ, %d hỏng" % (checked, resolved, bad))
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
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
