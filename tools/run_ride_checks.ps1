$ErrorActionPreference = 'Stop'
$motoRoot = Split-Path -Parent $PSScriptRoot
$motoEngine = 'D:\GODOT\4.7.2-stable\Godot_v4.7.2-stable_win64_console.exe'
$env:TEMP = Join-Path $motoRoot '.runtime\tmp'
$env:TMP = $env:TEMP
$env:APPDATA = Join-Path $motoRoot '.runtime\appdata'
$env:LOCALAPPDATA = Join-Path $motoRoot '.runtime\localappdata'
& $motoEngine --headless --fixed-fps 60 --path $motoRoot --log-file (Join-Path $motoRoot '.runtime\logs\ride-tests.log') --script res://tests/run_ride_tests.gd -- --testing
if ($LASTEXITCODE -ne 0) { throw '3D riding checks failed.' }
