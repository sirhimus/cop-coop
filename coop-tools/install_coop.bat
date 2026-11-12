@echo off
echo ==== Chronicles of Pripyat COOP installer ====
echo.
echo Paste the full path of the GAME COPY folder (the one that contains the bin and gamedata folders)
echo and press Enter. Example: C:\Games\CoP COOP
echo.
set /p GD=Game folder:
set GD=%GD:"=%
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_coop.ps1" -GameDir "%GD%"
echo.
pause
