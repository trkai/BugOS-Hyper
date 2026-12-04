#!/usr/bin/env python3
"""Áp bảng patch method vào một cây smali đã decompile.

    python3 apply_patches.py <smali_tree> <patch.json> [-v|--verbose]

Không có -v (mặc định khi build): chỉ in cảnh báo THIẾU ra stderr, im lặng khi
áp đủ. Caller đã in "Tên.apk: vá N dex" nên không cần thêm.

Với mỗi entry trong JSON:
  - "_newfile": ghi nguyên nội dung thành file mới (đường dẫn tương đối rel).
  - "methods": tìm .method có chữ ký khớp trong cây, thay toàn bộ thân
    (.method ... .end method) bằng thân trong JSON.
  - "subs": thay MỘT dòng lệnh bên trong một method, không cần chép lại thân
    hàm. Mỗi mục:
        {"method": "foo(I)V", "from": "if-nez v7, :cond_132",
         "to": "goto :cond_132", "count": 1}
    So khớp sau khi strip() hai đầu (bỏ khác biệt thụt lề giữa các bản
    baksmali), giữ nguyên thụt lề của dòng gốc khi ghi. "count" mặc định 1:
    khớp sai số lần là LỖI, không ghi file - thà không vá còn hơn vá nửa vời.
    Đây là đường duy nhất sửa được hàm lớn (hàng trăm dòng) mà không phải chép
    lại toàn bộ thân hàm vào bảng patch.

So khớp chữ ký theo TÊN + KIỂU THAM SỐ + KIỂU TRẢ VỀ ở cuối dòng .method, bỏ
qua access flag (public/private/blacklist...) để không lệch khi Xiaomi đổi.

Thoát 0 nếu áp được hết, 2 nếu có method không tìm thấy (đã in danh sách).
"""
import json
import os
import re
import sys

SIG_RE = re.compile(r'^\s*\.method\s+(.*)$')


def sig_of(line):
    """.method public blacklist foo(I)V  ->  'foo(I)V'"""
    m = SIG_RE.match(line)
    if not m:
        return None
    parts = m.group(1).strip().split()
    return parts[-1] if parts else None


def key_sig(key):
    """Key trong JSON có thể kèm access flag: 'private foo(I)V' -> 'foo(I)V'."""
    parts = key.split()
    return parts[-1] if parts else key


def apply_subs(lines, subs):
    """Thay dòng lệnh trong phạm vi một method. Trả (số lần thay, [lỗi]).

    Sửa TRỰC TIẾP trên `lines` (list dòng) để caller ghi ra file.
    """
    total = 0
    errors = []
    for sub in subs:
        sig = key_sig(sub.get('method', ''))
        frm = (sub.get('from') or '').strip()
        to = sub.get('to')
        want = int(sub.get('count', 1))
        if isinstance(to, str):
            to = to.strip()
        if not sig or not frm or not to:
            errors.append('subs thiếu method/from/to')
            continue

        # "to" là 1 chuỗi (thay 1 dòng) hoặc list (thay 1 dòng bằng N dòng, dùng
        # để CHÈN lệnh mà không phải chép lại cả thân hàm vào bảng patch).
        new_lines = to if isinstance(to, list) else [to]

        # Gom hết vị trí khớp TRƯỚC khi sửa: chèn nhiều dòng làm lệch index.
        cur = None
        idxs = []
        for i, ln in enumerate(lines):
            s = sig_of(ln)
            if s is not None:
                cur = s
                continue
            if ln.strip() == '.end method':
                cur = None
                continue
            if cur == sig and ln.strip() == frm:
                idxs.append(i)

        if len(idxs) != want:
            errors.append('{}: "{}" khớp {} lần, cần {}'.format(
                sig, frm, len(idxs), want))
            continue

        # Sửa từ cuối lên để index phía trước không đổi.
        for i in reversed(idxs):
            indent = lines[i][:len(lines[i]) - len(lines[i].lstrip())]
            lines[i:i + 1] = [indent + x.strip() for x in new_lines]
        total += len(idxs)
    return total, errors


