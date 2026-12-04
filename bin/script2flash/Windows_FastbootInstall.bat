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
rem Do rong duong ke: phai bang dung cua so that. "mode con: cols=92" bi
rem Windows Terminal bo qua. Con doc [Console]::WindowWidth qua for /F thi co
rem luc KHONG tra ve gi (for /F nuot mat output) -> roi ve 88 va duong ke trong
rem nhu bi cat cut giua man hinh.
rem
rem Hai cach do, cach dau chinh xac hon:
rem   (1) PowerShell ghi so cot ra FILE roi doc lai. Ghi ra file la de tranh
rem       dung for /F bat truc tiep - chinh cho do da that bai.
rem   (2) "mode con": lenh noi truc cua cmd, khong phu thuoc PowerShell.
rem       Trong output cua no, gia tri thu 2 moi la "Columns"; thu 3 la
rem       "Keyboard rate" (31) nen KHONG duoc lay gia tri cuoi cung.
set /a BARLEN=0

set "WTMP=%TEMP%\bugos-console-w.txt"
del /q "%WTMP%" >nul 2>&1
powershell.exe -NoProfile -NonInteractive -Command "[Console]::WindowWidth|Out-File -Encoding ascii -LiteralPath '%WTMP%'" >nul 2>&1
if exist "%WTMP%" (
    set /a _n=0
    set /a _TAKE=1
    for /F "usebackq delims=" %%A in ("%WTMP%") do call :TAKEW %%A
)

if !BARLEN! LSS 20 (
    set /a _n=0
    set /a _TAKE=2
    for /F "tokens=2 delims=:" %%A in ('mode con') do call :TAKEW %%A
)

rem Khong do duoc thi dung 88. Cua so hep thi KEP XUONG, khong duoc nhay len
rem (se rong hon cua so va tu xuong dong).
if !BARLEN! LSS 20 set /a BARLEN=88
if !BARLEN! GTR 160 set /a BARLEN=160
rem Tru 3: 2 cot le trai + 1 cot du phong o cuoi, de khong bao gio cham cot
rem cuoi cung va bi tu xuong dong.
set /a BARLEN-=3
if !BARLEN! LSS 17 set /a BARLEN=17
set "RULE="
for /L %%i in (1,1,!BARLEN!) do set "RULE=!RULE!─"
if not defined RULE set "RULE=────────────────────────────────────────────────────────────────────────"
set "BAR=  !RULE!"

