# Vị trí / GPS trên annibale (OS4.0.7.0.XPKCNXM)

Ghi lại những gì đã **đo trên máy thật**, tách khỏi những gì chỉ là suy đoán.
Mọi số liệu dưới đây lấy từ `dumpsys location`, `uiautomator dump`, `logcat` và
`dumpsys package` trên Redmi K90 chạy BugOS 1.1 / Android 17, ngày 2026-12-05.

---

## 1. Dòng "Sử dụng GPS được hỗ trợ" (AGPS) — ĐÃ VÁ

Đây là công tắc gốc của Xiaomi, và nó có sẵn trong ROM nhưng bị ẩn.

| Thành phần | Chi tiết |
|---|---|
| Preference | `location_settings.xml`: `CheckBoxPreference android:key="assisted_gps"`, `settings:controller="...AgpsPreferenceController"` |
| Controller | `LocationSettings` có đăng ký `AgpsPreferenceController` |
| Nguyên nhân ẩn | `getAvailabilityStatus()I` đọc `R$bool.config_agps_enabled`; giá trị này `false` trong base, **không có override ở bất kỳ `res/values*` nào** ⇒ trả `0x3` (UNSUPPORTED) |
| Khóa nó ghi | `Settings$Global assisted_gps_enabled` (`putInt`) |
| `support_agps` | `true` trên annibale ⇒ nhánh `handlePreferenceTreeClick` chạy bình thường |

**Bản vá** — `bin/package/PRECHINAFIX/patches/Settings-classes3.json`, thay toàn
bộ thân `getAvailabilityStatus()I`:

```smali
.method public getAvailabilityStatus()I
    .locals 1

    const/4 v0, 0x0

    return v0
.end method
```

Không sửa resource, không sửa XML, không đụng GMS. Áp bởi `apply.sh:553`
(`apply_dex_patch "$SETAPK" Settings classes2.dex classes3.dex classes4.dex`),
**không** nằm trong nhánh `settings_coloros`.

**Kiểm chứng**: trên máy, dòng hiện ra; gạt tắt/bật ghi đúng `0`/`1` vào
`global assisted_gps_enabled`; logcat có
`OsAgent: onChange called for: content://settings/global/assisted_gps_enabled`
⇒ có thành phần hệ thống thật sự theo dõi khóa này.

### Bẫy đã dính

Bản vá đầu tiên (`7dd2239`) nhắm vào nút gạt của **GMS** vì tưởng đó là của
Settings, và mô tả "Settings có bug nút gạt luôn vẽ TẮT" là **sai**. Thực tế nút
đó là `com.google.android.gms/.location.settings.LocationAccuracyNonwearableActivity`,
và dòng AGPS của Xiaomi bị ẩn hẳn chứ không phải vẽ sai. Đã revert (`1d97122`).

---

## 2. Nút "Độ chính xác của vị trí" của GMS

Trang "Dịch vụ vị trí" (`LocationServices`) là danh sách **do GMS bơm vào**:
`LocationServices.smali` chỉ đăng ký `LocationInjectedServicesPreferenceController`,
và chuỗi `LocationAccuracyPreferenceController` / `LocationAccuracyNonwearable`
**không tồn tại trong cả 12 dex của Settings**. Muốn đổi hành vi hàng này phải vá
GMS — mà GMS nằm trong APEX ký `GOOGPLAY`, repo không patch.

Những gì đo được (đính chính tài liệu cũ):

- Bấm nút thì switch **ở lại BẬT** (`uiautomator` đọc `checked="true"`).
- Nó ghi `Settings.**Secure** network_location_opt_in = 1`. Namespace là
  **secure**, không phải global — lần đo trước chỉ diff global/system nên thấy
  rỗng rồi kết luận sai "không ghi được key nào".
- `/data/user/0/com.google.android.gms/files/onboarding_consent_store.pb`
  **luôn** ghi `network_location_opt_in=false` sau mỗi lần GMS khởi động lại,
  kể cả khi secure=1. Xoá file thì GMS sinh lại y nguyên. **Đừng sửa file này.**
