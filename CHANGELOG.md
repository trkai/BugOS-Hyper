# Changelog — BugOS-Hyper

Toàn bộ mod và chỉnh sửa trên nền HyperOS 4 / Android 17 (Xiaomi China).
Base kiểm chứng: `annibale`, `OS4.0.7.0.XPKCNXM`.

---

## Root & hệ thống

- **SukiSU Ultra 4.3.0-r1** vá sẵn vào `boot.img` (hoặc `init_boot`), KMI suy theo
  máy, `rc` đặt ở `/system/etc/init`, manager cài vào `/data/app` lần boot đầu.
- **Bypass chữ ký APK** trong `framework.jar` + `services.jar`
  (`unsafeGetCertsWithoutVerification`, `checkCapability→1`, `verifyV1Signature`,
  `MessageDigest.isEqual`) → cài APK đã sửa mà không cần ký lại.
- Bỏ giới hạn **chụp màn hình**.
- **`gms_provider_authority_fix`** — chặn NPE `ProviderInfo.authority` lúc boot.
- Bỏ chặn broadcast của bản China → hết trễ thông báo.
- Chặn host tracking.

## Vá de-China (PRECHINAFIX)

Vá bằng bảng patch method trên smali, **không rebuild APK** — nên không đổi chữ
ký, không đổi resource id. Áp cho Settings, SystemUI, `framework.jar`,
`miui-services.jar`.

## Cài đặt

- Giao diện **OxygenOS** thay giao diện HyperOS (13 class + 4 method, patch dex).
- **"Thiết bị của tôi"** gọn lại: 2 card nằm ngang, gutter 20px, ẩn card thông số
  ở trang chính, tên máy một dòng.
- Logo **BugOS** thay chữ HyperOS, đổi màu theo sáng/tối, bỏ dòng build info.
- Dòng OS version hiện `BugOS 1.1 | OS4.0.7.0…`.
- Bootloader hiện **locked**.
- Hiện lại công tắc **"Sử dụng GPS được hỗ trợ"** (AGPS gốc Xiaomi).
- Setup Wizard: đủ **3 kiểu Gần đây** (Dọc / Ngang / Xếp chồng).

## Thông báo

- Nhúng **`FcmWakeFilter`** vào `services.jar`.
- **Miễn trừ GMS** khỏi PowerKeeper, phá tường lửa lại mỗi lần boot.
- Whitelist FCM **theo từng app**; tắt Greezer.
- SystemUI `USE_WHITE_LISTS` vá qua dex (APKEditor rebuild làm bootloop A17).
- Blur cho media island và media notification.

## Hiệu năng

- **`/system/bin/bugos-perf`** — 3 mức hiệu năng chạy thật bằng CLI.
- Bỏ giới hạn FPS của PowerKeeper, bỏ bit CPU tiết kiệm pin.
- `1hz.sh` thêm **120Hz / 90Hz / 1Hz + SmartFPS** vào `device_features`.
- Không tắt Memory Extension.

## Vị trí

- Công tắc AGPS hiện lại, ghi đúng `global assisted_gps_enabled`.
- Bỏ mod ghi đè SUPL — base ROM đã có `supl.google.com 7275`.

## App thay thế

- Weather, Gallery, Launcher (MiuiHome), ThemeManager, bàn phím, packageinstaller.
- **LunarisDolby** cho âm thanh.
- Hoạt ảnh khởi động **BugOS v6**.
- Debloat app China, **giữ launcher của ROM**.

## Kích hoạt & mã hoá

- **Activation gate** — đăng ký serial thủ công, vé flash dùng một lần.
- **Mã hoá image** (`IMAGE_MASTER_KEY`).
- Recovery streaming.
- Installer: dọn image ở nền, dừng trước khi xoá dữ liệu nếu có phân vùng lỗi.

## Đã bỏ khỏi ROM

- Zygisk stack (ZygiskNext + Vector + TrickyStore), HyperIsland / Dynamic Island.
- Fake Lock, thay GMS APEX, mod `gpsfix`, patch `MIUIThemeManager`.
- KernelSU Next, Kaorios Toolbox, Toolbox nhúng trong Settings.
- Font MIUI, mod GApps, mod ThemeManager.

## Đã biết

- Chấm xanh Maps đôi lúc không hiện dù định vị vẫn chạy — lỗi bộ lọc trong GMS,
  không phải ROM. Thoát Maps ra home rồi mở lại là được.
- Trong nhà định vị dựa vào trạm phát sóng / Wi-Fi, không phải GPS vệ tinh.
