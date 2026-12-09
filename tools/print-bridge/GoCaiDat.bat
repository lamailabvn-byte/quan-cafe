@echo off
rem Go QuanCafe-In: tat app va xoa khoi Startup.
taskkill /F /IM QuanCafe-In.exe >nul 2>&1
del "%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\QuanCafe-In.exe"
echo Da go QuanCafe-In.
pause
