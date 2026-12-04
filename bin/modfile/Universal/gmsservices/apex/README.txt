THAY GMS APEX
=============

GMS core (Play Services) KHONG nam trong repo. Base ROM OS4 China da co san:

    product/apex/com.google.android.gmssystem.prodvic.apex     (~155 MB)

  name        : com.google.android.gmssystem
  versionCode : 2632320 (ban OS4.0.7.0.XPKCNXM)
  ky boi      : GOOGPLAY (khoa cua Google)

Muon dung bo GMS khac: tha file .apex vao THU MUC NAY. Mod gmsservices se
ghi de len file tuong ung trong base (tim theo ten goi trong apex_manifest.pb,
nen ten file khong can trung voi file cua base).

DIEU KIEN BAT BUOC - sai mot cai la build do ngay:

  1. La APEX that, co apex_manifest.pb.
  2. Ten goi phai la "com.google.android.gmssystem" (hoac mot goi da co trong
     product/apex cua base).
  3. Ky boi GOOGPLAY: phai co META-INF/GOOGPLAY.RSA.
  4. versionCode >= 2632320 (khong duoc thap hon base).

Vi sao phai kiem: APEX sai chu ky hoac version thap hon se bi he thong tu choi
luc mount. Khi do GMS bien mat khoi may - Play Store, Maps, Play Services deu
chet, va tren may da flash thi chi con cach flash lai ROM cu.

Kiem tra thu cong truoc khi build (tuy chon):

    python3 bin/modfile/Universal/gmsservices/apex_check.py \
        --candidate <file.apex> \
        --base-dir <duong dan build/baserom/images/product/apex>

Ma thoat: 0 hop le | 2 khong phai APEX | 3 base khong co goi tuong ung
           4 version thap hon | 5 thieu chu ky GOOGPLAY