echo(!BAR!
echo   ▸ BugOS ROM Installer   ·  Windows
echo(!BAR!
echo.
echo   [i] Đọc kỹ trước khi flash  /  Read before flashing
echo.
echo   1. Cần bootloader ĐÃ MỞ KHÓA. Nếu chưa, đóng cửa sổ này ngay.
echo   2. Chọn sai sẽ MẤT TOÀN BỘ DỮ LIỆU. Hãy chắc chắn.
echo   3. ROM MIỄN PHÍ. Nếu thấy ai bán / thu tiền cài, liên hệ Admin.
echo   4. Không chịu trách nhiệm nếu máy brick hoặc mất dữ liệu.
echo   5. Kiểm tra kỹ bản ROM phải đúng model thiết bị.
echo.
echo   Đã đọc và đồng ý? Nhấn phím bất kỳ để tiếp tục.
echo   (Đóng cửa sổ nếu chưa sẵn sàng.)
pause >nul 2>&1

rem Xoa man hinh sau khi da doc canh bao: danh sach 5 dong khong con dung nua,
rem va buoc tiep theo bat dau tren man hinh sach.
cls

echo.
echo   ▸ CHỌN CHẾ ĐỘ FLASH  /  FLASH MODE
echo(!BAR!
echo.
echo   [Y] Xóa sạch dữ liệu  - Clean flash  (format userdata)
echo   [N] Giữ lại dữ liệu   - Dirty flash  (keep data)
echo.
set "CHOICE="
rem set /p AN mat dau cach trong prompt, nen dong nhac bi tho ra ben trai so
rem voi cac dong khac. In prompt bang "<nul set /p" de giu nguyen le trai.
<nul set /p "=  Nhập lựa chọn [Y/N]: "
set /p "CHOICE="
if /I "!CHOICE!"=="y" (set "CHOICE=y") else (set "CHOICE=n")
echo   -^> Chế độ đã chọn: !CHOICE!

echo.
echo   ▸ KIỂM TRA THIẾT BỊ  /  DEVICE CHECK
echo(!BAR!
echo.
echo   Đưa thiết bị vào FASTBOOT MODE.
echo   Nếu không nhận, cài driver rồi chạy lại.
echo.
title Classic ROM Installer - Device check

if not exist "%DEVICE_FILE%" (
    color 0E
    echo   ✗ Thiếu file: %DEVICE_FILE%
    pause
    exit /b 1
)
if not exist "%FASTBOOT%" (
    color 0E
    echo   ✗ Thiếu fastboot: %FASTBOOT%
    pause
    exit /b 1
)
if not exist "%ZSTD%" if not exist "%ZSTD%.exe" (
    color 0E
    echo   ✗ Thiếu zstd: %ZSTD%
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
    echo   ✗ SAI MÃ THIẾT BỊ  /  DEVICE CODE MISMATCH
    echo      Thiết bị: !DEVICE_REAL!   ^|   ROM này: !DEVICE_ROM!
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
        echo   ✗ Thiếu activation.ps1 trong package.
        pause
        exit /b 1
    )
    set "ACT_URL="
    set "ACT_KEY="
    if exist "%ACT_URL_FILE%" for /f "usebackq delims=" %%a in ("%ACT_URL_FILE%") do set "ACT_URL=%%a"
    if exist "%ACT_KEY_FILE%" for /f "usebackq delims=" %%a in ("%ACT_KEY_FILE%") do set "ACT_KEY=%%a"
    if "!ACT_URL!"=="" (
        color 0E
        echo   ✗ Thiếu ActivationURL trong package.
        pause
        exit /b 1
    )
    if "!ACT_KEY!"=="" (
        color 0E
        echo   ✗ Thiếu ActivationKey trong package.
        pause
        exit /b 1
    )
    set "SERIAL="
    for /f "tokens=2" %%a in ('!FASTBOOT! getvar serialno 2^>^&1 ^| findstr /l /b /c:"serialno:"') do set "SERIAL=%%a"
    if "!SERIAL!"=="" (
        color 0E
        echo   ✗ Không đọc được serial thiết bị.
        pause
        exit /b 1
    )
    set "BUILD_ID="
    if exist "META-INF\Data\BuildID" for /f "usebackq delims=" %%a in ("META-INF\Data\BuildID") do set "BUILD_ID=%%a"
    if "!BUILD_ID!"=="" (
        color 0E
        echo   ✗ Thiếu BuildID trong package.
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
        echo      Cần cấp thêm lượt trong app admin, hoặc kiểm tra kết nối mạng.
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
        echo   ✗ Bản ROM mã hóa image nhưng chưa bật activation.
        pause
        exit /b 1
    )
    set "BUILD_ID="
    if exist "META-INF\Data\BuildID" for /f "usebackq delims=" %%a in ("META-INF\Data\BuildID") do set "BUILD_ID=%%a"
    if "!BUILD_ID!"=="" (
        color 0E
        echo   ✗ Thiếu BuildID trong package.
        pause
        exit /b 1
    )
    echo   Đang lấy khóa giải mã image...
    !PSCMD! "!ACT_PS!" image-key -Api "!ACT_URL!" -Serial "!SERIAL!" -BuildId "!BUILD_ID!" -Ticket "!ACT_TICKET!" -Pubkey "!ACT_KEY!" -Out "!ACT_IMG_KEY!" >nul
    if errorlevel 1 (
        color 0E
        echo   ✗ Không lấy được image key.
        pause
        exit /b 1
    )
    echo   [OK] Đã lấy khóa giải mã.
    !PSCMD! "!ACT_PS!" decrypt-tree -Root . -KeyFile "!ACT_IMG_KEY!" -BuildId "!BUILD_ID!" -KeepEncrypted
    if errorlevel 1 (
        call :CLEANUP_IMAGES now
        color 0E
        echo   ✗ Giải mã image thất bại.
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

echo.
echo   ▸ GIẢI NÉN IMAGE  /  EXTRACTING
echo(!BAR!
echo.
for %%F in (*.img.zst) do (
    set "NAME=%%~nF"
    set "NAME=!NAME:.img=!"
    del /q "!NAME!.img" >nul 2>&1
    echo   - !NAME!
    !ZSTD! -d "%%F" -o "!NAME!.img"
)

echo.
echo   ▸ FLASH ROM
echo(!BAR!
echo.
title Classic ROM Installer - Flashing
rem Dem so phan vung flash that bai. Khong kiem tra tung lenh la lo hong that:
rem mot phan vung loi van di tiep den "erase userdata" -> mat du lieu nguoi dung
rem ma khong co ROM bu.
set "FLASH_FAIL=0"
set "FAIL_LIST="
for %%F in ("images\*") do if /I not "%%~xF"==".enc" (
    set "PART=%%~nF"
    set "URL=%%F"
    if /I "!PART!"=="cust" (
        !FASTBOOT! flash cust "!URL!" >nul 2>&1
        if errorlevel 1 (call :FLASH_BAD cust) else (echo    - cust  ✓)
    ) else if /I "!PART!"=="preloader_raw" (
        set "PLFAIL=0"
        !FASTBOOT! flash preloader_a "!URL!" >nul 2>&1
        if errorlevel 1 set "PLFAIL=1"
        !FASTBOOT! flash preloader_b "!URL!" >nul 2>&1
        if errorlevel 1 set "PLFAIL=1"
        !FASTBOOT! flash preloader1 "!URL!" >nul 2>&1
        if errorlevel 1 set "PLFAIL=1"
        !FASTBOOT! flash preloader2 "!URL!" >nul 2>&1
        if errorlevel 1 set "PLFAIL=1"
        if "!PLFAIL!"=="1" (call :FLASH_BAD preloader) else (echo    - preloader a/b/1/2  ✓)
    ) else if "!FLASH_MODE!"=="AB" (
        !FASTBOOT! flash !PART!_a "!URL!"
        if errorlevel 1 call :FLASH_BAD !PART!_a
        !FASTBOOT! flash !PART!_b "!URL!"
        if errorlevel 1 call :FLASH_BAD !PART!_b
    ) else (
        !FASTBOOT! flash !PART! "!URL!"
        if errorlevel 1 call :FLASH_BAD !PART!
    )
)

if exist "super.img" (
    echo   - super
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
    echo   ✗ FLASH THAT BAI: !FLASH_FAIL! phan vung loi -!FAIL_LIST!
    echo      KHONG xoa du lieu nguoi dung, KHONG reboot.
    echo      Kiem tra cap USB va dung luong may roi chay lai installer.
    echo      File image van con trong thu muc nay de flash lai.
    pause
    exit /b 1
)

if /I "!CHOICE!"=="y" (
    echo.
    echo   ▸ FORMAT DATA
    echo(!BAR!
    echo.
    !FASTBOOT! erase frp >nul 2>&1
    !FASTBOOT! erase userdata >nul 2>&1
    !FASTBOOT! erase metadata >nul 2>&1
    echo   - frp / userdata / metadata  ✓
)

echo(!BAR!
echo   ✓ HOÀN TẤT  /  ALL DONE
echo   Thiết bị sẽ tự khởi động lại. Vui lòng đợi 10-15 phút.
if "!FLASH_MODE!"=="AB" (
    !FASTBOOT! set_active a >nul 2>&1
)

rem Luot da duoc tru tu truoc khi flash (xem khoi sau buoc giai ma image),
rem nen o day chi con reboot.
!FASTBOOT! reboot
echo(!BAR!
title Classic ROM Installer - Done
call :CLEANUP_IMAGES
pause
endlocal
exit /b 0

rem ---------------------------------------------------------------------------
rem Nhan mot gia tri do duoc, va CHI lay gia tri thu !_TAKE!.
rem %1 = gia tri tho (co the co dau cach dau dong, hoac khong phai so).
rem Chi tinh so trong khoang 20..500. Nhan rong vay de khong loai nham khi
rem "Lines" la kich thuoc buffer (co the vai tram) hoac cua so rong >160 cot;
rem viec kep ve toi da 160 lam sau. "Keyboard delay" (1) van bi loai vi <20.
rem ---------------------------------------------------------------------------
:TAKEW
set "_w=%~1"
if not defined _w exit /b 0
set /a _w=_w+0 2>nul
if !_w! LSS 20 exit /b 0
if !_w! GTR 500 exit /b 0
set /a _n+=1
if !_n! EQU !_TAKE! set /a BARLEN=!_w!
exit /b 0

rem ---------------------------------------------------------------------------
rem Ghi nhan mot phan vung flash that bai. %1 = ten phan vung.
rem ---------------------------------------------------------------------------
:FLASH_BAD
set /a FLASH_FAIL+=1
set "FAIL_LIST=!FAIL_LIST! %~1"
echo   - %~1  [LOI]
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
