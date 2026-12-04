# Changelog — BugOS-Hyper

Lịch sử **toàn bộ source build**, không chỉ bản gần nhất.

- Base: HyperOS 4 / Android 17 (Xiaomi China, `CNXM`)
- Thiết bị đã kiểm chứng: `annibale` (Redmi K90), base `OS4.0.7.0.XPKCNXM`
- 582 commit, 30/04/2026 → 05/12/2026
- Tag: `v1.1-20261203` (tag duy nhất)

> Chuỗi version trong ROM do `build.sh` in cứng ở 3 chỗ (`BugOS 1.1`), khớp với
> tag `v1.1-20261203`. Muốn lên 1.2 thì sửa 3 dòng đó rồi build lại — không có
> biến config nào điều khiển nó.

---

## 1. Bản 05/12/2026 (đang dùng)

### Vị trí

- **Hiện lại công tắc "Sử dụng GPS được hỗ trợ"** trong Cài đặt → Vị trí. Đây là
  công tắc gốc của Xiaomi (đọc/ghi `global assisted_gps_enabled`), trước đây bị
  ẩn hoàn toàn vì base ROM đặt `config_agps_enabled=false`. Chỉ sửa đúng 1 method
  của Settings (`AgpsPreferenceController.getAvailabilityStatus`), không đụng
  resource, không đụng GMS. Đã kiểm trên máy: dòng hiện ra, gạt qua lại ghi
  `1 → 0 → 1` vào `assisted_gps_enabled`, logcat `OsAgent: onChange called`.
- Bỏ mod ghi đè SUPL vào `gps.conf`: base ROM đã có sẵn
  `=MI GLP= set supl supl.google.com 7275`, ghi đè là thừa.

### Ổn định

- **Hết tự reboot.** Bảng patch sinh từ base 4.0.6.0 trỏ vào lớp ẩn danh đã bị
  trình biên dịch đánh số lại trên 4.0.7.0 → `NoSuchMethodError` trong
  system_server, máy reboot vài phút một lần. Nay có cổng chặn soát mọi tham
  chiếu trong thân hàm vá trước khi áp (`verify_patch_refs.py`).
- Cổng chặn đó **không còn báo sai**: nó nạp cả những member mà chính bảng patch
  sẽ thêm (`"added"`), nên một method do patch sinh ra không bị coi là thiếu.
  Tham chiếu tới method thật sự không tồn tại vẫn báo `THIEU` và chặn build.
- Vòng lặp smali: assemble lại đến khi ra được dex thay vì bỏ một class mỗi lần
  build, nâng giới hạn thử từ 12 lên 40, không còn nuốt lỗi smali.
- Build không còn "xanh giả": số file và số method vá được in đúng thực tế, bước
  vá lỗi thì build đỏ chứ không ra ROM.

### Cài đặt & giao diện

- Vá resource của Settings hoạt động lại trên base 4.0.7.0.
- "Thiết bị của tôi": ẩn/hiện thông số thiết bị không còn phụ thuộc số thanh ghi,
  tên máy hiển thị một dòng.
- Setup Wizard: hiện đủ 3 kiểu Gần đây (Dọc / Ngang / Xếp chồng).
- Bỏ vá `MIUIThemeManager` — method đích không còn trên 4.0.7.0 nên bản vá cũ
  không bao giờ áp được, chỉ sinh cảnh báo mỗi lần build.
- Hoạt ảnh khởi động BugOS v6.

### Trình cài đặt

- Dọn image ở tiến trình nền, không chặn người dùng; trên Windows ẩn hoàn toàn.
- Dừng trước khi xoá dữ liệu nếu có phân vùng flash lỗi — trước đây vẫn xoá.

### Đã bỏ so với bản 04/12

- Bỏ Zygisk stack (ZygiskNext + Vector + TrickyStore) khỏi ROM.
- Bỏ HyperIsland / Dynamic Island.

> Ai đang dùng module Xposed nhờ Zygisk của bản trước thì lưu ý: bản này không
> còn cài sẵn. Module đã cài trong `/data/adb/modules` vẫn còn nếu flash không
> xoá dữ liệu, nhưng ROM không còn bảo đảm phần chạy nền đó.

### Kỹ thuật (không ảnh hưởng người dùng)

- Loại cây `platform/test/` (8 file) khỏi ROM.
- `dispatch_mods` chỉ chạy `update.sh`, không chạy file dữ liệu.
- Chờ `boot_completed` tối đa 20 phút thay vì bỏ cuộc sớm.
- Sửa bước upload Google Drive (rclone ghi vào HOME của root nên bị từ chối).
- `config.env` gọn lại 37 → 33 biến: xoá 4 cờ chết (`location_accuracy_force`,
  `gps_supl_fix`, `gps_supl_host`, `gps_supl_port`), thay bằng khối trỏ tới
  `documentation/LOCATION.md`.
