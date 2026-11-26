$ErrorActionPreference = 'Stop'
$motoRoot = Split-Path -Parent $PSScriptRoot
$env:TEMP = Join-Path $motoRoot '.runtime\tmp'
$env:TMP = $env:TEMP
$env:APPDATA = Join-Path $motoRoot '.runtime\appdata'
$env:LOCALAPPDATA = Join-Path $motoRoot '.runtime\localappdata'
& 'D:\GODOT\4.7.2-stable\Godot_v4.7.2-stable_win64_console.exe' --headless --fixed-fps 60 --path $motoRoot --log-file (Join-Path $motoRoot '.runtime\logs\coast-tests.log') --script res://tests/run_coast_tests.gd -- --testing
if ($LASTEXITCODE -ne 0) { throw 'Coast demo checks failed.' }
