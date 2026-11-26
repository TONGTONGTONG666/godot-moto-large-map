@echo off
setlocal
set "TEMP=%~dp0.runtime\tmp"
set "TMP=%TEMP%"
set "BLENDER_USER_CONFIG=%~dp0.runtime\blender\config"
set "BLENDER_USER_SCRIPTS=%~dp0.runtime\blender\scripts"
set "BLENDER_USER_DATAFILES=%~dp0.runtime\blender\datafiles"
start "" "D:\steam\steamapps\common\Blender\blender.exe" "%~dp0assets\models\blender_source\street_contact.blend"