- Thêm `documentation/LOCATION.md` ghi lại toàn bộ số liệu đo về vị trí/GPS.

### Đã biết

- **Chấm xanh trong Google Maps** đôi lúc không hiện dù định vị vẫn chạy. Nguyên
  nhân nằm trong GMS (bộ lọc vị trí của Google), không phải ở ROM: nó nhận vị trí
  mạng đều đặn nhưng có lúc không phát ra. Cách chữa tạm: thoát Maps ra home rồi
  mở lại. Nếu vẫn không được thì tắt/bật lại "Cải thiện độ chính xác của vị trí"
  trong Cài đặt → Dịch vụ vị trí rồi mở lại Maps.
- Định vị trong nhà chủ yếu dựa vào vị trí mạng (trạm phát sóng / Wi-Fi), không
  phải GPS vệ tinh. Ra ngoài trời mới có fix vệ tinh thật.
- Nhánh Android 17 vẫn ở trạng thái `experimental` (`TARGET_STATUS` trong
  `bin/ddevice/targets/android17.env`): ROM A17 đổi cấu trúc framework thì build
  dừng với lỗi rõ ràng, không tạo ROM hỏng.

---

## 2. Build hiện tại làm gì — 11 bước

`build.sh` chạy tuần tự, dừng ngay khi một bước lỗi:

| # | Bước | Việc thật sự làm |
|---|------|------------------|
| 1 | Tải / nhận diện ROM | `aria2c` có timeout + resume, chặn treo vô hạn; đọc codename, market name, version |
| 2 | Bung partition | `payload-dumper` (Rust) → `imgextractor` → `lpunpack`; kiểm dung lượng ≥ 25 GB trước khi bắt đầu |
| 3 | Root sẵn (SukiSU) | `SukiSU Ultra 4.3.0-r1`, vá `boot.img` (hoặc `init_boot`), KMI suy ra theo máy, chèn `rc` vào `/system/etc/init` |
| 4 | Đọc thông tin thiết bị | `bin/ddevice/` — `devices_data.txt` (418 máy), `pad_data.txt` (32 máy tính bảng) |
| 5 | Kiểm tra target Android | `target_check.sh` đọc `targets/android17.env`: `TARGET_ANDROID=17`, `TARGET_SDK=37`, `TARGET_HYPEROS=OS4` |
| 6 | Debloat | Khớp theo **tên package**, không `rm -rf` mù; giữ launcher ROM |
| 7 | Mod theo máy | `bin/modfile/OS4/` + `Universal/` (BootAnimation, LunarisDolby, bàn phím, GMS services, packageinstaller, privapp whitelist) |
| 8 | Vá de-China (PRECHINAFIX) | Bảng patch method trên smali cho Settings / SystemUI / framework / miui-services |
| 9 | Mở khoá tính năng | Bỏ giới hạn chụp màn hình, FPS, cửa sổ nổi |
| 10 | Mod app (UpdateFile) | Thay APK hệ thống (Weather, Gallery, Launcher, ThemeManager) |
| 11 | COREPATCH + đóng gói | `jar_patcher_a17.sh` vá 4 jar (signature bypass), rồi `patchpackage.sh` |

Sau đó `packROM.sh` dựng `super.img` (`lpmake`, superSize nới nếu bảng quá nhỏ),
mã hoá image nếu bật, rồi `uploadROM.sh` đẩy lên Google Drive qua rclone và
fallback Gofile.

Điều khiển bằng `config.env` — 33 biến, nhóm theo tính năng (root, vùng, ngôn ngữ,
Settings, thông báo, hiệu năng, kích hoạt, mã hoá).

---

## 3. Lịch sử theo giai đoạn

### 04–06/2026 — Khởi tạo (86 commit)

Fork từ `tiencv2006/nothingsvn_xiaomi-toolbuild`, giữ nguyên bộ công cụ gốc
(`lpmake`, `magiskboot`, `apktool`, `imgextractor`, `fspatch.py`,
`contextpatch.py`, `strRep.py`) và dựng chuỗi build → đóng gói → upload → thông báo.

- `build.sh` / `packROM.sh` / `uploadROM.sh` / `setup.sh` / `notify.py` ra đời.
- `getSuperSize.sh` tính superSize theo dung lượng partition thật; `pad_data.txt`
  để `lpmake` vừa slot.
- Flash script cho Windows (`.bat`), Linux/macOS (`.sh`) và `script2flash`.
- Thay payload dumper Python bằng bản Rust (11/06) — nhanh hơn nhiều.
- Upload đi SourceForge → Google Drive qua rclone.
- v1.1 đầu tiên: UpdateFile, contextual search / live translate, sửa thông báo,
  `1hz.sh` (thêm 120Hz / 90Hz / 1Hz + SmartFPS vào `device_features`).
