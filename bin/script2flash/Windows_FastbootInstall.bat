@echo off
chcp 65001 >nul 2>&1
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0"

rem ---------------------------------------------------------------------------
rem Nhanh "don dep ngam" DU PHONG: chi dung khi may khong co Windows PowerShell
rem (xem :CLEANUP_IMAGES). Binh thuong viec don chay bang powershell voi
rem -WindowStyle Hidden, khong hien cua so nao.
rem Phai dat TRUOC mode/color/title va truoc moi buoc kiem tra moi truong, neu
rem khong cua so con se nhay va chay lai ca installer.
rem ---------------------------------------------------------------------------
if /I "%~1"=="__BG_CLEAN__" (
    del /q "images\*.img" >nul 2>&1
    del /q "super.img" >nul 2>&1
    del /q "*.img.zst" >nul 2>&1
    exit /b 0
)

mode con: cols=92 lines=34 >nul 2>&1
color 0B
title Classic ROM Installer

set "FASTBOOT=META-INF\fastboot.exe"
set "ZSTD=META-INF\zstd"
set "DEVICE_FILE=META-INF\Data\DeviceCode"
set "ACT_REQ=META-INF\Data\ActivationRequired"
set "ACT_URL_FILE=META-INF\Data\ActivationURL"
set "ACT_KEY_FILE=META-INF\Data\ActivationKey"
rem Windows dung PowerShell thay cho .exe: Smart App Control (WDAC) chan binary
rem Go chua ky ("blocked by your organization's Device Guard policy").
rem activation.ps1 chi dung Invoke-RestMethod + WinRT crypto (deu la code Microsoft).
set "ACT_PS=META-INF\bin\activation.ps1"
set "PSCMD=powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File"
set "ACT_TICKET=%TEMP%\bugos-flash.ticket"
set "ACT_IMG_KEY=%TEMP%\bugos-image.key"
set "ACT_STATUS=%TEMP%\bugos-act.status"
set "BAR==========================================================================================="

