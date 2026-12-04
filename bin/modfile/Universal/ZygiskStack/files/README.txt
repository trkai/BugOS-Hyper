BugOS - Zygisk stack (NeoZygisk + Vector + HyperIsland)
======================================================

ROM nay da tich hop san, KHONG phai cai gi sau khi flash:

  /system/etc/bugos/modules/NeoZygisk-v2.4-289-release.zip
  /system/etc/bugos/modules/Vector-v2.2-3080-Release.zip
  /system/etc/bugos/modules/modules_config.db    config Vector dung san
  /system/etc/bugos/modules/install.sh           duong cai tay (du phong)
  /product/app/HyperIsland/HyperIsland.apk       app, cai san

CHUYEN GI XAY RA SAU KHI FLASH:

  Lan boot dau, mot init service (bugos-zygisk) tu:
    1. cho may boot xong
    2. cai NeoZygisk roi Vector qua ksud (di qua su)
    3. chep config Vector -> HyperIsland da BAT + dung scope
    4. reboot MOT lan (co co chan, khong bao gio lap)
  Lan boot thu hai: Zygisk nap Vector, HyperIsland hoat dong.

  Tat tu reboot: config.env -> zygisk_auto_reboot=false, build lai.

VI SAO PHAI REBOOT MOT LAN:

  KernelSU nap module o post-fs-data, TRUOC khi zygote chay. Module cai luc
  may da boot xong thi chi co hieu luc tu lan boot sau. Khong co cach nao
  tranh duoc, tru khi nhung han loader vao zygote (phai sua ramdisk +
  sepolicy, rui ro bootloop rat cao).

NEU KHONG CHAY DUOC:

  Xem log:
    adb shell cat /data/local/tmp/bugos-zygisk.log

  Cai tay (neu log bao loi):
    su -c sh /system/etc/bugos/modules/install.sh
    roi khoi dong lai may.

  Kiem tra da cai:
    su -c ls /data/adb/modules        -> phai co zygisksu va zygisk_vector

LUU Y:

  - Vector hook vao SystemUI. ROM nay da sua SystemUI (PRECHINAFIX + overlay
    da ngon ngu), nen neu SystemUI crash lien tuc thi tat HyperIsland trong
    Vector roi reboot.
  - Co framework hook thi mot so app ngan hang / Play Integrity se bao
    "thiet bi khong dat". Danh doi co huu, khong phai loi ROM.
  - Go hoan toan: xoa /data/adb/modules/zygisksu va /data/adb/modules/zygisk_vector,
    xoa /data/adb/lspd, roi reboot.
  - Config Vector la dinh dang noi bo cua no. Neu Vector cap nhat doi schema,
    no se tu tao DB moi va HyperIsland tro ve trang thai chua bat - khi do
    bat tay trong app Vector.

NGUON (GPL-3.0):
  https://github.com/JingMatrix/NeoZygisk
  https://github.com/JingMatrix/Vector
