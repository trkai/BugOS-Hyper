BugOS - Zygisk stack (Vector + NeoZygisk)
========================================

ROM này có sẵn 2 module root trong /system/etc/bugos/modules/:

  NeoZygisk-v2.4-289-release.zip   cung cấp Zygisk cho KernelSU/SukiSU
  Vector-v2.2-3080-Release.zip     framework hook tuong thich Xposed/LSPosed

Vi sao can ca hai: KernelSU (va SukiSU) KHONG co Zygisk. Vector la module
Zygisk, khong co loader thi no khong chay. Thu tu bat buoc la NeoZygisk
truoc, Vector sau.

CACH CAI (1 lan, can root):

  su -c sh /system/etc/bugos/modules/install.sh

Roi KHOI DONG LAI may. Sau khi reboot, mo app Vector (neu chua co thi cai
manager.apk trong module) de bat cac module Xposed.

SU DUNG VOI HYPERISLAND:
  HyperIsland da duoc cai san trong ROM (product/app/HyperIsland), khong
  phai cai them APK.

  1. Chay install.sh o tren, roi KHOI DONG LAI may.
  2. Mo app Vector (manager.apk trong module) -> Modules.
  3. Bat HyperIsland trong danh sach.
  4. Chon pham vi (scope): com.android.systemui, com.android.settings.
  5. Khoi dong lai lan nua.

  Neu Vector khong liet ke HyperIsland: do la app he thong. Thu xoa ban
  cai san va cai lai bang APK thuong (trong /system/etc/bugos/modules
  khong con APK, tai lai tu nguon phat hanh cua app).

LUU Y:
  - Vector hook vao SystemUI. ROM nay da sua SystemUI (PRECHINAFIX +
    overlay da ngon ngu), nen neu SystemUI crash lien tuc sau khi bat
    HyperIsland thi tat module trong Vector roi reboot.
  - Co framework hook thi mot so app ngan hang / Play Integrity se bao
    "thiet bi khong dat". Do la danh doi co huu, khong phai loi ROM.
  - Go hoan toan: xoa 2 thu muc /data/adb/modules/zygisk_vector va
    /data/adb/modules/zygisk_zygisknext (hoac neozygisk), roi reboot.

NGUON (GPL-3.0):
  https://github.com/JingMatrix/NeoZygisk
  https://github.com/JingMatrix/Vector
