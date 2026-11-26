@echo off
setlocal
set "MOTO_PROJECT=%~dp0"
set "MOTO_ENGINE=D:\GODOT\4.7.2-stable\Godot_v4.7.2-stable_win64.exe"
if not exist "%MOTO_ENGINE%" (
  echo Godot 4.7.2 was not found.
  pause
  exit /b 1
)
echo Beacon Harbor ^| Visual ride sample
echo 1. Cape Gateway - live weather and clock
echo 2. Cape Gateway - wet afternoon
echo 3. Cape Gateway - rain at night
echo 4. Harbor approach - sunset
echo 5. Harbor approach - snowfall
echo 6. Harbor approach - sunny Pilot House and Breakwater Coffee
echo 7. Coastal practice pad - free drift and wheelie
choice /C 1234567 /N /T 12 /D 1 /M "Choose 1-7: "
set "MOTO_PICK=%ERRORLEVEL%"
if "%MOTO_PICK%"=="0" exit /b
set "MOTO_WEATHER=--start-harbor-sample=cape --weather=auto --hour=15.5"
if "%MOTO_PICK%"=="2" set "MOTO_WEATHER=--start-harbor-sample=cape-wet --weather=rain --hour=15.5"
if "%MOTO_PICK%"=="3" set "MOTO_WEATHER=--start-harbor-sample=cape-night --weather=rain --hour=21.1"
if "%MOTO_PICK%"=="4" set "MOTO_WEATHER=--start-harbor-sample=access --weather=sun --hour=17.44"
if "%MOTO_PICK%"=="5" set "MOTO_WEATHER=--start-harbor-sample=access --weather=snow --hour=14.0"
if "%MOTO_PICK%"=="6" set "MOTO_WEATHER=--start-harbor-sample=access --weather=sun --hour=15.5"
if "%MOTO_PICK%"=="7" set "MOTO_WEATHER=--start-practice --weather=sun --hour=15.5"
for %%S in (tmp logs appdata localappdata) do if not exist "%MOTO_PROJECT%.runtime\%%S" mkdir "%MOTO_PROJECT%.runtime\%%S"
set "TEMP=%MOTO_PROJECT%.runtime\tmp"
set "TMP=%MOTO_PROJECT%.runtime\tmp"
set "APPDATA=%MOTO_PROJECT%.runtime\appdata"
set "LOCALAPPDATA=%MOTO_PROJECT%.runtime\localappdata"
start "" "%MOTO_ENGINE%" --path "%MOTO_PROJECT%." --log-file "%MOTO_PROJECT%.runtime\logs\ride-demo.log" res://ride_demo.tscn -- --bike=0 --cape-display-paint %MOTO_WEATHER%