def apply_file(path, entry):
    """Trả về (áp được, thiếu)."""
    if entry.get('_newfile'):
        os.makedirs(os.path.dirname(path) or '.', exist_ok=True)
        with open(path, 'w', encoding='utf-8', newline='\n') as f:
            f.write(entry['_body'])
        return 1, []

    if not os.path.exists(path):
        return 0, [key_sig(k) for k in entry.get('methods', {})]

    lines = open(path, encoding='utf-8', errors='ignore').read().splitlines()
    want = {key_sig(k): v for k, v in entry.get('methods', {}).items()}
    add = {key_sig(k): v for k, v in entry.get('added', {}).items()}
    out = []
    i = 0
    done = 0
    n = len(lines)
    while i < n:
        ln = lines[i]
        s = sig_of(ln)
        if s is not None and s in want:
            # thay nguyên method: bỏ .method..end method cũ, ghi thân mới
            out.extend(want.pop(s))
            done += 1
            # bỏ tới .end method
            while i < n and lines[i].strip() != '.end method':
                i += 1
            i += 1  # bỏ chính dòng .end method
            continue
        if s is not None and s in add:
            # method này đã có sẵn trong file -> không thêm trùng, chỉ tính là khớp
            add.pop(s)
            done += 1
        out.append(ln)
        i += 1

    # method mới: nối vào cuối file (smali không bắt buộc thứ tự method)
    appended = 0
    if add:
        if out and out[-1].strip():
            out.append('')
        for body in add.values():
            out.extend(body)
            out.append('')
            appended += 1

    # subs chạy SAU khi đã ghép method, để "from" có thể nhắm vào thân hàm vừa
    # thay. Lỗi ở đây = không khớp đúng số lần -> bỏ toàn bộ, không ghi file.
    sub_ok, sub_err = apply_subs(out, entry.get('subs') or [])
    done += sub_ok
    miss = list(want.keys()) + sub_err

    if sub_err:
        return done, miss

    if done or appended:
        with open(path, 'w', encoding='utf-8', newline='\n') as f:
            f.write('\n'.join(out).rstrip('\n') + '\n')
    return done + appended, miss


def main():
    if len(sys.argv) < 3:
        sys.stderr.write('dùng: apply_patches.py <smali_tree> <patch.json> [-v]\n')
        return 1
    tree, json_path = sys.argv[1], sys.argv[2]
    # --verbose (hoặc DEBUG=1) mới in dòng tổng kết từng file. Xem ghi chú ở cuối.
    verbose = ('-v' in sys.argv[3:] or '--verbose' in sys.argv[3:]
               or os.environ.get('DEBUG') == '1')
    with open(json_path, encoding='utf-8') as f:
        patch = json.load(f)

    total_ok = 0
    total_new = 0
    missing = []

    # quét 1 lần: map "phần đuôi đường dẫn" -> đường dẫn thật, tránh listdir lặp
    index = {}
    for dirpath, _, files in os.walk(tree):
        for fn in files:
            if not fn.endswith('.smali'):
                continue
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, tree).replace(os.sep, '/')
            index[rel] = full
            # bản không có tiền tố thư mục con (classes_out/...)
            parts = rel.split('/')
            if len(parts) > 1:
                index.setdefault('/'.join(parts[1:]), full)
    # File mới ghi thẳng vào GỐC cây smali.
    #
    # Trước đây lấy thư mục con đầu tiên (subs[0]) làm gốc, nên entry "_newfile"
    # có rel "com/android/.../Foo.smali" rơi vào "android/com/android/.../Foo.smali".
    # Vẫn chạy được - smali biên dịch theo dòng .class chứ không theo đường dẫn -
    # nhưng sai chỗ và rất dễ đọc nhầm khi soi lại cây sau khi vá.
    base_for_new = tree

    for rel, entry in patch.items():
        target = index.get(rel)
        if target is None:
            target = os.path.join(base_for_new, rel.replace('/', os.sep))

        ok, miss = apply_file(target, entry)
        if entry.get('_newfile'):
            total_new += 1
        else:
            total_ok += ok
            if miss:
                missing.append((rel, miss))

    # Dòng tổng kết chỉ in khi cần: script này được gọi 1 lần cho MỖI file trong
    # mỗi APK (PRECHINAFIX 69 file + FEATURE_UNLOCK 22 file), nên log build thật
    # có ~20 dòng "[apply_patches] method áp được: N" xen giữa log có tiền tố.
    # Caller đã in "MiuiSystemUI.apk: vá 2 dex" - đủ thông tin ở mức bình thường.
    if verbose:
        print('[apply_patches] method áp được: {} | file mới: {}'.format(total_ok, total_new))
    if missing:
        # THIẾU thì luôn phải thấy: đó là patch không áp được, không phải chi tiết.
        print('[apply_patches] THIẾU {} file:'.format(len(missing)), file=sys.stderr)
        for rel, ms in missing:
            print('  {} ({} method)'.format(rel, len(ms)), file=sys.stderr)
            for m in ms[:3]:
                print('      - ' + m[:90], file=sys.stderr)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main())
