@echo off
rem Tao loi tat trong Startup: bat may POS la app tu mo (may chu san sang cho dien thoai).
set "LNK=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\Coffee Yen Lan.lnk"
powershell -NoProfile -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut($env:LNK); $s.TargetPath='%~dp0CoffeeYenLan.exe'; $s.WorkingDirectory='%~dp0'; $s.Save()"
set "DESK=%USERPROFILE%\Desktop\Coffee Yen Lan.lnk"
powershell -NoProfile -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut($env:DESK); $s.TargetPath='%~dp0CoffeeYenLan.exe'; $s.WorkingDirectory='%~dp0'; $s.Save()"
echo Xong: app se tu mo khi bat may, va co icon ngoai Desktop.
pause
