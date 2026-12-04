#!/usr/bin/env python3
# ---------------------------------------------------------------------------
# apex_check.py - kiem tra mot file APEX thay the truoc khi ghi de len base ROM.
#
# Vi sao can: APEX sai chua ky hoac version thap hon ban dang co se bi he thong
# tu choi luc mount. Khi do GMS bien mat khoi may: Play Store, Maps, Play
# Services deu chet, va tren may da flash thi chi con cach flash lai ROM cu.
# Build phai do ngay tren runner, khong phai de nguoi dung phat hien sau khi flash.
#
# Dung:
#   apex_check.py --candidate <file.apex> --base-dir <thu muc product/apex cua base>
#
# Ma thoat:
#   0  hop le, in ra dong "OK|<target>|<name>|<cand_ver>|<base_ver>"
#   2  file khong phai APEX hop le (thieu apex_manifest.pb / khong doc duoc)
#   3  base khong co APEX cung ten goi -> khong biet ghi de vao dau
#   4  version thap hon base -> he thong se tu choi (downgrade)
#   5  khong thay chu ky GOOGPLAY -> gan nhu chac chan khong phai APEX cua Google
# ---------------------------------------------------------------------------
import argparse
import os
import sys
import zipfile

APEX_MANIFEST = "apex_manifest.pb"

# Google ky GMS APEX bang khoa "GOOGPLAY"; ten alias nam o ten file .RSA trong
# META-INF. Day chi la kiem tra ten file (khong phai xac thuc mat ma), nhung du
# de bat loi "tha nham APEX cua hang khac".
EXPECTED_KEY_ALIAS = "GOOGPLAY"


def read_manifest(apex_path):
    """Doc ten goi + versionCode tu apex_manifest.pb (protobuf toi gian).

    Tra ve (name, version) hoac (None, None) neu khong doc duoc.
    """
    try:
        with zipfile.ZipFile(apex_path) as z:
            data = z.read(APEX_MANIFEST)
    except (zipfile.BadZipFile, KeyError, OSError):
        return None, None

    name = None
    version = None
    i = 0
    n = len(data)
    while i < n:
        tag = data[i]
        i += 1
        field = tag >> 3
        wire = tag & 7
        if wire == 2:                      # length-delimited
            if i >= n:
                break
            ln = data[i]
            i += 1
            val = data[i:i + ln]
            i += ln
            if field == 1:
                try:
                    name = val.decode("utf-8")
                except UnicodeDecodeError:
                    return None, None
        elif wire == 0:                    # varint
            v = 0
            shift = 0
            while i < n:
                b = data[i]
                i += 1
                v |= (b & 0x7F) << shift
                shift += 7
                if not b & 0x80:
                    break
            if field == 2:
                version = v
        else:
            return None, None
    return name, version


def has_google_signature(apex_path):
    """True neu trong META-INF co <alias>.RSA voi alias la GOOGPLAY."""
    try:
        with zipfile.ZipFile(apex_path) as z:
            for entry in z.namelist():
                if entry.startswith("META-INF/") and entry.upper().endswith(".RSA"):
                    alias = os.path.basename(entry)[:-4]
                    if alias.upper() == EXPECTED_KEY_ALIAS:
                        return True
    except (zipfile.BadZipFile, OSError):
        return False
    return False


def find_base_apex(base_dir, name):
    """Tim file APEX trong base co cung ten goi. Tra ve duong dan hoac None."""
    if not os.path.isdir(base_dir):
        return None
    for fname in sorted(os.listdir(base_dir)):
        if not fname.endswith(".apex"):
            continue
        path = os.path.join(base_dir, fname)
        if not os.path.isfile(path):
            continue
        bname, _ = read_manifest(path)
        if bname == name:
            return path
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidate", required=True)
    ap.add_argument("--base-dir", required=True)
    args = ap.parse_args()

    cand_name, cand_ver = read_manifest(args.candidate)
    if not cand_name or cand_ver is None:
        print("khong doc duoc apex_manifest.pb (khong phai APEX hop le)")
        return 2

    if not has_google_signature(args.candidate):
        print("khong thay META-INF/%s.RSA (APEX khong phai do Google ky)" % EXPECTED_KEY_ALIAS)
        return 5

    target = find_base_apex(args.base_dir, cand_name)
    if not target:
        print("base khong co APEX ten '%s' trong %s" % (cand_name, args.base_dir))
        return 3

    base_name, base_ver = read_manifest(target)
    if base_ver is None:
        print("khong doc duoc version cua base: %s" % target)
        return 2

    if cand_ver < base_ver:
        print("version thap hon base (%d < %d) - he thong se tu choi" % (cand_ver, base_ver))
        return 4

    print("OK|%s|%s|%d|%d" % (target, cand_name, cand_ver, base_ver))
    return 0


if __name__ == "__main__":
    sys.exit(main())
