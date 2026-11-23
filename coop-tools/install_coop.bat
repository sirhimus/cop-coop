@echo off
echo ==== Chronicles of Pripyat COOP installer ====
echo.
echo Paste the full path of the GAME folder installed by the launcher (the one that contains the bin and gamedata folders)
echo and press Enter. Example: C:\Games\Chronicles of Pripyat 4.26 IX-Ray
echo.
set /p GD=Game folder:
set GD=%GD:"=%
if "%GD:~-1%"=="\" set GD=%GD:~0,-1%
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_coop.ps1" -GameDir "%GD%" -WithALife
echo.
pause
