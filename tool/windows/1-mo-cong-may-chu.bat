@echo off
rem Mo cong 8080 tren tuong lua Windows de dien thoai trong quan vao duoc may chu POS.
rem Bam chuot phai > Run as administrator.
net session >nul 2>&1
if %errorlevel% neq 0 (
  echo Can chay bang quyen Admin: bam chuot phai file nay ^> Run as administrator
  pause
  exit /b 1
)
netsh advfirewall firewall delete rule name="Coffee Yen Lan - may chu" >nul 2>&1
netsh advfirewall firewall add rule name="Coffee Yen Lan - may chu" dir=in action=allow protocol=TCP localport=8080 profile=any
netsh advfirewall firewall add rule name="Coffee Yen Lan - app" dir=in action=allow program="%~dp0CoffeeYenLan.exe" profile=any
echo.
echo Xong. Dien thoai dung wifi quan mo dia chi hien trong Cai dat ^> May chu trong quan.
pause