- Ba entry trong file: `network_location_opt_in=false`,
  `wifi_scan_always_enabled=true`, `ble_scan_always_enabled=false`.

Ghi chú đường dẫn: ghi vào `/data/data/com.google.android.gms/...` báo
`Read-only file system`; phải dùng `/data/user/0/com.google.android.gms/...`.

---

## 3. Chấm xanh trong Google Maps

**Chấm xanh = vị trí MẠNG, không phải fix vệ tinh.** Nguồn là network provider
của `com.xiaomi.metoknlp` (AMap), `hAcc=30.0`, cập nhật ~3 giây/lần. Maps vẽ
chấm qua GMS fused, không vẽ từ provider thô.

Chuỗi quan sát:

- GMS fused **nhận** vị trí mạng đều đặn
  (`passive provider delivered location[1] to 10325/com.google.android.gms[fused_location_provider]`,
  22 lần/phút) mà vẫn có lúc **không phát ra** vị trí nào.
- Khi hỏng: `fused provider: service=ProviderRequest[OFF], last location=null`.
- GNSS: `sv status messages: 33450` nhưng `sv used in fix: 0`, `CN0 reports: 0`
  sau gần 3 giờ uptime — đo trong nhà lúc 2 giờ sáng, nên **chưa kết luận được
  GPS có sống hay không**. Phải đo ngoài trời.

### Quy tắc chữa (đã kiểm, 2 mức)

| Mức | Thao tác | Khi nào dùng |
|---|---|---|
| 1 | Thoát Maps ra home (BACK) rồi mở lại | GMS đang giữ consent = true |
| 2 | `settings put secure network_location_opt_in 0` → đợi 3s → `1`, rồi mở lại Maps | GMS đang giữ cache = false |

Cần **cả hai yếu tố** ở mức 2: sự kiện đổi giá trị (để GMS nạp lại consent) **và**
một kết nối fused mới từ Maps. Đổi key mà không mở lại Maps thì không ăn; mở lại
Maps mà key không đổi thì cũng không ăn.

`force-stop` không cần thiết — BACK là đủ.

### Chưa biết

- Sau cold boot, GMS đọc `.pb` (=false) chứ không đọc secure key, nên máy mới
  flash nhiều khả năng mở Maps ra là xám. Nhưng đo 2 lần reboot cho 2 kết quả
  khác nhau ⇒ **là race, chưa đủ tin để đóng thành script boot**.
- Tắt/bật định vị (`cmd location set-location-enabled false` → `true`) **luôn**
  làm mất chấm (3/3 lần) — dùng để tái hiện lỗi khi cần test.

---

## 4. SUPL / gps.conf — không cần can thiệp

Base ROM **đã có** SUPL: `dumpsys location` in ra
`=MI GLP= set supl supl.google.com 7275`. Vì vậy mod `gpsfix` (ghi
`SUPL_HOST`/`SUPL_PORT` vào `vendor/etc/gps.conf`) là **dư thừa** và đã bị xoá.

Sai host cũng không làm GPS hỏng thêm: modem vẫn dùng vệ tinh thô như cũ.

---

## 5. Lệnh đo lại

```bash
# trạng thái provider
adb shell su -c "dumpsys location" | sed -n '/network provider:/,/gps provider:/p'

# đếm fix vệ tinh thật (phải khác 0 mới là GPS sống)
adb shell su -c "dumpsys location" | grep -E "sv used in fix|CN0 reports|location reports"

# khóa liên quan
adb shell settings get global assisted_gps_enabled
adb shell settings get secure network_location_opt_in
adb shell settings get secure location_mode

# đọc UI (đáng tin hơn ảnh chụp)
adb shell uiautomator dump /sdcard/ui.xml
adb shell cat /sdcard/ui.xml | tr '<' '\n' | grep -o 'text="[^"]\+"'
```

Trên Windows/MSYS phải `export MSYS_NO_PATHCONV=1` trước khi gọi `adb` với đường
dẫn thiết bị, nếu không `/sdcard/x.xml` bị đổi thành đường dẫn Windows.
