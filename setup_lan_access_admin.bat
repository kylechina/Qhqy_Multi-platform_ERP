@echo off
net session >nul 2>&1
if not %errorlevel%==0 (
  echo Please right-click this file and choose "Run as administrator".
  pause
  exit /b 1
)

netsh http delete urlacl url=http://+:8790/ >nul 2>&1
netsh http add urlacl url=http://+:8790/ user="%USERDOMAIN%\%USERNAME%"

netsh advfirewall firewall delete rule name="ML Shipment Web 8790" >nul 2>&1
netsh advfirewall firewall add rule name="ML Shipment Web 8790" dir=in action=allow protocol=TCP localport=8790

echo LAN access is configured for http://+:8790/
echo Start the app with start_web.bat, then open http://YOUR-LAN-IP:8790/ from another device.
pause
