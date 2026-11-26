@echo off
setlocal
set "MOTO_PROJECT=%~dp0"
if not exist "%MOTO_PROJECT%.runtime\tmp" mkdir "%MOTO_PROJECT%.runtime\tmp"
if not exist "%MOTO_PROJECT%.runtime\logs" mkdir "%MOTO_PROJECT%.runtime\logs"
if not exist "%MOTO_PROJECT%.runtime\appdata" mkdir "%MOTO_PROJECT%.runtime\appdata"
if not exist "%MOTO_PROJECT%.runtime\localappdata" mkdir "%MOTO_PROJECT%.runtime\localappdata"
set "TEMP=%MOTO_PROJECT%.runtime\tmp"
set "TMP=%MOTO_PROJECT%.runtime\tmp"
set "APPDATA=%MOTO_PROJECT%.runtime\appdata"
set "LOCALAPPDATA=%MOTO_PROJECT%.runtime\localappdata"
start "" "D:\GODOT\4.7.2-stable\Godot_v4.7.2-stable_win64.exe" --editor res://assets/coast/coastal_highway.tscn --path "%MOTO_PROJECT%." --log-file "%MOTO_PROJECT%.runtime\logs\coast-editor.log"