- 16/06: đổi tên hàng loạt modfile `Nothings` → `PenguinOS`.

### 07–08/2026 — Vá lỗi upload (11 commit)

Giai đoạn yên ắng, gần như chỉ sửa đường ống: `fix upload error`, Google Drive,
environment, `functions.sh`, `notify.py`. Không có thay đổi nào chạm vào ROM.

### 09/2026 — Bỏ OS1–OS3, đổi tên thành BugOS (116 commit)

- Xoá `bin/modfile/OS1`, `OS2`, `OS3` cùng ThemeManager / Joyose / Launcher của
  từng bản → chỉ còn `OS4` + `Universal`. Đây là lúc dự án tự giới hạn vào một
  base duy nhất.
- Bỏ mod `packageinstaller` (2 APK) và `UpdateFile/FixTheme`.
- 12/09: thêm product overlay — lớp overlay đầu tiên, sau này thành hệ multilang.
- 25/09: đổi brand `GoodBoii` / `PenguinOS` → **BugOS**; prop riêng
  `ro.bugos.simposcode`, `ro.bugos.incremental`.
- Upload chuyển sang archive.org rồi quay lại rclone + Gofile.
- CI: tăng swap, dọn dẹp workspace, sinh build ID, `update.sh` đa ngôn ngữ.

### 10/2026 — HyperOS 4 / Android 17 (59 commit)

Tháng nặng nhất về kiến trúc. 19/10 mở nhánh HyperOS 4: overlay tiếng Việt,
branding Settings, fix tên máy. 26/10 bỏ font MIUI, đổi overlay sang BugOS, lấy
version ROM thật. 27/10 là ngày hardening toàn chuỗi:

- `targets/android17.env` + `target_check.sh` — trước đây target chỉ khai báo mà
  không ai đọc, nên OS5/OS6 lọt qua.
- COREPATCH: **smali 2.5.2 cho A17** (3.0.5 là bản hỏng), thêm 2 target mà
  CorePatch có mà mình thiếu, tìm file bằng `grep -rl` thay `find -exec {}`,
  vá `MessageDigest.isEqual` theo thanh ghi thay vì so chuỗi cố định.
- `apk_dex_patch`: **kiểm tra alignment sau khi ghi** thay vì tin là đã đúng
  (STORED + 4 byte, 4096 cho `.so`) — điều kiện bắt buộc cho priv-app từ A11.
- PowerKeeper: thay dex thay vì rebuild APK.
- FCM: nhúng bản vá thông báo vào ROM thay vì bắt người dùng cài module.
- Debloat: giữ launcher của ROM.
- Settings: thay wordmark, ghi đè `ro.mi.os.version.incremental`, xử lý cả
  trường hợp header là `TextView` chứ không phải drawable.
- pack: chuẩn hoá codename, tự nâng superSize khi bảng partition quá nhỏ.
- CI: Gofile API mới, Google Drive trước + fallback Gofile, guard 25 GB, giải
  phóng đĩa sớm (xoá zip sau khi bung, bỏ cây partition sau khi pack).

31/10 chốt: multilang thôi giả làm global build, thay Weather / Gallery /
Launcher / ThemeManager bằng APK mod cho OS3+OS4, không tắt Memory Extension
nữa, và **dừng vá PowerKeeper trên A17** vì cả đường GMS đã vô hiệu.

### 11/2026 — De-China, FCM, Settings (226 commit)

Tháng nhiều commit nhất, chia làm ba mảng.

**Root.** `KernelSU Next 3.4.2` (LKM) → `SukiSU Ultra 4.3.0-r1` (05/11). Bỏ
Kaorios Toolbox khi ROM đã có root sẵn. Bài học đắt: file `rc` của SukiSU phải
nằm ở `/system/etc/init` — đặt sai chỗ thì root "thành công" mà app vẫn báo chưa
cài đặt.

**Thông báo.** 05/11 vá phẫu thuật `miui-services.jar` cho A17. 20/11 bỏ chặn
broadcast → hết trễ FCM; miễn trừ GMS + phá tường lửa PowerKeeper mỗi lần boot;
nhúng `FcmWakeFilter` vào `services.jar`. 21/11 chuyển sang whitelist theo từng
app, rồi tắt Greezer hoàn toàn — quyền thông báo là công tắc duy nhất, không
đánh đổi pin.

**Settings.** 20/11 dựng lại "Thiết bị của tôi" kiểu ColorOS (10 class + 5
method + 7 resource), có cờ riêng vì rebuild từng thất bại. 21/11 đổi hẳn sang
OxygenOS bằng bảng patch dex (13 class + 4 method) thay vì rebuild APK. 22/11
dọn layout: 2 card nằm ngang, thu gutter còn 20px, hết crash trang thông số.

