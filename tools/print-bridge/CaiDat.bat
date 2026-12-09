@echo off
rem Cai QuanCafe-In: chep vao thu muc Startup de tu chay khi bat may, roi chay luon.
set DEST=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup
copy /Y "%~dp0QuanCafe-In.exe" "%DEST%\QuanCafe-In.exe"
start "" "%DEST%\QuanCafe-In.exe"
echo Da cai xong. QuanCafe-In se tu chay moi khi bat may.
echo Kiem tra: mo trinh duyet vao http://127.0.0.1:17777/printers
pause
