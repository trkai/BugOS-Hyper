BugOS - Zygisk stack (ZygiskNext + AlwaysStrong + Vector + HyperIsland)
======================================================================

ROM nay da tich hop san, KHONG phai cai gi sau khi flash:

  /system/etc/bugos/modules/ZygiskNext+AlwaysStrongInject.zip
        -> cai 2 module con:  zygisksu     (Zygisk Next 1.5.0)
                              tricky_store (AlwaysStrong Inject 1.0.5)
  /system/etc/bugos/modules/Vector-v2.2-3080-Release.zip
        -> zygisk_vector  (framework hook tuong thich Xposed/LSPosed)
  /system/etc/bugos/modules/modules_config.db    config Vector dung san
  /system/etc/bugos/modules/install.sh           duong cai tay (du phong)
  /product/app/HyperIsland/HyperIsland.apk       app, cai san

Vi sao dung BUNDLE chu khong dung 2 zip con roi:
  alwaysstrong.zip abort ngay dong 7 neu BOOTMODE != true, ma ksud khong
  export bien do. customize.sh cua bundle tu set BOOTMODE/KSU/ARCH/API roi
  moi goi customize.sh cua tung payload. Cai thang zip con se that bai.

Vi sao can 3 module:
  KernelSU (va SukiSU) KHONG co Zygisk.
    ZygiskNext  -> cung cap Zygisk (loader inject vao zygote)
    Vector      -> framework hook, chay TREN Zygisk
    AlwaysStrong-> Play Integrity (hardware attestation + fingerprint Pixel)
  Vector va AlwaysStrong doc lap nhau, nhung ca hai deu can ZygiskNext.

CHUYEN GI XAY RA SAU KHI FLASH:

  Lan boot dau, init service bugos-zygisk tu:
    1. cho may boot xong
    2. cai bundle ZygiskNext+AlwaysStrong, roi Vector (qua ksud, di qua su)
    3. chep config Vector -> HyperIsland da BAT + dung scope
    4. reboot MOT lan (co co chan, khong bao gio lap)
  Lan boot thu hai: Zygisk nap module, HyperIsland hoat dong.

  Tat tu reboot: config.env -> zygisk_auto_reboot=false, build lai.

VI SAO PHAI REBOOT MOT LAN:

  KernelSU nap module o post-fs-data, TRUOC khi zygote chay. Module cai luc
  may da boot xong thi chi co hieu luc tu lan boot sau.

NEU KHONG CHAY DUOC:

  Xem log:      adb shell cat /data/local/tmp/bugos-zygisk.log
  Cai tay:      su -c sh /system/etc/bugos/modules/install.sh   roi reboot
  Kiem tra:     su -c ls /data/adb/modules
                -> phai co zygisksu, tricky_store, zygisk_vector

LUU Y:

  - Vector hook vao SystemUI. ROM nay da sua SystemUI (PRECHINAFIX + overlay
    da ngon ngu), nen neu SystemUI crash lien tuc thi tat HyperIsland trong
    Vector roi reboot.
  - AlwaysStrong doi fingerprint/attestation de Play Integrity dat Strong.
    Doi lai: mot so app nhan dien thiet bi co the thay doi, va no phu thuoc
    keybox - keybox het han thi lai bao khong dat. Day la module cua ben thu
    ba, khong phai loi ROM.
  - Go hoan toan: xoa /data/adb/modules/{zygisksu,tricky_store,zygisk_vector}
    va /data/adb/lspd, roi reboot.
  - Config Vector la dinh dang noi bo cua no. Neu Vector doi schema, no se tu
    tao DB moi va HyperIsland tro ve trang thai chua bat - khi do bat tay
    trong app Vector.

NGUON (GPL-3.0):
  https://github.com/Dr-TSNG/ZygiskNext
  https://github.com/evoker0/AlwaysStrong
  https://github.com/JingMatrix/Vector