Giữa tháng: 6 mod Kashi cho OS3/OS4, 3 mức hiệu năng chạy thật qua CLI
`/system/bin/bugos-perf`, `USE_WHITE_LISTS` của SystemUI phải vá qua dex
(APKEditor rebuild làm bootloop `annibale` A17), `gms_provider_authority_fix`
chống NPE `ProviderInfo.authority` lúc boot.

19/11 là mốc lớn: **PRECHINAFIX ra đời** — vá de-China bằng bảng patch method
trên smali thay vì rebuild APK, tách hạ tầng tải/bung ROM thành `bin/rom` + `lib`,
chỉ nhận ROM China (`CNXM`) qua 2 lớp kiểm, fake verified-boot chuyển từ
bootconfig sang property qua `ksud resetprop`.

### 12/2026 — Kích hoạt, mã hoá, installer, vị trí (84 commit)

- 03/12: **activation gate** (đăng ký serial thủ công + vé flash dùng một lần),
  **mã hoá image** (`IMAGE_MASTER_KEY` truyền qua `sudo` tường minh), recovery
  streaming, `LunarisDolby`. Tag `v1.1-20261203`.
- 03/12: bỏ hoàn toàn Fake Lock — không đáng để giả verified-boot ở tầng này.
- 04/12: Zygisk stack + HyperIsland được thêm rồi gỡ trong cùng một ngày. Vòng
  lặp smali được viết lại cho tử tế (assemble lại đến khi ra dex, cap 40 lần,
  strip debug info trước khi xoá class, không nuốt lỗi). `apply_patches.py` có
  thêm `subs` để thay/chèn dòng trong method. Bỏ patch `MIUIThemeManager`, bỏ
  cây `platform/test`. `fix(greeze)` — bảng patch trỏ lớp đã bị đánh số lại, gây
  reboot loop.
- 05/12: công tắc AGPS hiện lại, bỏ mod gpsfix, `verify_patch_refs` nạp member
  do patch thêm, dọn `config.env` 37 → 33 biến, thêm `documentation/LOCATION.md`.

---

## 4. Đã thử rồi bỏ

Ghi lại để không ai đi lại đường cũ:

| Thứ đã bỏ | Khi nào | Vì sao |
|-----------|---------|--------|
| KernelSU Next 3.4.2 | 05/11 | Thay bằng SukiSU Ultra 4.3.0-r1 |
| Kaorios Toolbox | 05/11 | ROM đã root sẵn, toolbox thừa |
| Toolbox nhúng trong Settings | 20/11 | Rebuild Settings quá giòn, tách ra rồi bỏ hẳn |
| Fake Lock (verified boot giả) | 03/12 | Không đáng, gây lệch fingerprint |
| Zygisk stack (ZygiskNext + Vector + TrickyStore) | 04/12 | Không cần cho tính năng nào còn lại |
| HyperIsland / Dynamic Island | 04/12 | Rò rỉ nội dung màn hình khoá |
| Thay GMS APEX | 05/12 | Không kiểm được chữ ký + version đủ chắc |
| Mod `gpsfix` (ghi đè SUPL) | 05/12 | Base ROM đã có sẵn cấu hình đúng |
| Patch `MIUIThemeManager` | 04/12 | Method đích không còn trên 4.0.7.0 |
| `NOTIFICATION_FIX` riêng | 19/11 | Gộp vào PRECHINAFIX |
| Giao diện console mới của installer | 05/12 | Bị revert, quay về bản gốc |
| `bin/modfile/OS1`, `OS2`, `OS3` | 09/2026 | Chỉ còn một base duy nhất |
| Font MIUI, mod GApps, mod ThemeManager | 10–11/2026 | Không còn tác dụng trên OS4 |

---

## 5. Thống kê

| Tháng | Commit | Nội dung chính |
|-------|--------|----------------|
| 04/2026 | 12 | Fork, dựng khung build + CI |
| 05/2026 | 26 | v1.1 đầu tiên, upload, flash script |
| 06/2026 | 48 | Payload dumper Rust, đổi tên PenguinOS |
| 07/2026 | 11 | Vá lỗi upload |
| 09/2026 | 116 | Bỏ OS1–OS3, đổi tên BugOS, overlay |
| 10/2026 | 59 | HyperOS 4 / Android 17, COREPATCH, `apk_dex_patch` |
| 11/2026 | 226 | De-China, FCM, Settings OxygenOS, SukiSU |
| 12/2026 | 84 | Kích hoạt, mã hoá, installer, vị trí |

Loại commit: `fix` 93 · `feat` 46 · `settings` 35 · `Update build.sh` 26 ·
`Update notify.py` 22 · `chore` 21 · `Update update.sh` 15 · `Update build.yml` 15.