echo(!BAR!
echo   CLASSIC ROM INSTALLER
echo(!BAR!
echo.
echo   [i] Đọc kỹ trước khi flash  /  Read before flashing
echo.
echo    1. Cần bootloader ĐÃ MỞ KHÓA. Nếu chưa, đóng cửa sổ này ngay.
echo    2. Chọn sai sẽ MẤT TOÀN BỘ DỮ LIỆU. Hãy chắc chắn.
echo    3. ROM MIỄN PHÍ. Nếu thấy ai bán / thu tiền cài, liên hệ Admin.
echo    4. Không chịu trách nhiệm nếu máy brick hoặc mất dữ liệu.
echo    5. Kiểm tra kỹ bản ROM phải đúng model thiết bị.
echo.
echo   Đã đọc và đồng ý? Nhấn phím bất kỳ để tiếp tục.
echo   (Đóng cửa sổ nếu chưa sẵn sàng.)
pause >nul 2>&1

echo(!BAR!
echo   CHỌN CHẾ ĐỘ FLASH  /  FLASH MODE
echo.
echo    [Y] Xóa sạch dữ liệu  - Clean flash  (format userdata)
echo    [N] Giữ lại dữ liệu   - Dirty flash  (keep data)
echo(!BAR!
set "CHOICE="
set /p "CHOICE=   Nhập lựa chọn [Y/N]: "
if /I "!CHOICE!"=="y" (set "CHOICE=y") else (set "CHOICE=n")
echo    -^> Chế độ đã chọn: !CHOICE!

echo(!BAR!
echo   KIỂM TRA THIẾT BỊ  /  DEVICE CHECK
echo.
echo   Đưa thiết bị vào FASTBOOT MODE.
echo   Nếu không nhận, cài driver rồi chạy lại.
echo(!BAR!
title Classic ROM Installer - Device check

if not exist "%DEVICE_FILE%" (
    color 0E
    echo   [X] Thiếu file: %DEVICE_FILE%
    pause
    exit /b 1
)
if not exist "%FASTBOOT%" (
    color 0E
    echo   [X] Thiếu fastboot: %FASTBOOT%
    pause
    exit /b 1
)
if not exist "%ZSTD%" if not exist "%ZSTD%.exe" (
    color 0E
    echo   [X] Thiếu zstd: %ZSTD%
    pause
    exit /b 1
)

set "DEVICE_ROM="
set /p "DEVICE_ROM=" <"%DEVICE_FILE%"

set "DEVICE_REAL="
set "SLOTS="
for /f "tokens=2" %%a in ('!FASTBOOT! getvar product 2^>^&1 ^| findstr /l /b /c:"product:"') do set "DEVICE_REAL=%%a"
for /f "tokens=2" %%a in ('!FASTBOOT! getvar slot-count 2^>^&1 ^| findstr /l /b /c:"slot-count:"') do set "SLOTS=%%a"

if "!SLOTS!"=="2" (set "FLASH_MODE=AB") else (set "FLASH_MODE=A")
if "!DEVICE_REAL!"=="mars" set "DEVICE_REAL=star"

echo(!DEVICE_REAL! | findstr /b /c:"!DEVICE_ROM!" >nul 2>&1
if errorlevel 1 (
    color 0E
    echo   [X] SAI MÃ THIẾT BỊ  /  DEVICE CODE MISMATCH
    echo       Thiết bị: !DEVICE_REAL!   ^|   ROM này: !DEVICE_ROM!
    pause
    exit /b 1
)

echo   [OK] Thiết bị : !DEVICE_REAL!
echo   [OK] ROM      : !DEVICE_ROM!
echo   [OK] Slot     : !FLASH_MODE!
echo   [OK] Chế độ   : !CHOICE!

set "ACT_ON=0"
if exist "%ACT_REQ%" for /f "usebackq delims=" %%a in ("%ACT_REQ%") do set "ACT_ON=%%a"
if "!ACT_ON!"=="1" (
    if not exist "%ACT_PS%" (
        color 0E
        echo   [X] Thiếu activation.ps1 trong package.
        pause
        exit /b 1
    )
    set "ACT_URL="
    set "ACT_KEY="
    if exist "%ACT_URL_FILE%" for /f "usebackq delims=" %%a in ("%ACT_URL_FILE%") do set "ACT_URL=%%a"
    if exist "%ACT_KEY_FILE%" for /f "usebackq delims=" %%a in ("%ACT_KEY_FILE%") do set "ACT_KEY=%%a"
    if "!ACT_URL!"=="" (
        color 0E
        echo   [X] Thiếu ActivationURL trong package.
        pause
        exit /b 1
    )
    if "!ACT_KEY!"=="" (
        color 0E
        echo   [X] Thiếu ActivationKey trong package.
        pause
        exit /b 1
    )
    set "SERIAL="
    for /f "tokens=2" %%a in ('!FASTBOOT! getvar serialno 2^>^&1 ^| findstr /l /b /c:"serialno:"') do set "SERIAL=%%a"
    if "!SERIAL!"=="" (
        color 0E
        echo   [X] Không đọc được serial thiết bị.
        pause
        exit /b 1
    )
    set "BUILD_ID="
    if exist "META-INF\Data\BuildID" for /f "usebackq delims=" %%a in ("META-INF\Data\BuildID") do set "BUILD_ID=%%a"
    if "!BUILD_ID!"=="" (
        color 0E
        echo   [X] Thiếu BuildID trong package.
        pause
        exit /b 1
    )
    echo(!BAR!
    echo   KÍCH HOẠT SERIAL  /  SERIAL ACTIVATION
    echo(!BAR!
    echo   Serial: !SERIAL!
    echo   Đang xin lượt flash từ server...
    if exist "!ACT_STATUS!" del /q "!ACT_STATUS!" >nul 2>&1
    !PSCMD! "!ACT_PS!" flash-authorize -Api "!ACT_URL!" -Serial "!SERIAL!" -BuildId "!BUILD_ID!" -Installer windows -Ticket "!ACT_TICKET!" -Pubkey "!ACT_KEY!" -StatusFile "!ACT_STATUS!" >nul
    if errorlevel 1 (
        color 0E
        echo       Cần cấp thêm lượt trong app admin, hoặc kiểm tra kết nối mạng.
        pause
        exit /b 1
    )
    rem Khong in so luot o day: luot duoc tru ngay sau buoc giai ma image, nen
    rem con so tu flash-authorize la so TRUOC khi tru - in ra se gay hieu nham.
    echo   [OK] Đã cấp lượt flash.
)

set "IMG_ENC=0"
if exist "META-INF\Data\ImageEncrypted" for /f "usebackq delims=" %%a in ("META-INF\Data\ImageEncrypted") do set "IMG_ENC=%%a"
if "!IMG_ENC!"=="1" (
    if not "!ACT_ON!"=="1" (
        color 0E
        echo   [X] Bản ROM mã hóa image nhưng chưa bật activation.
        pause
        exit /b 1
    )
    set "BUILD_ID="
    if exist "META-INF\Data\BuildID" for /f "usebackq delims=" %%a in ("META-INF\Data\BuildID") do set "BUILD_ID=%%a"
    if "!BUILD_ID!"=="" (
        color 0E
        echo   [X] Thiếu BuildID trong package.
        pause
        exit /b 1
    )
    echo   Đang lấy khóa giải mã image...
    !PSCMD! "!ACT_PS!" image-key -Api "!ACT_URL!" -Serial "!SERIAL!" -BuildId "!BUILD_ID!" -Ticket "!ACT_TICKET!" -Pubkey "!ACT_KEY!" -Out "!ACT_IMG_KEY!" >nul
    if errorlevel 1 (
        color 0E
        echo   [X] Không lấy được image key.
        pause
        exit /b 1
    )
    echo   [OK] Đã lấy khóa giải mã.
    !PSCMD! "!ACT_PS!" decrypt-tree -Root . -KeyFile "!ACT_IMG_KEY!" -BuildId "!BUILD_ID!" -KeepEncrypted
    if errorlevel 1 (
        call :CLEANUP_IMAGES now
        color 0E
        echo   [X] Giải mã image thất bại.
        pause
        exit /b 1
    )
    echo   [OK] Đã giải mã xong.
)

rem Tru luot NGAY sau khi cap luot + lay khoa giai ma, khong doi den cuoi.
rem Nho vay so luot tren server dung ngay lap tuc, va cuoi buoc flash khong
rem con phai cho goi mang nao nua truoc khi reboot.
if "!ACT_ON!"=="1" (
    echo   Đang trừ lượt flash...
    if exist "!ACT_STATUS!" del /q "!ACT_STATUS!" >nul 2>&1
    !PSCMD! "!ACT_PS!" flash-consume -Api "!ACT_URL!" -Serial "!SERIAL!" -Ticket "!ACT_TICKET!" -StatusFile "!ACT_STATUS!" >nul
    set "ACT_RC=!errorlevel!"
    set "REM_AFTER="
    if exist "!ACT_STATUS!" for /f "usebackq tokens=1,2 delims==" %%a in ("!ACT_STATUS!") do set "REM_AFTER=%%b"
    if not "!ACT_RC!"=="0" (
        echo   [!] Đã cấp lượt nhưng chưa trừ được. Báo admin serial !SERIAL!.
    ) else (
        if defined REM_AFTER (
            echo   [OK] Đã trừ lượt flash. Còn !REM_AFTER! lượt.
        ) else (
            echo   [OK] Đã trừ lượt flash.
        )
    )
)

echo(!BAR!
echo   GIẢI NÉN IMAGE  /  EXTRACTING
for %%F in (*.img.zst) do (
    set "NAME=%%~nF"
    set "NAME=!NAME:.img=!"
    del /q "!NAME!.img" >nul 2>&1
    echo    - !NAME!
    !ZSTD! -d "%%F" -o "!NAME!.img"
)

echo(!BAR!
echo   FLASH ROM
title Classic ROM Installer - Flashing
rem Dem so phan vung flash that bai. Khong kiem tra tung lenh la lo hong that:
rem mot phan vung loi van di tiep den "erase userdata" -> mat du lieu nguoi dung
rem ma khong co ROM bu.
set "FLASH_FAIL=0"
set "FAIL_LIST="

rem Danh sach phan vung CO THAT tren may, lay MOT lan truoc khi flash.
rem
rem Vi sao can: khong phai image nao trong ROM cung co phan vung tuong ung.
rem annibale khong co "cust" (Xiaomi bo tu dong may moi) va khong co
rem "mi_product_a/b" (chi co tren may dung mi_product). Truoc day fastboot
rem tra loi "partition not found", installer dem do la flash that bai roi
rem dung lai truoc khi xoa du lieu - du moi phan vung khac da flash xong.
rem
rem Khong doc duoc danh sach (fastbootd, may la) thi PARTS_OK=0 va installer
rem giu hanh vi cu: coi moi loi la loi that, khong am tham bo qua.
if not defined TEMP set "TEMP=%~dp0"
set "PARTS_FILE=%TEMP%\bugos_parts.txt"
set "PARTS_OK=0"
!FASTBOOT! getvar all 2>&1 | findstr /C:"partition-size:" > "!PARTS_FILE!" 2>nul
if exist "!PARTS_FILE!" for %%A in ("!PARTS_FILE!") do if not "%%~zA"=="0" set "PARTS_OK=1"

for %%F in ("images\*") do if /I not "%%~xF"==".enc" (
    set "PART=%%~nF"
    set "URL=%%F"
    if /I "!PART!"=="preloader_raw" (
        call :FLASH_ONE preloader_a "!URL!" 1
        call :FLASH_ONE preloader_b "!URL!" 1
        call :FLASH_ONE preloader1 "!URL!" 1
        call :FLASH_ONE preloader2 "!URL!" 1
    ) else if "!FLASH_MODE!"=="AB" (
        call :FLASH_ONE !PART!_a "!URL!" 0
        call :FLASH_ONE !PART!_b "!URL!" 0
    ) else (
        call :FLASH_ONE !PART! "!URL!" 0
    )
)

if exist "super.img" (
    echo    - super
    !FASTBOOT! flash super super.img
    if errorlevel 1 (
        rem Giu lai super.img de flash lai, khong xoa khi that bai.
        call :FLASH_BAD super
    ) else (
        del /q "super.img" >nul 2>&1
    )
)

rem Cong chan: co phan vung loi thi DUNG TRUOC khi xoa du lieu va reboot.
if not "!FLASH_FAIL!"=="0" (
    echo(!BAR!
    color 0E
    echo   [X] FLASH THAT BAI: !FLASH_FAIL! phan vung loi -!FAIL_LIST!
    echo       KHONG xoa du lieu nguoi dung, KHONG reboot.
    echo       Kiem tra cap USB va dung luong may roi chay lai installer.
    echo       File image van con trong thu muc nay de flash lai.
    del /q "!PARTS_FILE!" >nul 2>&1
    pause
    exit /b 1
)

if /I "!CHOICE!"=="y" (
    echo(!BAR!
    echo   FORMAT DATA
    !FASTBOOT! erase frp >nul 2>&1
    !FASTBOOT! erase userdata >nul 2>&1
    !FASTBOOT! erase metadata >nul 2>&1
    echo    - frp / userdata / metadata  [ok]
)

echo(!BAR!
echo   HOÀN TẤT  /  ALL DONE
echo   Thiết bị sẽ tự khởi động lại. Vui lòng đợi 10-15 phút.
if "!FLASH_MODE!"=="AB" (
    !FASTBOOT! set_active a >nul 2>&1
)

rem Luot da duoc tru tu truoc khi flash (xem khoi sau buoc giai ma image),
rem nen o day chi con reboot.
!FASTBOOT! reboot
echo(!BAR!
title Classic ROM Installer - Done
del /q "!PARTS_FILE!" >nul 2>&1
call :CLEANUP_IMAGES
pause
endlocal
exit /b 0

rem ---------------------------------------------------------------------------
rem Kiem tra phan vung co ton tai tren may. %1 = ten phan vung.
rem ---------------------------------------------------------------------------
:PART_EXISTS
rem %1 = ten phan vung. errorlevel 0 = CO (hoac khong kiem tra duoc).
rem Khong kiem tra duoc thi tra ve 0 de giu hanh vi cu: loi that van bao loi.
if "!PARTS_OK!"=="0" exit /b 0
findstr /I /C:"partition-size:%~1:" "!PARTS_FILE!" >nul 2>&1
if errorlevel 1 exit /b 1
exit /b 0

:FLASH_ONE
rem %1 = ten phan vung, %2 = file image, %3 = 1 neu an output
call :PART_EXISTS %1
if errorlevel 1 (
    echo    - %1  [may khong co - bo qua]
    exit /b 0
)
if "%~3"=="1" (
    !FASTBOOT! flash %1 %2 >nul 2>&1
    set "RC=!ERRORLEVEL!"
) else (
    !FASTBOOT! flash %1 %2
    set "RC=!ERRORLEVEL!"
)
if not "!RC!"=="0" (call :FLASH_BAD %1) else (echo    - %1  [ok])
exit /b 0

:FLASH_BAD
set /a FLASH_FAIL+=1
set "FAIL_LIST=!FAIL_LIST! %~1"
echo    - %~1  [LOI]
exit /b 0

rem ---------------------------------------------------------------------------
rem Don image o TIEN TRINH NEN: khoi tao lai chinh file nay voi co __BG_CLEAN__,
rem cua so thu nho, roi tra quyen dieu khien ngay.
rem
rem Vi sao khong xoa truc tiep o day: ban cu xoa DONG BO nen phai ngoi doi vai
rem phut SAU khi may da reboot - trong khi may con dang boot 10-15 phut. Tach
rem tien trinh thi may boot va PC don chay song song, nguoi dung bam phim thoat
rem duoc ngay.
rem ---------------------------------------------------------------------------
:CLEANUP_IMAGES
if not "!IMG_ENC!"=="1" exit /b 0
rem "now": nhanh LOI (giai ma that bai). Xoa DONG BO vi cua so sap dong - chay
rem nen thi tien trinh con bi giet giua luc xoa, de lai rac.
if /I "%~1"=="now" (
    del /q "images\*.img" >nul 2>&1
    del /q "super.img" >nul 2>&1
    del /q "*.img.zst" >nul 2>&1
    exit /b 0
)
echo   File ảnh tạm (vài GB) đang được dọn ở tiến trình nền.
rem An HOAN TOAN - khong con muc nao tren taskbar:
rem   start  -> cap cho tien trinh con mot console RIENG. Khong dung /b: /b dung
rem             chung console voi installer, ma installer dong cua so ngay sau
rem             "pause" -> tien trinh con bi giet giua luc xoa.
rem   -WindowStyle Hidden -> bao tien trinh con tu an cua so vua duoc cap.
rem Dung -Path chu KHONG phai -LiteralPath: LiteralPath khong mo rong "*".
where powershell.exe >nul 2>&1
if errorlevel 1 (
    rem Khong co Windows PowerShell: lui ve cua so thu nho, van chay duoc.
    start "" /min "%~f0" __BG_CLEAN__
) else (
    start "" /min powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -Command "Remove-Item -Path 'images\*.img','super.img','*.img.zst' -Force -ErrorAction SilentlyContinue"
)
exit /b 0
