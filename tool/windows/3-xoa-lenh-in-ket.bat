@echo off
rem Xoa toan bo lenh in dang ket trong hang cho may in cua Windows.
net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
echo Dang dung dich vu in...
net stop spooler /y >nul 2>&1
sc query spooler | find "STOPPED" >nul
if errorlevel 1 (
  taskkill /F /IM spoolsv.exe >nul 2>&1
  timeout /t 2 /nobreak >nul
)
echo Dang xoa cac lenh in cu...
del /F /Q "%SystemRoot%\System32\spool\PRINTERS\*.*" >nul 2>&1
net start spooler >nul 2>&1
set CON=0
for /f %%n in ('dir /b /a-d "%SystemRoot%\System32\spool\PRINTERS" 2^>nul ^| find /c /v ""') do set CON=%%n
sc query spooler | find "RUNNING" >nul
if errorlevel 1 (
  echo LOI: dich vu in chua chay lai. Hay khoi dong lai may.
) else (
  if "%CON%"=="0" (
    echo XONG: da xoa het lenh in cu. Gio lap giay moi va in thu.
  ) else (
    echo CHUA XOA HET: con %CON% file. Tat may in roi bam lai file nay.
  )
)
pause
